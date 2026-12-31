"""Transactional Manager Approval & 10-Stage Bus Transfer Lifecycle Workflow Engine.

Lifecycle supported:
Proposed -> Pending Approval -> Approved -> Dispatched -> In Transit -> Arrived ->
Active -> Reallocation Requested -> Returned / Reallocated (+ Rejected, Cancelled).

Key guarantees:
- Atomic DB transactions (`select_for_update()`) prevent conflicting concurrent approvals or double-dispatch.
- Source + Destination manager approval enforced (plus Regional Manager when required).
- Rejecting a transfer automatically triggers an OR-Tools Alternative Allocation Plan excluding the rejecting donor depot.
- Every action writes immutable `TransferApproval`, `AllocationHistory`, and `AuditLog` entries and sends notifications.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any

from django.contrib.auth.models import User
from django.db import transaction
from django.utils import timezone
from rest_framework.exceptions import PermissionDenied, ValidationError

from machine_learning.optimization_engine import (
    DemandNode,
    build_live_depot_supply_node,
    materialize_allocation_plan,
    solve_fleet_allocation_ortools,
)

from .models import (
    AllocationHistory,
    AuditLog,
    BusStatusChoices,
    BusTransfer,
    Depot,
    DepotFleet,
    DriverStatusChoices,
    NotificationTriggerChoices,
    SystemOptimizationSetting,
    TransferApproval,
    TransferLifecycleChoices,
    UserRoleChoices,
)
from .notification_service import (
    dispatch_operational_notification,
    notify_transfer_recommended,
    resolve_concerned_managers,
)
from .permissions import can_user_approve_transfer_stage, get_user_profile, get_user_role


def _sync_v1_depot_fleet_counts(depot: Depot) -> None:
    """Keep legacy DepotFleet summary synchronized when physical buses move between Ramanagara/Harohalli."""
    df_obj = DepotFleet.objects.filter(depot=depot.name).first()
    if not df_obj:
        return
    buses = depot.present_buses.filter(is_simulation=False)
    if not buses.exists():
        return
    df_obj.operating_buses = buses.filter(
        status__in=[BusStatusChoices.OPERATING, BusStatusChoices.ALLOCATED_TEMP]
    ).count()
    df_obj.available_buses = buses.filter(status=BusStatusChoices.AVAILABLE).count()
    df_obj.maintenance_buses = buses.filter(status=BusStatusChoices.MAINTENANCE).count()
    df_obj.breakdown_buses = buses.filter(status=BusStatusChoices.BREAKDOWN).count()
    df_obj.reserved_buses = buses.filter(status=BusStatusChoices.RESERVED).count()
    df_obj.total_buses = (
        df_obj.operating_buses
        + df_obj.available_buses
        + df_obj.maintenance_buses
        + df_obj.breakdown_buses
        + df_obj.reserved_buses
    )
    df_obj.save()


def _infer_approval_stage(user: User, transfer: BusTransfer, explicit_stage: str | None = None) -> str:
    role = get_user_role(user)
    profile = get_user_profile(user)

    if explicit_stage in (
        "SOURCE_DEPOT",
        "DESTINATION_DEPOT",
        "REGIONAL_AUTHORIZATION",
        "SUPER_ADMIN_OVERRIDE",
    ):
        return explicit_stage

    if role == UserRoleChoices.SUPER_ADMIN:
        return "SUPER_ADMIN_OVERRIDE"
    if role == UserRoleChoices.REGIONAL_MANAGER:
        return "REGIONAL_AUTHORIZATION"
    if role == UserRoleChoices.DEPOT_MANAGER and profile:
        if profile.assigned_depot_id == transfer.source_depot_id and not transfer.source_approved:
            return "SOURCE_DEPOT"
        if (
            profile.assigned_depot_id == transfer.destination_depot_id
            and not transfer.destination_approved
        ):
            return "DESTINATION_DEPOT"
        if profile.assigned_depot_id == transfer.source_depot_id:
            return "SOURCE_DEPOT"
        if profile.assigned_depot_id == transfer.destination_depot_id:
            return "DESTINATION_DEPOT"
    return "SOURCE_DEPOT"


def execute_transfer_decision(
    transfer_id: int,
    *,
    actor: User,
    action: str,
    stage: str | None = None,
    comments: str = "",
    modified_buses_count: int | None = None,
    duration=None,
    approve_all_stages: bool = False,
) -> dict[str, Any]:
    """Process APPROVE, REJECT, or REQUEST_MODIFICATION inside an atomic transaction."""
    action_upper = action.strip().upper()
    if action_upper not in ("APPROVE", "REJECT", "REQUEST_MODIFICATION"):
        raise ValidationError(f"Unsupported approval action '{action}'.")

    alternative_transfers: list[BusTransfer] = []

    with transaction.atomic():
        transfer = (
            BusTransfer.objects.select_for_update(of=("self",))
            .select_related("source_depot", "destination_depot", "recommendation", "event")
            .get(id=transfer_id)
        )

        if transfer.lifecycle_status not in (
            TransferLifecycleChoices.PROPOSED,
            TransferLifecycleChoices.PENDING_APPROVAL,
        ):
            raise ValidationError(
                f"Transfer {transfer.transfer_code} is already in '{transfer.lifecycle_status}' state."
            )

        role = get_user_role(actor)
        resolved_stage = _infer_approval_stage(actor, transfer, stage)

        if resolved_stage == "SUPER_ADMIN_OVERRIDE":
            if role != UserRoleChoices.SUPER_ADMIN:
                raise PermissionDenied("Only Super Admin can execute override approval.")
        else:
            allowed, msg = can_user_approve_transfer_stage(actor, transfer, resolved_stage)
            if not allowed:
                raise PermissionDenied(msg)

        if transfer.balance:
            if action_upper == "APPROVE":
                if approve_all_stages or resolved_stage == "SUPER_ADMIN_OVERRIDE" or (
                    resolved_stage != "REGIONAL_AUTHORIZATION" and role != UserRoleChoices.DEPOT_MANAGER
                ):
                    raise PermissionDenied("Separate depot manager approvals are required.")
            if action_upper == "REQUEST_MODIFICATION":
                if (transfer.is_return_transfer or modified_buses_count not in (None, 1)
                        or type(duration) is not int or not
                        SystemOptimizationSetting.get_active().min_assignment_duration_mins <= duration <= 540):
                    raise ValidationError("Modify deployment minutes within shift limits, one bus per transfer.")
                from .balancing import drivers, occupancy
                details = transfer.balance
                runs = min(details["trips"], duration // max(1, transfer.destination_route.estimated_trip_mins))
                driver = drivers(transfer.pk).filter(pk=transfer.assigned_driver_id).first()
                if not runs or not driver or (duration + transfer.estimated_travel_mins) > 60 * (
                        driver.max_shift_hours - driver.shift_hours_today):
                    raise ValidationError("Choose a duration that fits the route and available driver shift.")
                details["duration"] = duration
                details["after"] = occupancy(details["demand"], details["capacity"] + details["seats"] * runs)
                transfer.source_approved = transfer.destination_approved = transfer.regional_approved = False
                comments = f"{duration} minutes. {comments}"
        before_state = {
            "lifecycle_status": transfer.lifecycle_status,
            "buses_count": transfer.buses_count,
            "source_approved": transfer.source_approved,
            "destination_approved": transfer.destination_approved,
            "regional_approved": transfer.regional_approved,
        }

        TransferApproval.objects.create(
            transfer=transfer,
            approver=actor,
            approver_role=role or "UNKNOWN",
            approval_stage=resolved_stage,
            action=action_upper,
            modified_buses_count=modified_buses_count,
            comments=comments,
        )

        event_name = transfer.event.name if transfer.event else "Dynamic Fleet Operations"
        dest_label = transfer.destination_label or transfer.destination_depot.name
        recipients = resolve_concerned_managers(
            source_depot=transfer.source_depot,
            destination_depot=transfer.destination_depot,
        )

        if action_upper == "REQUEST_MODIFICATION":
            if modified_buses_count is not None:
                if modified_buses_count <= 0:
                    raise ValidationError("modified_buses_count must be >= 1.")
                transfer.buses_count = modified_buses_count
                current_assigned = list(transfer.assigned_buses.all())
                if len(current_assigned) > modified_buses_count:
                    transfer.assigned_buses.set(current_assigned[:modified_buses_count])
            transfer.modification_notes = comments or "Manager requested quantity/schedule review."
            transfer.lifecycle_status = TransferLifecycleChoices.PENDING_APPROVAL
            transfer.save()
            if transfer.recommendation:
                transfer.recommendation.status = "MODIFICATION_REQUESTED"
                transfer.recommendation.recommended_buses_count = transfer.buses_count
                transfer.recommendation.save(update_fields=["status", "recommended_buses_count"])

            AuditLog.objects.create(
                actor=actor,
                actor_username=actor.username,
                actor_role=role or "MANAGER",
                action="TRANSFER_MODIFICATION_REQUESTED",
                entity_type="BusTransfer",
                entity_id=transfer.transfer_code,
                before_state_json=before_state,
                after_state_json={"buses_count": transfer.buses_count, "notes": transfer.modification_notes},
                description=f"Modification requested on {transfer.transfer_code}: {transfer.modification_notes}",
                is_simulation=transfer.is_simulation,
            )

        elif action_upper == "APPROVE":
            if resolved_stage == "SUPER_ADMIN_OVERRIDE" or (
                approve_all_stages and role in (UserRoleChoices.SUPER_ADMIN, UserRoleChoices.REGIONAL_MANAGER)
            ):
                transfer.source_approved = True
                transfer.destination_approved = True
                transfer.regional_approved = True
            elif resolved_stage == "SOURCE_DEPOT":
                transfer.source_approved = True
                if transfer.balance and transfer.source_depot_id == transfer.destination_depot_id:
                    transfer.destination_approved = True
            elif resolved_stage == "DESTINATION_DEPOT":
                transfer.destination_approved = True
            elif resolved_stage == "REGIONAL_AUTHORIZATION":
                transfer.regional_approved = True
                if approve_all_stages:
                    transfer.source_approved = True
                    transfer.destination_approved = True

            if transfer.is_fully_approved:
                transfer.lifecycle_status = TransferLifecycleChoices.APPROVED
                if transfer.recommendation:
                    transfer.recommendation.status = "APPROVED"
                    transfer.recommendation.save(update_fields=["status"])
                AllocationHistory.objects.create(
                    transfer=transfer,
                    action_type="APPROVED",
                    from_depot=transfer.source_depot,
                    to_depot=transfer.destination_depot,
                    buses_count=transfer.buses_count,
                    notes=comments or f"Approved at stage {resolved_stage}.",
                    actor=actor,
                    is_simulation=transfer.is_simulation,
                )
                dispatch_operational_notification(
                    recipients=recipients + ([transfer.assigned_driver.user] if (transfer.assigned_driver and transfer.assigned_driver.user) else []),
                    title=f"Transfer Approved: {transfer.transfer_code} ({transfer.buses_count} Buses)",
                    trigger_type=NotificationTriggerChoices.TRANSFER_APPROVED,
                    event_name=event_name,
                    source_depot=transfer.source_depot.name,
                    destination_depot_or_route=dest_label,
                    predicted_passenger_demand=transfer.predicted_demand,
                    existing_bus_count=transfer.existing_buses_snapshot,
                    required_bus_count=transfer.required_buses_snapshot,
                    recommended_transfer_count=transfer.buses_count,
                    estimated_transfer_time_mins=transfer.estimated_travel_mins,
                    priority_level=transfer.priority,
                    reason=f"Transfer {transfer.transfer_code} fully approved and ready for dispatch.",
                    approval_status=TransferLifecycleChoices.APPROVED,
                    transfer=transfer,
                    recommendation=transfer.recommendation,
                    dedup_key=f"trf-approved-{transfer.transfer_code}",
                    is_simulation=transfer.is_simulation,
                )
            else:
                transfer.lifecycle_status = TransferLifecycleChoices.PENDING_APPROVAL

            transfer.save()
            AuditLog.objects.create(
                actor=actor,
                actor_username=actor.username,
                actor_role=role or "MANAGER",
                action=f"TRANSFER_APPROVED_{resolved_stage}",
                entity_type="BusTransfer",
                entity_id=transfer.transfer_code,
                before_state_json=before_state,
                after_state_json={
                    "lifecycle_status": transfer.lifecycle_status,
                    "source_approved": transfer.source_approved,
                    "destination_approved": transfer.destination_approved,
                    "regional_approved": transfer.regional_approved,
                },
                description=f"{actor.username} approved {resolved_stage} on {transfer.transfer_code}.",
                is_simulation=transfer.is_simulation,
            )

        else:  # REJECT -> release buses + automatically generate Alternative Allocation Plan!
            rejected_source_id = transfer.source_depot_id
            shortage_to_cover = transfer.buses_count
            transfer.lifecycle_status = TransferLifecycleChoices.REJECTED
            transfer.assigned_buses.clear()
            transfer.save()

            if transfer.recommendation:
                transfer.recommendation.status = "REJECTED"
                transfer.recommendation.save(update_fields=["status"])

            AllocationHistory.objects.create(
                transfer=transfer,
                action_type="REJECTED",
                from_depot=transfer.source_depot,
                to_depot=transfer.destination_depot,
                buses_count=shortage_to_cover,
                notes=comments or "Rejected by manager; generating alternative allocation plan.",
                actor=actor,
                is_simulation=transfer.is_simulation,
            )

            AuditLog.objects.create(
                actor=actor,
                actor_username=actor.username,
                actor_role=role or "MANAGER",
                action="TRANSFER_REJECTED",
                entity_type="BusTransfer",
                entity_id=transfer.transfer_code,
                before_state_json=before_state,
                after_state_json={"lifecycle_status": TransferLifecycleChoices.REJECTED, "comments": comments},
                description=f"{actor.username} rejected {transfer.transfer_code}: {comments}",
                is_simulation=transfer.is_simulation,
            )

            dispatch_operational_notification(
                recipients=recipients,
                title=f"Transfer Rejected: {transfer.transfer_code} — Computing Alternative Plan",
                trigger_type=NotificationTriggerChoices.TRANSFER_REJECTED,
                event_name=event_name,
                source_depot=transfer.source_depot.name,
                destination_depot_or_route=dest_label,
                predicted_passenger_demand=transfer.predicted_demand,
                existing_bus_count=transfer.existing_buses_snapshot,
                required_bus_count=transfer.required_buses_snapshot,
                recommended_transfer_count=shortage_to_cover,
                estimated_transfer_time_mins=transfer.estimated_travel_mins,
                priority_level=transfer.priority,
                reason=f"Rejected by {actor.username} ({comments or 'Source unavailable'}). Generating alternative plan.",
                approval_status=TransferLifecycleChoices.REJECTED,
                transfer=transfer,
                dedup_key=f"trf-rejected-{transfer.transfer_code}",
                is_simulation=transfer.is_simulation,
            )

            if transfer.balance:
                return {"transfer": serialize_transfer(transfer), "alternative_transfers_generated": []}

            # Generate alternative OR-Tools plan from remaining eligible depots excluding the rejected source
            other_depots = Depot.objects.select_related("operator").filter(is_active=True).exclude(
                id__in=[rejected_source_id, transfer.destination_depot_id]
            )
            alt_supplies = [
                build_live_depot_supply_node(dep, is_simulation=transfer.is_simulation)
                for dep in other_depots
            ]
            dst_dep = transfer.destination_depot
            alt_demand = DemandNode(
                key=f"alt-{transfer.transfer_code}",
                depot_id=dst_dep.id,
                depot_name=dst_dep.name,
                operator_code=dst_dep.operator.code,
                allow_inter_operator=dst_dep.operator.allow_inter_operator_sharing,
                latitude=dst_dep.latitude,
                longitude=dst_dep.longitude,
                predicted_passengers=max(
                    shortage_to_cover * 50,
                    transfer.predicted_demand,
                ),
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=0,
                priority=transfer.priority,
                destination_route_id=transfer.destination_route_id,
                destination_label=dest_label,
                explicit_required_buses=shortage_to_cover,
            )
            alt_plan = solve_fleet_allocation_ortools(
                alt_supplies,
                [alt_demand],
                excluded_source_depot_ids={rejected_source_id},
            )
            if alt_plan["allocations"]:
                alternative_transfers = materialize_allocation_plan(
                    alt_plan,
                    event=transfer.event,
                    requested_by=actor,
                    recommendation_type="ALTERNATIVE_PLAN",
                    is_simulation=transfer.is_simulation,
                    notify_callback=notify_transfer_recommended,
                )

    return {
        "transfer": serialize_transfer(transfer),
        "alternative_transfers_generated": [serialize_transfer(t) for t in alternative_transfers],
    }


def advance_transfer_execution(
    transfer_id: int,
    *,
    actor: User,
    transition: str,
    delay_mins: int = 0,
    notes: str = "",
) -> dict[str, Any]:
    """Advance physical transfer execution: DISPATCH -> IN_TRANSIT -> ARRIVE -> ACTIVATE / CANCEL."""
    step = transition.strip().upper()
    role = get_user_role(actor)
    cfg = SystemOptimizationSetting.get_active()
    now = timezone.now()

    with transaction.atomic():
        transfer = (
            BusTransfer.objects.select_for_update(of=("self",))
            .select_related(
                "source_depot",
                "destination_depot",
                "destination_route",
                "assigned_driver",
                "parent_transfer",
                "event",
                "recommendation",
            )
            .get(id=transfer_id)
        )

        # Drivers can update DISPATCH, IN_TRANSIT, ARRIVE on transfers assigned to them or their depot
        if role == UserRoleChoices.DRIVER:
            if step not in ("DISPATCH", "IN_TRANSIT", "ARRIVE"):
                raise PermissionDenied("Drivers can only update dispatch, transit, and arrival status.")
            drv = getattr(actor, "driver_record", None)
            if (
                transfer.assigned_driver_id
                and drv
                and transfer.assigned_driver_id != drv.id
                and drv.current_depot_id != transfer.source_depot_id
            ):
                raise PermissionDenied("Driver is not assigned to this transfer.")

        before_status = transfer.lifecycle_status
        buses = list(transfer.assigned_buses.select_for_update().all())
        recipients = resolve_concerned_managers(
            source_depot=transfer.source_depot,
            destination_depot=transfer.destination_depot,
        )
        event_name = transfer.event.name if transfer.event else "Dynamic Fleet Operations"
        dest_label = transfer.destination_label or transfer.destination_depot.name

        if transfer.balance:
            from .balance_views import check_dispatch
            if role == UserRoleChoices.DEPOT_MANAGER and get_user_profile(actor).assigned_depot_id not in (
                    transfer.source_depot_id, transfer.destination_depot_id):
                raise PermissionDenied("Only involved depots may execute.")
            if role == UserRoleChoices.DRIVER and (not drv or drv.pk != transfer.assigned_driver_id):
                raise PermissionDenied("Assigned driver required.")
            if step == "DISPATCH":
                check_dispatch(transfer, buses)
            elif ((step in ("IN_TRANSIT", "ARRIVE") and before_status == "APPROVED")
                  or (step == "ACTIVATE" and before_status != "ARRIVED")
                  or (step == "CANCEL" and before_status not in ("PENDING_APPROVAL","APPROVED"))):
                raise ValidationError("Follow dispatch, arrival and activation in sequence.")

        if step == "DISPATCH":
            if transfer.lifecycle_status != TransferLifecycleChoices.APPROVED:
                raise ValidationError(
                    f"Transfer must be APPROVED before dispatch (current: {transfer.lifecycle_status})."
                )
            transfer.lifecycle_status = TransferLifecycleChoices.DISPATCHED
            transfer.dispatched_at = now
            if delay_mins > 0:
                transfer.delay_mins = delay_mins
            transfer.save()

            for b in buses:
                b.status = BusStatusChoices.IN_TRANSIT
                b.save(update_fields=["status", "updated_at"])
            if transfer.assigned_driver:
                transfer.assigned_driver.status = DriverStatusChoices.IN_TRANSIT
                transfer.assigned_driver.save(update_fields=["status", "updated_at"])

            AllocationHistory.objects.create(
                transfer=transfer,
                bus=buses[0] if buses else None,
                action_type="DISPATCHED",
                from_depot=transfer.source_depot,
                to_depot=transfer.destination_depot,
                buses_count=transfer.buses_count,
                notes=notes or "Buses dispatched from source depot.",
                actor=actor,
                is_simulation=transfer.is_simulation,
            )
            dispatch_operational_notification(
                recipients=recipients,
                title=f"Buses Dispatched: {transfer.buses_count} Buses Left {transfer.source_depot.name}",
                trigger_type=NotificationTriggerChoices.BUSES_DISPATCHED,
                event_name=event_name,
                source_depot=transfer.source_depot.name,
                destination_depot_or_route=dest_label,
                predicted_passenger_demand=transfer.predicted_demand,
                existing_bus_count=transfer.existing_buses_snapshot,
                required_bus_count=transfer.required_buses_snapshot,
                recommended_transfer_count=transfer.buses_count,
                estimated_transfer_time_mins=transfer.estimated_travel_mins + transfer.delay_mins,
                priority_level=transfer.priority,
                reason=notes or f"Dispatched {transfer.buses_count} buses toward {dest_label}.",
                approval_status=TransferLifecycleChoices.DISPATCHED,
                transfer=transfer,
                dedup_key=f"trf-dispatched-{transfer.transfer_code}",
                is_simulation=transfer.is_simulation,
            )

        elif step == "IN_TRANSIT":
            if transfer.lifecycle_status not in (
                TransferLifecycleChoices.APPROVED,
                TransferLifecycleChoices.DISPATCHED,
                TransferLifecycleChoices.IN_TRANSIT,
            ):
                raise ValidationError(f"Cannot mark IN_TRANSIT from {transfer.lifecycle_status}.")
            if not transfer.dispatched_at:
                transfer.dispatched_at = now
            transfer.lifecycle_status = TransferLifecycleChoices.IN_TRANSIT
            if delay_mins >= 0:
                transfer.delay_mins = delay_mins
            transfer.save()
            AllocationHistory.objects.create(
                transfer=transfer,
                action_type="IN_TRANSIT",
                from_depot=transfer.source_depot,
                to_depot=transfer.destination_depot,
                buses_count=transfer.buses_count,
                notes=notes or f"In transit (delay={transfer.delay_mins} min).",
                actor=actor,
                is_simulation=transfer.is_simulation,
            )

        elif step == "ARRIVE":
            if transfer.lifecycle_status not in (
                TransferLifecycleChoices.DISPATCHED,
                TransferLifecycleChoices.IN_TRANSIT,
                TransferLifecycleChoices.APPROVED,
            ):
                raise ValidationError(f"Cannot mark ARRIVED from {transfer.lifecycle_status}.")
            transfer.lifecycle_status = TransferLifecycleChoices.ARRIVED
            transfer.arrived_at = now
            transfer.cooldown_until = now + timedelta(minutes=cfg.transfer_cooldown_mins)
            transfer.save()

            for b in buses:
                b.current_depot = transfer.destination_depot
                if transfer.balance:
                    b.current_route = transfer.destination_route
                b.last_transfer_at = now
                b.cooldown_until = transfer.cooldown_until
                b.status = (
                    BusStatusChoices.AVAILABLE
                    if b.original_depot_id == transfer.destination_depot_id
                    else BusStatusChoices.ALLOCATED_TEMP
                )
                b.save()

            if transfer.assigned_driver:
                transfer.assigned_driver.current_depot = transfer.destination_depot
                transfer.assigned_driver.status = DriverStatusChoices.AVAILABLE
                transfer.assigned_driver.save()

            if not transfer.is_simulation:
                _sync_v1_depot_fleet_counts(transfer.source_depot)
                _sync_v1_depot_fleet_counts(transfer.destination_depot)

            AllocationHistory.objects.create(
                transfer=transfer,
                bus=buses[0] if buses else None,
                action_type="ARRIVED",
                from_depot=transfer.source_depot,
                to_depot=transfer.destination_depot,
                buses_count=transfer.buses_count,
                notes=notes or f"Arrived at {dest_label}.",
                actor=actor,
                is_simulation=transfer.is_simulation,
            )
            dispatch_operational_notification(
                recipients=recipients,
                title=f"Buses Arrived: {transfer.buses_count} Buses Reached {dest_label}",
                trigger_type=NotificationTriggerChoices.BUSES_ARRIVED,
                event_name=event_name,
                source_depot=transfer.source_depot.name,
                destination_depot_or_route=dest_label,
                predicted_passenger_demand=transfer.predicted_demand,
                existing_bus_count=transfer.existing_buses_snapshot + transfer.buses_count,
                required_bus_count=transfer.required_buses_snapshot,
                recommended_transfer_count=transfer.buses_count,
                estimated_transfer_time_mins=0,
                priority_level=transfer.priority,
                reason=notes or f"{transfer.buses_count} buses arrived at {dest_label} and fleet availability updated.",
                approval_status=TransferLifecycleChoices.ARRIVED,
                transfer=transfer,
                dedup_key=f"trf-arrived-{transfer.transfer_code}",
                is_simulation=transfer.is_simulation,
            )

        elif step == "ACTIVATE":
            if transfer.lifecycle_status not in (
                TransferLifecycleChoices.ARRIVED,
                TransferLifecycleChoices.DISPATCHED,
                TransferLifecycleChoices.IN_TRANSIT,
            ):
                raise ValidationError(f"Cannot ACTIVATE from {transfer.lifecycle_status}.")

            if transfer.is_return_transfer:
                final_state = TransferLifecycleChoices.RETURNED
                hist_action = "RETURNED"
            elif transfer.parent_transfer_id is not None:
                final_state = TransferLifecycleChoices.REALLOCATED
                hist_action = "REALLOCATED"
            else:
                final_state = TransferLifecycleChoices.ACTIVE
                hist_action = "ACTIVATED"

            transfer.lifecycle_status = final_state
            transfer.activated_at = now
            if final_state in (TransferLifecycleChoices.RETURNED, TransferLifecycleChoices.REALLOCATED):
                transfer.completed_at = now
            transfer.save()

            if transfer.parent_transfer:
                transfer.parent_transfer.lifecycle_status = final_state
                transfer.parent_transfer.completed_at = now
                transfer.parent_transfer.save(update_fields=["lifecycle_status", "completed_at", "updated_at"])

            if transfer.recommendation:
                transfer.recommendation.status = "EXECUTED"
                transfer.recommendation.save(update_fields=["status"])

            for b in buses:
                b.current_depot = transfer.destination_depot
                b.current_route = transfer.destination_route
                b.assigned_since = now
                b.status = (
                    BusStatusChoices.OPERATING
                    if b.original_depot_id == transfer.destination_depot_id
                    else BusStatusChoices.ALLOCATED_TEMP
                )
                b.save()

            if not transfer.is_simulation:
                _sync_v1_depot_fleet_counts(transfer.source_depot)
                _sync_v1_depot_fleet_counts(transfer.destination_depot)

            AllocationHistory.objects.create(
                transfer=transfer,
                bus=buses[0] if buses else None,
                action_type=hist_action,
                from_depot=transfer.source_depot,
                to_depot=transfer.destination_depot,
                to_route=transfer.destination_route,
                buses_count=transfer.buses_count,
                notes=notes or f"Transitioned to {final_state}.",
                actor=actor,
                is_simulation=transfer.is_simulation,
            )

        elif step == "CANCEL":
            if transfer.lifecycle_status in (
                TransferLifecycleChoices.ACTIVE,
                TransferLifecycleChoices.RETURNED,
                TransferLifecycleChoices.REALLOCATED,
            ):
                raise ValidationError("Cannot cancel an active or completed transfer; use Reallocation instead.")
            transfer.lifecycle_status = TransferLifecycleChoices.CANCELLED
            transfer.assigned_buses.clear()
            transfer.save()
            AllocationHistory.objects.create(
                transfer=transfer,
                action_type="CANCELLED",
                from_depot=transfer.source_depot,
                to_depot=transfer.destination_depot,
                buses_count=transfer.buses_count,
                notes=notes or "Cancelled by manager.",
                actor=actor,
                is_simulation=transfer.is_simulation,
            )
        else:
            raise ValidationError(f"Unknown transition '{transition}'.")

        AuditLog.objects.create(
            actor=actor,
            actor_username=actor.username,
            actor_role=role or "STAFF",
            action=f"TRANSFER_{step}",
            entity_type="BusTransfer",
            entity_id=transfer.transfer_code,
            before_state_json={"lifecycle_status": before_status},
            after_state_json={
                "lifecycle_status": transfer.lifecycle_status,
                "delay_mins": transfer.delay_mins,
            },
            description=f"{actor.username} executed {step} on {transfer.transfer_code}.",
            is_simulation=transfer.is_simulation,
        )

    return serialize_transfer(transfer)


def serialize_transfer(t: BusTransfer) -> dict[str, Any]:
    approved_states = (
        TransferLifecycleChoices.APPROVED,
        TransferLifecycleChoices.DISPATCHED,
        TransferLifecycleChoices.IN_TRANSIT,
        TransferLifecycleChoices.ARRIVED,
        TransferLifecycleChoices.ACTIVE,
        TransferLifecycleChoices.REALLOCATION_REQUESTED,
        TransferLifecycleChoices.RETURNED,
        TransferLifecycleChoices.REALLOCATED,
    )
    buses_requested = (
        t.recommendation.recommended_buses_count
        if (t.recommendation_id and t.recommendation and t.recommendation.recommended_buses_count)
        else t.buses_count
    )
    buses_approved = (
        t.buses_count
        if (t.is_fully_approved or t.lifecycle_status in approved_states)
        else 0
    )
    reason_text = t.reason or ""
    if t.is_simulation:
        provenance = "SIMULATED_DATA"
        provenance_label = "Simulated Scenario"
    elif "[AI-Estimated" in reason_text or "Scenario" in reason_text:
        provenance = "ESTIMATED_DATA"
        provenance_label = "Estimated Event Scenario (Synthetic-Trained)"
    elif "[Confirmed Event" in reason_text:
        provenance = "AI_PREDICTION"
        provenance_label = "Confirmed Event Forecast (Synthetic-Trained)"
    else:
        provenance = "SOURCE_DERIVED"
        provenance_label = "Operational Optimization"

    return {
        "id": t.id,
        "transfer_code": t.transfer_code,
        "recommendation_id": t.recommendation_id,
        "event_id": t.event_id,
        "event_name": t.event.name if t.event else "Dynamic Operations",
        "source_depot_id": t.source_depot_id,
        "source_depot_name": t.source_depot.name,
        "source_lat": t.source_depot.latitude,
        "source_lng": t.source_depot.longitude,
        "destination_depot_id": t.destination_depot_id,
        "destination_depot_name": t.destination_depot.name,
        "destination_lat": t.destination_depot.latitude,
        "destination_lng": t.destination_depot.longitude,
        "destination_route_id": t.destination_route_id,
        "destination_label": t.destination_label or t.destination_depot.name,
        "predicted_demand": t.predicted_demand,
        "existing_buses_snapshot": t.existing_buses_snapshot,
        "required_buses_snapshot": t.required_buses_snapshot,
        "capacity_shortage_buses": max(0, t.required_buses_snapshot - t.existing_buses_snapshot),
        "capacity_shortage_pax": max(0, t.predicted_demand - t.existing_buses_snapshot * 50),
        "buses_count": t.buses_count,
        "buses_requested": buses_requested,
        "buses_approved": buses_approved,
        "provenance": provenance,
        "provenance_label": provenance_label,
        "assigned_bus_numbers": [b.registration_number for b in t.assigned_buses.all()],
        "assigned_driver_name": t.assigned_driver.full_name if t.assigned_driver else None,
        "lifecycle_status": t.lifecycle_status,
        "requires_regional_approval": t.requires_regional_approval,
        "source_approved": t.source_approved,
        "destination_approved": t.destination_approved,
        "regional_approved": t.regional_approved,
        "is_fully_approved": t.is_fully_approved,
        "distance_km": t.distance_km,
        "estimated_travel_mins": t.estimated_travel_mins,
        "delay_mins": t.delay_mins,
        "estimated_cost_inr": t.estimated_cost_inr,
        "priority": t.priority,
        "reason": t.reason,
        "modification_notes": t.modification_notes,
        "is_return_transfer": t.is_return_transfer,
        "parent_transfer_id": t.parent_transfer_id,
        "dispatched_at": t.dispatched_at.isoformat() if t.dispatched_at else None,
        "arrived_at": t.arrived_at.isoformat() if t.arrived_at else None,
        "activated_at": t.activated_at.isoformat() if t.activated_at else None,
        "completed_at": t.completed_at.isoformat() if t.completed_at else None,
        "created_at": t.created_at.isoformat(),
        "approvals": [
            {
                "approver": ap.approver.username,
                "role": ap.approver_role,
                "stage": ap.approval_stage,
                "action": ap.action,
                "modified_buses_count": ap.modified_buses_count,
                "comments": ap.comments,
                "decided_at": ap.decided_at.isoformat(),
            }
            for ap in t.approvals.select_related("approver").all()
        ],
    }
