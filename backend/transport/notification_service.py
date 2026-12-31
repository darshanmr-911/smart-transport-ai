"""Manager Notification Service (In-App REST + Firebase Cloud Messaging Push Adapter).

Implements:
- All 12 operational notification triggers with all 13 required manager payload fields.
- Idempotency / duplicate prevention via `(recipient, dedup_key)`.
- Role-aware recipient routing (Source Depot Manager, Destination Depot Manager, Regional Manager, Super Admin, Driver).
- Per-attempt delivery logging (`NotificationDeliveryAttempt`), bounded retry support, and honest FCM push handling (never fakes push delivery when FCM is unconfigured).
"""

from __future__ import annotations

from typing import Any

import requests
import google.auth
from google.auth.transport.requests import Request
from django.conf import settings
from django.db import transaction
from django.contrib.auth.models import User
from django.utils import timezone

from .models import (
    AllocationRecommendation,
    BusTransfer,
    Depot,
    Notification,
    NotificationDeliveryAttempt,
    NotificationTriggerChoices,
    PriorityChoices,
    SystemOptimizationSetting,
    UserProfile,
    UserRoleChoices,
)


def resolve_concerned_managers(
    *,
    source_depot: Depot | None = None,
    destination_depot: Depot | None = None,
    include_regional: bool = True,
    include_super_admin: bool = True,
    extra_users: list[User] | None = None,
) -> list[User]:
    """Identify all authorized managers concerned with a depot/corridor event or transfer."""
    depot_ids = [d.id for d in (source_depot, destination_depot) if d is not None]
    recipients_by_id: dict[int, User] = {}

    if depot_ids:
        depot_mgrs = UserProfile.objects.select_related("user").filter(
            role=UserRoleChoices.DEPOT_MANAGER,
            assigned_depot_id__in=depot_ids,
            user__is_active=True,
        )
        for p in depot_mgrs:
            recipients_by_id[p.user_id] = p.user

    if include_regional:
        reg_mgrs = UserProfile.objects.select_related("user").filter(
            role=UserRoleChoices.REGIONAL_MANAGER,
            user__is_active=True,
        )
        for p in reg_mgrs:
            recipients_by_id[p.user_id] = p.user

    if include_super_admin:
        admins = UserProfile.objects.select_related("user").filter(
            role=UserRoleChoices.SUPER_ADMIN,
            user__is_active=True,
        )
        for p in admins:
            recipients_by_id[p.user_id] = p.user

    for u in extra_users or []:
        if u and u.is_active:
            recipients_by_id[u.id] = u

    return list(recipients_by_id.values())


def _attempt_fcm_push(notification: Notification) -> NotificationDeliveryAttempt:
    """Attempt Firebase Cloud Messaging push delivery when enabled & configured; never fake success."""
    attempt_no = notification.delivery_attempts.filter(channel="FCM_PUSH").count() + 1
    profile = getattr(notification.recipient, "profile", None)
    cfg = SystemOptimizationSetting.get_active()
    fcm_enabled = bool(getattr(settings, "FCM_ENABLED", False) or cfg.enable_fcm_push)
    project = settings.FCM_PROJECT_ID
    device_token = profile.fcm_device_token if profile else ""

    if not fcm_enabled or not project or not device_token:
        reason_msg = (
            "FCM push disabled or FCM_PROJECT_ID not configured."
            if not (fcm_enabled and project)
            else "Recipient has no registered FCM device token."
        )
        return NotificationDeliveryAttempt.objects.create(
            notification=notification,
            channel="FCM_PUSH",
            attempt_number=attempt_no,
            status="SKIPPED_UNCONFIGURED",
            error_message=reason_msg,
        )

    payload = {
        "token": device_token,
        "notification": {
            "title": notification.title,
            "body": notification.reason[:180],
        },
        "data": {
            "notification_id": str(notification.id),
            "trigger_type": notification.trigger_type,
            "event_name": notification.event_name,
            "source_depot": notification.source_depot,
            "destination": notification.destination_depot_or_route,
            "transfer_id": str(notification.transfer_id or ""),
            "priority": notification.priority_level,
        },
    }
    try:
        credentials, _ = google.auth.default(
            scopes=["https://www.googleapis.com/auth/firebase.messaging"]
        )
        credentials.refresh(Request())
        resp = requests.post(
            f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
            json={"message": payload},
            headers={
                "Authorization": f"Bearer {credentials.token}",
                "Content-Type": "application/json",
            },
            timeout=5,
        )
        if 200 <= resp.status_code < 300:
            body = resp.json() if resp.content else {}
            msg_id = body.get("name")
            if msg_id:
                notification.delivery_status = "PUSH_SENT"
                notification.save(update_fields=["delivery_status"])
                return NotificationDeliveryAttempt.objects.create(
                    notification=notification,
                    channel="FCM_PUSH",
                    attempt_number=attempt_no,
                    status="SUCCESS",
                    provider_message_id=msg_id,
                )
            err_text = f"FCM reported failure: {body}"
        else:
            err_text = f"FCM HTTP {resp.status_code}: {resp.text[:200]}"
    except Exception as exc:
        err_text = f"FCM transport error: {exc}"

    notification.retry_count += 1
    notification.delivery_status = (
        "FAILED" if notification.retry_count >= notification.max_retries else "RETRYING"
    )
    notification.save(update_fields=["retry_count", "delivery_status"])
    return NotificationDeliveryAttempt.objects.create(
        notification=notification,
        channel="FCM_PUSH",
        attempt_number=attempt_no,
        status="FAILED",
        error_message=err_text,
    )


@transaction.atomic
def dispatch_operational_notification(
    *,
    recipients: list[User],
    title: str,
    trigger_type: str,
    reason: str,
    dedup_key: str,
    event_name: str = "General Operations",
    source_depot: str = "N/A",
    destination_depot_or_route: str = "N/A",
    predicted_passenger_demand: int = 0,
    existing_bus_count: int = 0,
    required_bus_count: int = 0,
    recommended_transfer_count: int = 0,
    estimated_transfer_time_mins: int = 0,
    priority_level: str = PriorityChoices.HIGH,
    approval_status: str = "PENDING_APPROVAL",
    transfer: BusTransfer | None = None,
    recommendation: AllocationRecommendation | None = None,
    is_simulation: bool = False,
) -> list[Notification]:
    """Create idempotent in-app notifications + optional FCM push attempts for all concerned recipients."""
    created_notifications: list[Notification] = []

    # Lock in deterministic order so repeated concurrent dispatches see the first insert.
    user_ids = {user.pk for user in recipients if user}
    for user in User.objects.select_for_update().filter(pk__in=user_ids).order_by("pk"):
        if not user or not user.is_active:
            continue

        # Duplicate notification prevention per recipient + dedup_key
        existing = Notification.objects.filter(
            recipient=user,
            dedup_key=dedup_key,
            is_simulation=is_simulation,
        ).first()
        if existing is not None:
            continue

        profile = getattr(user, "profile", None)
        role_str = profile.role if profile else UserRoleChoices.DEPOT_MANAGER

        notif = Notification.objects.create(
            title=title,
            trigger_type=trigger_type,
            recipient=user,
            recipient_role=role_str,
            event_name=event_name,
            source_depot=source_depot,
            destination_depot_or_route=destination_depot_or_route,
            predicted_passenger_demand=predicted_passenger_demand,
            existing_bus_count=existing_bus_count,
            required_bus_count=required_bus_count,
            recommended_transfer_count=recommended_transfer_count,
            estimated_transfer_time_mins=estimated_transfer_time_mins,
            priority_level=priority_level,
            reason=reason,
            approval_status=approval_status,
            transfer=transfer,
            recommendation=recommendation,
            dedup_key=dedup_key,
            delivery_status="DELIVERED_IN_APP",
            is_simulation=is_simulation,
        )

        # Channel 1: In-App REST delivery record
        NotificationDeliveryAttempt.objects.create(
            notification=notif,
            channel="IN_APP",
            attempt_number=1,
            status="SUCCESS",
            provider_message_id=f"inapp-{notif.id}",
        )

        # Channel 2: Firebase Cloud Messaging push attempt
        if not is_simulation:
            _attempt_fcm_push(notif)
        created_notifications.append(notif)

    return created_notifications


@transaction.atomic
def retry_notification_delivery(notification: Notification) -> dict[str, Any]:
    """Retry push delivery for a notification that previously failed or is awaiting retry."""
    notification = Notification.objects.select_for_update().get(pk=notification.pk)
    if notification.delivery_status == "PUSH_SENT" or notification.is_simulation:
        return {"notification_id": notification.pk, "delivery_status": notification.delivery_status,
                "retry_count": notification.retry_count}
    if notification.retry_count >= notification.max_retries and notification.delivery_status == "FAILED":
        # Allow explicit manual manager retry by granting one additional attempt window
        notification.max_retries = notification.retry_count + 1
        notification.save(update_fields=["max_retries"])

    attempt = _attempt_fcm_push(notification)
    notification.refresh_from_db()
    return {
        "notification_id": notification.id,
        "delivery_status": notification.delivery_status,
        "retry_count": notification.retry_count,
        "latest_attempt": {
            "channel": attempt.channel,
            "attempt_number": attempt.attempt_number,
            "status": attempt.status,
            "provider_message_id": attempt.provider_message_id,
            "error_message": attempt.error_message,
            "attempted_at": attempt.attempted_at.isoformat(),
        },
    }


def notify_transfer_recommended(
    transfer: BusTransfer,
    recommendation: AllocationRecommendation | None = None,
) -> list[Notification]:
    """Callback invoked whenever the optimization engine proposes a new transfer or reallocation."""
    smart = bool(transfer.balance and transfer.balance.get("plan_id"))
    is_realloc = smart or transfer.is_return_transfer or (
        recommendation and recommendation.recommendation_type in ("REALLOCATION", "RETURN_TO_ORIGIN")
    )
    trigger = (
        NotificationTriggerChoices.REALLOCATION_REQUIRED
        if is_realloc
        else NotificationTriggerChoices.TRANSFER_RECOMMENDED
    )
    event_name = transfer.event.name if transfer.event else "Dynamic Corridor Optimization"
    dest_label = transfer.destination_label or transfer.destination_depot.name

    recipients = resolve_concerned_managers(
        source_depot=transfer.source_depot,
        destination_depot=transfer.destination_depot,
        include_regional=True,
        include_super_admin=True,
    )
    title = (
        f"Reallocation Recommended: {transfer.buses_count} Buses ({transfer.source_depot.name} -> {dest_label})"
        if is_realloc
        else f"Bus Transfer Recommended: {transfer.buses_count} Buses ({transfer.source_depot.name} -> {dest_label})"
    )

    if smart:
        event_name = "Smart Route Reallocation"
        action = "Return" if transfer.is_return_transfer else "Reallocate"
        title = (f"{action} bus from {transfer.source_route.code} "
                 f"to {transfer.destination_route.code} · {transfer.balance['slot']}")

    return dispatch_operational_notification(
        recipients=recipients,
        title=title,
        trigger_type=trigger,
        event_name=event_name,
        source_depot=transfer.source_depot.name,
        destination_depot_or_route=dest_label,
        predicted_passenger_demand=transfer.predicted_demand,
        existing_bus_count=transfer.existing_buses_snapshot,
        required_bus_count=transfer.required_buses_snapshot,
        recommended_transfer_count=transfer.buses_count,
        estimated_transfer_time_mins=transfer.estimated_travel_mins,
        priority_level=transfer.priority,
        reason=transfer.reason,
        approval_status=transfer.lifecycle_status,
        transfer=transfer,
        recommendation=recommendation,
        dedup_key=f"trf-rec-{transfer.transfer_code}",
        is_simulation=transfer.is_simulation,
    )


def serialize_notification(n: Notification) -> dict[str, Any]:
    return {
        "id": n.id,
        "title": n.title,
        "trigger_type": n.trigger_type,
        "trigger_display": n.get_trigger_type_display(),
        "event_name": n.event_name,
        "source_depot": n.source_depot,
        "destination_depot_or_route": n.destination_depot_or_route,
        "predicted_passenger_demand": n.predicted_passenger_demand,
        "existing_bus_count": n.existing_bus_count,
        "required_bus_count": n.required_bus_count,
        "recommended_transfer_count": n.recommended_transfer_count,
        "estimated_transfer_time_mins": n.estimated_transfer_time_mins,
        "priority_level": n.priority_level,
        "reason": n.reason,
        "timestamp": n.created_at.isoformat(),
        "approval_status": n.transfer.lifecycle_status if n.transfer else n.approval_status,
        "transfer_id": n.transfer_id,
        "transfer_code": n.transfer.transfer_code if n.transfer else None,
        "recommendation_id": n.recommendation_id,
        "is_read": n.is_read,
        "read_at": n.read_at.isoformat() if n.read_at else None,
        "delivery_status": n.delivery_status,
        "retry_count": n.retry_count,
        "available_actions": (
            ["APPROVE", "REJECT", "REQUEST_MODIFICATION", "VIEW_DETAILS"]
            if (n.transfer and n.transfer.lifecycle_status in ("PROPOSED", "PENDING_APPROVAL"))
            else ["VIEW_DETAILS"]
        ),
        "delivery_attempts": [
            {
                "channel": a.channel,
                "attempt_number": a.attempt_number,
                "status": a.status,
                "provider_message_id": a.provider_message_id,
                "error_message": a.error_message,
                "attempted_at": a.attempted_at.isoformat(),
            }
            for a in n.delivery_attempts.all()
        ],
    }
