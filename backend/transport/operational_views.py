"""Operational REST API Views (v2) for Smart Transport AI.

Covers:
- Depot Management & Live Demand Map (`flutter_map` Geo/Corridor payload)
- Bus & Driver Management + Driver Assignment Portal
- Route Management & Event Management (including Event Completion -> Reallocation)
- Multi-Source Crowd Monitoring (Manual, Schedule, Ticketing, Simulation, Optional CCTV/GPS status)
- Dynamic OR-Tools Bus Allocation & Post-Peak Automatic Reallocation
- Multi-Stage Transfer Approvals, Execution Lifecycle, Allocation History & Audit Logs
- Rich Manager Notification Center (Unread badges, 13-field cards, inline decisions, retries)
- Interactive Crowd & Fleet Simulation Dashboard (Strictly isolated from operational records)
- System AI & Optimization Settings
"""

from __future__ import annotations

import math
from datetime import date, datetime, timedelta
from typing import Any

from django.conf import settings
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import serializers, status
from rest_framework.response import Response
from rest_framework.views import APIView

from machine_learning.demand_pipeline import load_or_train_best_bundle, predict_route_interval_demand
from .models import PassengerRecord
from machine_learning.optimization_engine import (
    ACTIVE_TRANSFER_STATES,
    DemandNode,
    SupplyNode,
    benchmark_fixed_vs_dynamic_allocation,
    build_live_depot_supply_node,
    evaluate_post_peak_reallocation,
    materialize_allocation_plan,
    solve_fleet_allocation_ortools,
)

from .models import (
    AllocationHistory,
    AllocationRecommendation,
    AuditLog,
    Bus,
    BusSchedule,
    BusStatusChoices,
    BusTransfer,
    CrowdObservation,
    CrowdSourceChoices,
    Depot,
    Driver,
    Event,
    EventTypeChoices,
    Notification,
    NotificationTriggerChoices,
    PriorityChoices,
    Route,
    SystemOptimizationSetting,
    TransferLifecycleChoices,
    TransportOperator,
    UserRoleChoices,
)
from .notification_service import (
    dispatch_operational_notification,
    notify_transfer_recommended,
    resolve_concerned_managers,
    retry_notification_delivery,
    serialize_notification,
)
from .permissions import (
    IsAuthenticatedRole,
    IsManagerOrAdmin,
    IsManagerOrAdminWriteAuthenticatedRead,
    IsSuperAdminOrReadOnlyForAuthenticated,
    get_user_profile,
    get_user_role,
)
from .workflow_service import (
    advance_transfer_execution,
    execute_transfer_decision,
    serialize_transfer,
)


def _serialize_depot_summary(depot: Depot) -> dict[str, Any]:
    buses = depot.present_buses.filter(is_simulation=False)
    total = buses.count()
    operating = buses.filter(status=BusStatusChoices.OPERATING).count()
    available = buses.filter(status=BusStatusChoices.AVAILABLE).count()
    allocated_temp = buses.filter(status=BusStatusChoices.ALLOCATED_TEMP).count()
    in_transit = buses.filter(status=BusStatusChoices.IN_TRANSIT).count()
    maintenance = buses.filter(status=BusStatusChoices.MAINTENANCE).count()
    breakdown = buses.filter(status=BusStatusChoices.BREAKDOWN).count()
    reserved = buses.filter(status=BusStatusChoices.RESERVED).count()
    supply_node = build_live_depot_supply_node(depot, is_simulation=False)

    return {
        "id": depot.id,
        "code": depot.code,
        "name": depot.name,
        "operator_code": depot.operator.code,
        "region": depot.region,
        "city": depot.city,
        "latitude": depot.latitude,
        "longitude": depot.longitude,
        "total_capacity": depot.total_capacity,
        "min_reserve_buses": depot.min_reserve_buses,
        "address": depot.address,
        "is_active": depot.is_active,
        "fleet": {
            "total_buses": total,
            "operating_buses": operating,
            "available_surplus_buses": available,
            "temporarily_allocated_in": allocated_temp,
            "in_transit_buses": in_transit,
            "maintenance_buses": maintenance,
            "breakdown_buses": breakdown,
            "reserved_buses": reserved,
            "releasable_surplus_buses": supply_node.releasable_buses,
            "min_protected_buses": supply_node.min_protected_buses,
            "available_drivers": supply_node.available_drivers,
        },
        "routes_count": depot.routes.filter(is_active=True).count(),
    }


class DepotManagementView(APIView):
    """List all depots with live fleet/surplus breakdowns or create a new depot (Super Admin)."""

    permission_classes = [IsSuperAdminOrReadOnlyForAuthenticated]

    def get(self, request):
        depots = Depot.objects.select_related("operator").order_by("name")
        items = [_serialize_depot_summary(d) for d in depots]
        return Response(
            {
                "count": len(items),
                "total_releasable_surplus": sum(
                    i["fleet"]["releasable_surplus_buses"] for i in items
                ),
                "depots": items,
            }
        )

    def post(self, request):
        data = request.data
        op_code = (data.get("operator_code") or "KSRTC").strip().upper()
        operator = TransportOperator.objects.filter(code=op_code).first() or TransportOperator.objects.first()
        code = str(data.get("code") or "").strip().upper()
        name = str(data.get("name") or "").strip()
        if not code or not name:
            return Response(
                {"detail": "Depot 'code' and 'name' are required."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if Depot.objects.filter(code=code).exists() or Depot.objects.filter(name__iexact=name).exists():
            return Response(
                {"detail": "A depot with this code or name already exists."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        depot = Depot.objects.create(
            code=code,
            name=name,
            operator=operator,
            region=str(data.get("region") or "Ramanagara Division"),
            city=str(data.get("city") or name),
            latitude=float(data.get("latitude", 12.7150)),
            longitude=float(data.get("longitude", 77.2813)),
            total_capacity=int(data.get("total_capacity", 80)),
            min_reserve_buses=int(data.get("min_reserve_buses", 2)),
            address=str(data.get("address") or ""),
        )
        AuditLog.objects.create(
            actor=request.user,
            actor_username=request.user.username,
            actor_role=get_user_role(request.user) or "SUPER_ADMIN",
            action="DEPOT_CREATED",
            entity_type="Depot",
            entity_id=depot.code,
            description=f"Created depot {depot.name} ({depot.code}).",
        )
        return Response(_serialize_depot_summary(depot), status=status.HTTP_201_CREATED)


class DepotDetailManageView(APIView):
    """Update depot capacity, reserve floor, or coordinates."""

    permission_classes = [IsManagerOrAdmin]

    def patch(self, request, depot_id: int):
        depot = get_object_or_404(Depot.objects.select_related("operator"), id=depot_id)
        for field in ("region", "city", "address"):
            if field in request.data:
                setattr(depot, field, str(request.data[field]))
        for num_field in ("total_capacity", "min_reserve_buses"):
            if num_field in request.data:
                setattr(depot, num_field, max(0, int(request.data[num_field])))
        for flt_field in ("latitude", "longitude"):
            if flt_field in request.data:
                setattr(depot, flt_field, float(request.data[flt_field]))
        if "is_active" in request.data:
            depot.is_active = bool(request.data["is_active"])
        depot.save()
        return Response(_serialize_depot_summary(depot))


class LiveDemandMapOverviewView(APIView):
    """Geospatial intelligence payload for OpenStreetMap (`flutter_map`) live demand & transfer map."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        depots = list(Depot.objects.select_related("operator").filter(is_active=True))
        depot_markers = [_serialize_depot_summary(d) for d in depots]

        routes = list(Route.objects.select_related("depot").filter(is_active=True))
        bundle = load_or_train_best_bundle() if PassengerRecord.objects.exists() else None
        route_lines = []
        for rt in routes:
            pred = predict_route_interval_demand(rt, target_date=timezone.localdate(), bundle=bundle, persist=False)
            route_lines.append(
                {
                    "route_id": rt.id,
                    "code": rt.code,
                    "name": rt.name,
                    "depot_name": rt.depot.name,
                    "origin": rt.origin,
                    "destination": rt.destination,
                    "origin_lat": rt.origin_lat,
                    "origin_lng": rt.origin_lng,
                    "destination_lat": rt.destination_lat,
                    "destination_lng": rt.destination_lng,
                    "demand_level": pred["demand_level"],
                    "predicted_passengers": pred["predicted_passengers"],
                    "shortage_buses": pred["shortage_buses"],
                    "surplus_buses": pred["surplus_buses"],
                }
            )

        active_transfers = BusTransfer.objects.select_related(
            "source_depot", "destination_depot", "event"
        ).filter(
            is_simulation=False,
            lifecycle_status__in=ACTIVE_TRANSFER_STATES,
        )[:30]

        active_events = Event.objects.filter(
            is_simulation=False,
            status__in=["UPCOMING", "ACTIVE"],
        )[:15]

        return Response(
            {
                "center": {"latitude": 12.74, "longitude": 77.35, "zoom": 9.4},
                "depots": depot_markers,
                "route_corridors": route_lines,
                "active_transfers": [serialize_transfer(t) for t in active_transfers],
                "events": [
                    {
                        "id": ev.id,
                        "name": ev.name,
                        "event_type": ev.event_type,
                        "location_name": ev.location_name,
                        "latitude": ev.latitude,
                        "longitude": ev.longitude,
                        "expected_attendance": ev.expected_attendance,
                        "current_crowd_estimate": ev.current_crowd_estimate,
                        "priority": ev.priority,
                        "status": ev.status,
                    }
                    for ev in active_events
                ],
            }
        )


class BusInventoryListCreateView(APIView):
    """Normalized vehicle-level fleet management tracking original depot, current depot, route, and status."""

    permission_classes = [IsManagerOrAdminWriteAuthenticatedRead]

    def get(self, request):
        depot_q = (request.query_params.get("depot") or "").strip()
        status_q = (request.query_params.get("status") or "").strip()
        displaced_only = request.query_params.get("displaced") == "true"

        qs = Bus.objects.select_related(
            "operator", "original_depot", "current_depot", "current_route"
        ).filter(is_simulation=False)
        if depot_q and depot_q.lower() not in ("all", "all depots"):
            qs = qs.filter(current_depot__name__iexact=depot_q)
        if status_q and status_q.lower() != "all":
            qs = qs.filter(status=status_q.upper())

        buses = list(qs[:200])
        if displaced_only:
            buses = [b for b in buses if b.is_displaced_from_origin]

        return Response(
            {
                "count": len(buses),
                "statuses": [{"value": k, "label": v} for k, v in BusStatusChoices.choices],
                "buses": [
                    {
                        "id": b.id,
                        "registration_number": b.registration_number,
                        "operator": b.operator.code,
                        "original_depot": b.original_depot.name,
                        "current_depot": b.current_depot.name,
                        "current_route": b.current_route.name if b.current_route else None,
                        "service_type": b.service_type,
                        "capacity": b.capacity,
                        "status": b.status,
                        "is_displaced_from_origin": b.is_displaced_from_origin,
                        "in_cooldown": b.in_cooldown,
                        "last_transfer_at": b.last_transfer_at.isoformat() if b.last_transfer_at else None,
                    }
                    for b in buses
                ],
            }
        )

    def post(self, request):
        data = request.data
        reg = str(data.get("registration_number") or "").strip().upper()
        depot_id = data.get("depot_id")
        if not reg or not depot_id:
            return Response(
                {"detail": "'registration_number' and 'depot_id' are required."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if Bus.objects.filter(registration_number=reg).exists():
            return Response(
                {"detail": f"Bus {reg} already exists."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        depot = get_object_or_404(Depot, id=int(depot_id))
        bus = Bus.objects.create(
            registration_number=reg,
            operator=depot.operator,
            original_depot=depot,
            current_depot=depot,
            service_type=str(data.get("service_type") or "Ordinary"),
            capacity=int(data.get("capacity", 50)),
            status=str(data.get("status") or BusStatusChoices.AVAILABLE),
        )
        return Response(
            {
                "id": bus.id,
                "registration_number": bus.registration_number,
                "current_depot": depot.name,
                "status": bus.status,
            },
            status=status.HTTP_201_CREATED,
        )


class BusDetailUpdateView(APIView):
    """Update individual bus maintenance/operating status."""

    permission_classes = [IsManagerOrAdmin]

    def patch(self, request, bus_id: int):
        bus = get_object_or_404(Bus, id=bus_id, is_simulation=False)
        if "status" in request.data and request.data["status"] in dict(BusStatusChoices.choices):
            bus.status = request.data["status"]
        if "capacity" in request.data:
            bus.capacity = max(15, int(request.data["capacity"]))
        bus.save()
        return Response(
            {
                "id": bus.id,
                "registration_number": bus.registration_number,
                "status": bus.status,
                "capacity": bus.capacity,
            }
        )


class RouteManagementListCreateView(APIView):
    """Normalized route CRUD with minimum bus service protection settings."""

    permission_classes = [IsManagerOrAdminWriteAuthenticatedRead]

    def get(self, request):
        depot_q = (request.query_params.get("depot") or "").strip()
        search_q = (request.query_params.get("search") or "").strip().lower()
        qs = Route.objects.select_related("depot", "operator").order_by("depot__name", "code")
        if depot_q and depot_q.lower() not in ("all", "all depots"):
            qs = qs.filter(depot__name__iexact=depot_q)

        routes = list(qs)
        if search_q:
            routes = [
                r
                for r in routes
                if search_q in r.name.lower()
                or search_q in r.code.lower()
                or search_q in r.origin.lower()
                or search_q in r.destination.lower()
            ]

        return Response(
            {
                "count": len(routes),
                "routes": [
                    {
                        "id": r.id,
                        "code": r.code,
                        "name": r.name,
                        "depot_id": r.depot_id,
                        "depot_name": r.depot.name,
                        "operator_code": r.operator.code,
                        "origin": r.origin,
                        "destination": r.destination,
                        "distance_km": r.distance_km,
                        "estimated_trip_mins": r.estimated_trip_mins,
                        "service_type": r.service_type,
                        "bus_capacity": r.bus_capacity,
                        "min_buses_required": r.min_buses_required,
                        "scheduled_buses": r.scheduled_buses,
                        "trips_per_bus_per_day": r.trips_per_bus_per_day,
                        "base_frequency_mins": r.base_frequency_mins,
                        "is_active": r.is_active,
                    }
                    for r in routes
                ],
            }
        )

    def post(self, request):
        data = request.data
        depot = get_object_or_404(Depot, id=int(data["depot_id"]))
        code = str(data.get("code") or "").strip().upper()
        origin = str(data.get("origin") or depot.city).strip()
        destination = str(data.get("destination") or "").strip()
        if not code or not destination:
            return Response(
                {"detail": "'code' and 'destination' are required."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        min_buses = max(1, int(data.get("min_buses_required", 1)))
        sched_buses = max(min_buses, int(data.get("scheduled_buses", min_buses + 1)))
        rt, created = Route.objects.update_or_create(
            depot=depot,
            code=code,
            defaults={
                "name": str(data.get("name") or f"{origin} -> {destination}"),
                "operator": depot.operator,
                "origin": origin,
                "destination": destination,
                "origin_lat": depot.latitude,
                "origin_lng": depot.longitude,
                "distance_km": float(data.get("distance_km", 35.0)),
                "estimated_trip_mins": int(data.get("estimated_trip_mins", 60)),
                "service_type": str(data.get("service_type") or "Ordinary"),
                "bus_capacity": int(data.get("bus_capacity", 50)),
                "min_buses_required": min_buses,
                "scheduled_buses": sched_buses,
                "trips_per_bus_per_day": max(1, int(data.get("trips_per_bus_per_day", 4))),
                "base_frequency_mins": max(5, int(data.get("base_frequency_mins", 30))),
                "is_active": True,
            },
        )
        return Response(
            {
                "id": rt.id,
                "code": rt.code,
                "name": rt.name,
                "depot_name": depot.name,
                "min_buses_required": rt.min_buses_required,
                "scheduled_buses": rt.scheduled_buses,
            },
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class RouteManagementDetailView(APIView):
    """Update route service parameters or deactivate a route."""

    permission_classes = [IsManagerOrAdmin]

    def patch(self, request, route_id: int):
        rt = get_object_or_404(Route.objects.select_related("depot"), id=route_id)
        for int_f in (
            "min_buses_required",
            "scheduled_buses",
            "bus_capacity",
            "trips_per_bus_per_day",
            "base_frequency_mins",
        ):
            if int_f in request.data:
                setattr(rt, int_f, max(1, int(request.data[int_f])))
        if rt.scheduled_buses < rt.min_buses_required:
            rt.scheduled_buses = rt.min_buses_required
        if "is_active" in request.data:
            rt.is_active = bool(request.data["is_active"])
        rt.save()
        return Response(
            {
                "id": rt.id,
                "code": rt.code,
                "name": rt.name,
                "min_buses_required": rt.min_buses_required,
                "scheduled_buses": rt.scheduled_buses,
                "is_active": rt.is_active,
            }
        )


class EventManagementListCreateView(APIView):
    """Create, monitor, and manage large-scale events (festivals, stadium matches, public gatherings)."""

    permission_classes = [IsManagerOrAdminWriteAuthenticatedRead]

    def get(self, request):
        events = Event.objects.select_related("primary_depot").filter(is_simulation=False)
        return Response(
            {
                "count": events.count(),
                "event_types": [{"value": k, "label": v} for k, v in EventTypeChoices.choices],
                "events": [
                    {
                        "id": ev.id,
                        "name": ev.name,
                        "event_type": ev.event_type,
                        "location_name": ev.location_name,
                        "latitude": ev.latitude,
                        "longitude": ev.longitude,
                        "primary_depot_id": ev.primary_depot_id,
                        "primary_depot_name": ev.primary_depot.name if ev.primary_depot else None,
                        "start_datetime": ev.start_datetime.isoformat(),
                        "end_datetime": ev.end_datetime.isoformat(),
                        "expected_attendance": ev.expected_attendance,
                        "current_crowd_estimate": ev.current_crowd_estimate,
                        "surge_multiplier": ev.surge_multiplier,
                        "priority": ev.priority,
                        "status": ev.status,
                        "destination_split": ev.destination_split_json,
                        "is_rule_based_surge_estimate": ev.is_rule_based_surge_estimate,
                        "notes": ev.notes,
                    }
                    for ev in events
                ],
            }
        )

    def post(self, request):
        data = request.data
        name = str(data.get("name") or "").strip()
        location_name = str(data.get("location_name") or "").strip()
        if not name or not location_name:
            return Response(
                {"detail": "Event 'name' and 'location_name' are required."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        primary_depot = (
            get_object_or_404(Depot, id=int(data["primary_depot_id"]))
            if data.get("primary_depot_id")
            else Depot.objects.first()
        )
        now = timezone.now()
        ev = Event.objects.create(
            name=name,
            event_type=str(data.get("event_type") or EventTypeChoices.FESTIVAL),
            location_name=location_name,
            latitude=float(data.get("latitude", primary_depot.latitude if primary_depot else 12.97)),
            longitude=float(data.get("longitude", primary_depot.longitude if primary_depot else 77.59)),
            primary_depot=primary_depot,
            start_datetime=now,
            end_datetime=now + timedelta(hours=int(data.get("duration_hours", 6))),
            expected_attendance=int(data.get("expected_attendance", 5000)),
            current_crowd_estimate=int(data.get("current_crowd_estimate", 1500)),
            surge_multiplier=float(data.get("surge_multiplier", 1.30)),
            priority=str(data.get("priority") or PriorityChoices.HIGH),
            status=str(data.get("status") or "ACTIVE"),
            destination_split_json=data.get("destination_split") or {},
            is_rule_based_surge_estimate=True,
            is_simulation=False,
            notes=str(data.get("notes") or ""),
        )
        if primary_depot:
            ev.affected_depots.add(primary_depot)
            recipients = resolve_concerned_managers(destination_depot=primary_depot)
            req_buses = math.ceil(ev.current_crowd_estimate / 50)
            dispatch_operational_notification(
                recipients=recipients,
                title=f"Event Registered: {ev.name} ({ev.current_crowd_estimate:,} Expected Transit Pax)",
                trigger_type=NotificationTriggerChoices.EVENT_APPROACHING,
                event_name=ev.name,
                source_depot="Regional Pool",
                destination_depot_or_route=f"{primary_depot.name} ({ev.location_name})",
                predicted_passenger_demand=ev.current_crowd_estimate,
                existing_bus_count=primary_depot.present_buses.filter(status=BusStatusChoices.OPERATING).count(),
                required_bus_count=req_buses,
                recommended_transfer_count=0,
                estimated_transfer_time_mins=30,
                priority_level=ev.priority,
                reason=f"{ev.name} at {ev.location_name} requires proactive crowd and fleet readiness.",
                approval_status="INFO",
                dedup_key=f"evt-created-{ev.id}",
            )

        return Response({"id": ev.id, "name": ev.name, "status": ev.status}, status=status.HTTP_201_CREATED)


class EventDetailLifecycleView(APIView):
    """Update event status/crowd; marking an event COMPLETED automatically triggers post-event bus reallocation."""

    permission_classes = [IsManagerOrAdmin]

    def patch(self, request, event_id: int):
        ev = get_object_or_404(Event.objects.select_related("primary_depot"), id=event_id, is_simulation=False)
        new_status = request.data.get("status")
        if "current_crowd_estimate" in request.data:
            ev.current_crowd_estimate = max(0, int(request.data["current_crowd_estimate"]))
        if new_status in ("UPCOMING", "ACTIVE", "COMPLETED", "CANCELLED"):
            ev.status = new_status
        ev.save()

        reallocation_result = None
        if ev.status == "COMPLETED":
            demand_drop_map = {}
            if ev.primary_depot_id:
                demand_drop_map[ev.primary_depot_id] = max(200, int(ev.current_crowd_estimate * 0.30))
            reallocation_result = evaluate_post_peak_reallocation(
                current_demand_by_depot=demand_drop_map,
                force_event_completed=True,
                is_simulation=False,
                requested_by=request.user,
                materialize=True,
                notify_callback=notify_transfer_recommended,
            )

        return Response(
            {
                "id": ev.id,
                "name": ev.name,
                "status": ev.status,
                "current_crowd_estimate": ev.current_crowd_estimate,
                "post_event_reallocation": reallocation_result,
            }
        )


class CrowdMonitoringView(APIView):
    """Multi-source crowd reporting & live surge recalculation endpoint.

    Honesty guarantee: Optional CCTV and GPS connectors report `connected: false` unless an external
    live telemetry endpoint is configured. Submitting a crowd report or simulated crowd slider change
    immediately recalculates demand, detects shortages, runs OR-Tools allocation, and notifies managers.
    """

    permission_classes = [IsManagerOrAdminWriteAuthenticatedRead]

    def get(self, request):
        obs = list(
            CrowdObservation.objects.select_related("depot", "route", "event", "reported_by")
            .filter(is_simulation=False)
            .order_by("-observed_at")[:40]
        )
        return Response(
            {
                "sources_supported": [
                    {"source": CrowdSourceChoices.MANUAL_MANAGER, "status": "ACTIVE", "live": True},
                    {"source": CrowdSourceChoices.HISTORICAL, "status": "ACTIVE", "live": True},
                    {"source": CrowdSourceChoices.EVENT_SCHEDULE, "status": "ACTIVE", "live": True},
                    {"source": CrowdSourceChoices.TICKETING, "status": "ACTIVE", "live": True},
                    {"source": CrowdSourceChoices.SIMULATED_REALTIME, "status": "ACTIVE_SIMULATION_MODE", "live": False},
                    {
                        "source": CrowdSourceChoices.CCTV_OPTIONAL,
                        "status": "OPTIONAL_CONNECTOR_NOT_CONNECTED",
                        "live": False,
                        "disclosure": "No physical CCTV camera stream connected; connector hook ready.",
                    },
                    {
                        "source": CrowdSourceChoices.GPS_OPTIONAL,
                        "status": "OPTIONAL_CONNECTOR_NOT_CONNECTED",
                        "live": False,
                        "disclosure": "No live depot GPS AVL feed connected; connector hook ready.",
                    },
                ],
                "count": len(obs),
                "observations": [
                    {
                        "id": o.id,
                        "location_name": o.location_name,
                        "depot_name": o.depot.name if o.depot else None,
                        "route_name": o.route.name if o.route else None,
                        "event_name": o.event.name if o.event else None,
                        "observed_crowd_count": o.observed_crowd_count,
                        "estimated_waiting_passengers": o.estimated_waiting_passengers,
                        "bus_occupancy_pct": o.bus_occupancy_pct,
                        "source": o.source,
                        "reported_by": o.reported_by.username if o.reported_by else "system",
                        "observed_at": o.observed_at.isoformat(),
                        "notes": o.notes,
                    }
                    for o in obs
                ],
            }
        )

    def post(self, request):
        data = request.data
        depot = (
            get_object_or_404(Depot.objects.select_related("operator"), id=int(data["depot_id"]))
            if data.get("depot_id")
            else Depot.objects.select_related("operator").filter(name__iexact=data.get("depot", "Ramanagara")).first()
            or Depot.objects.select_related("operator").first()
        )
        route = Route.objects.filter(id=int(data["route_id"])).first() if data.get("route_id") else None
        event = Event.objects.filter(id=int(data["event_id"])).first() if data.get("event_id") else None

        crowd_count = max(0, int(data.get("observed_crowd_count", 0)))
        source = str(data.get("source") or CrowdSourceChoices.MANUAL_MANAGER)
        if source in (CrowdSourceChoices.CCTV_OPTIONAL, CrowdSourceChoices.GPS_OPTIONAL):
            return Response(
                {
                    "detail": (
                        f"{source} live hardware feed is not connected. Use MANUAL_MANAGER, "
                        "TICKETING, EVENT_SCHEDULE, or SIMULATED_REALTIME."
                    )
                },
                status=status.HTTP_400_BAD_REQUEST,
            )

        location_name = str(
            data.get("location_name")
            or (route.name if route else (event.location_name if event else f"{depot.name} Bus Terminal"))
        )
        bus_capacity = int(data.get("bus_capacity", 50))
        existing_buses = int(
            data.get(
                "existing_buses",
                route.scheduled_buses
                if route
                else depot.present_buses.filter(
                    is_simulation=False,
                    status__in=[BusStatusChoices.OPERATING, BusStatusChoices.ALLOCATED_TEMP],
                ).count(),
            )
        )
        occ_pct = round((crowd_count / max(1, existing_buses * bus_capacity)) * 100.0, 1)

        simulated = source == CrowdSourceChoices.SIMULATED_REALTIME
        if source not in CrowdSourceChoices.values or bus_capacity < 1 or existing_buses < 0:
            return Response({"detail": "Invalid crowd source, capacity or bus count."}, status=400)
        obs = CrowdObservation(
            depot=depot,
            route=route,
            event=event,
            location_name=location_name,
            observed_crowd_count=crowd_count,
            estimated_waiting_passengers=max(0, crowd_count - existing_buses * bus_capacity),
            bus_occupancy_pct=occ_pct,
            source=source,
            reported_by=request.user,
            is_simulation=simulated,
            notes=str(data.get("notes") or ""),
        )

        if not simulated:
            obs.save()

        # Automatically recalculate demand, detect shortage or drop, and trigger OR-Tools or Reallocation!
        required_buses = math.ceil(crowd_count / max(1, bus_capacity))
        shortage = max(0, required_buses - existing_buses)
        auto_materialize = not simulated and bool(data.get("auto_recommend_transfers", True))

        generated_plan = None
        created_transfers = []
        reallocation_check = None

        if shortage > 0:
            priority = (
                PriorityChoices.CRITICAL
                if shortage >= 10 or occ_pct >= 130.0
                else PriorityChoices.HIGH
            )
            if not simulated:
                recipients = resolve_concerned_managers(destination_depot=depot)
                dispatch_operational_notification(
                    recipients=recipients,
                    title=f"Crowd Surge & Bus Shortage at {location_name} ({crowd_count:,} Pax, -{shortage} Buses)",
                    trigger_type=(
                        NotificationTriggerChoices.EMERGENCY_SHORTAGE
                        if priority == PriorityChoices.CRITICAL
                        else NotificationTriggerChoices.DEMAND_INCREASE
                    ),
                    event_name=event.name if event else "Live Crowd Monitoring",
                    source_depot="Nearby Eligible Depots",
                    destination_depot_or_route=location_name,
                    predicted_passenger_demand=crowd_count,
                    existing_bus_count=existing_buses,
                    required_bus_count=required_buses,
                    recommended_transfer_count=shortage,
                    estimated_transfer_time_mins=30,
                    priority_level=priority,
                    reason=(
                        f"Reported crowd of {crowd_count:,} passengers at {location_name} ({source}) "
                        f"requires {required_buses} buses vs {existing_buses} existing."
                    ),
                    approval_status="OPTIMIZING",
                    dedup_key=f"crowd-surge-{obs.id}",
                )

            donor_depots = Depot.objects.select_related("operator").filter(is_active=True).exclude(id=depot.id)
            supplies = [build_live_depot_supply_node(d, is_simulation=False) for d in donor_depots]
            d_node = DemandNode(
                key=f"crowd-{obs.id}",
                depot_id=depot.id,
                depot_name=depot.name,
                operator_code=depot.operator.code,
                allow_inter_operator=depot.operator.allow_inter_operator_sharing,
                latitude=depot.latitude,
                longitude=depot.longitude,
                predicted_passengers=crowd_count,
                bus_capacity=bus_capacity,
                trips_per_bus=1,
                existing_buses=existing_buses,
                priority=priority,
                destination_route_id=route.id if route else None,
                destination_label=location_name,
            )
            generated_plan = solve_fleet_allocation_ortools(supplies, [d_node])
            if auto_materialize and generated_plan["allocations"]:
                created_transfers = materialize_allocation_plan(
                    generated_plan,
                    event=event,
                    requested_by=request.user,
                    recommendation_type=(
                        "EMERGENCY_SHORTAGE"
                        if priority == PriorityChoices.CRITICAL
                        else "INITIAL_ALLOCATION"
                    ),
                    is_simulation=False,
                    notify_callback=notify_transfer_recommended,
                )
        elif not simulated:
            # Crowd decreased or within capacity -> evaluate whether active borrowed buses at this depot can be released!
            reallocation_check = evaluate_post_peak_reallocation(
                current_demand_by_depot={depot.id: crowd_count},
                force_event_completed=bool(data.get("force_reallocation_check", False)),
                is_simulation=False,
                requested_by=request.user,
                materialize=auto_materialize,
                notify_callback=notify_transfer_recommended,
            )

        return Response(
            {
                "is_simulation": simulated,
                "observation_id": obs.id,
                "location_name": location_name,
                "observed_crowd_count": crowd_count,
                "bus_occupancy_pct": occ_pct,
                "required_buses": required_buses,
                "existing_buses": existing_buses,
                "shortage_buses": shortage,
                "optimization_plan": generated_plan,
                "created_transfers": [serialize_transfer(t) for t in created_transfers],
                "reallocation_evaluation": reallocation_check,
            },
            status=status.HTTP_201_CREATED,
        )


class DynamicAllocationOptimizeView(APIView):
    """Run Google OR-Tools fleet allocation across live or specified depot demands & optionally materialize transfers."""

    permission_classes = [IsManagerOrAdmin]

    def get(self, request):
        recs = AllocationRecommendation.objects.select_related(
            "source_depot", "destination_depot", "event"
        ).filter(is_simulation=False)[:30]
        depots = list(Depot.objects.select_related("operator").filter(is_active=True))
        supplies = [build_live_depot_supply_node(d, is_simulation=False) for d in depots]

        return Response(
            {
                "depot_supply_status": [
                    {
                        "depot_id": s.depot_id,
                        "depot_name": s.depot_name,
                        "serviceable_buses": s.total_serviceable_buses,
                        "required_buses": s.required_buses,
                        "min_protected_buses": s.min_protected_buses,
                        "releasable_surplus_buses": s.releasable_buses,
                        "available_drivers": s.available_drivers,
                    }
                    for s in supplies
                ],
                "recommendations_count": len(recs),
                "recommendations": [
                    {
                        "id": r.id,
                        "recommendation_code": r.recommendation_code,
                        "recommendation_type": r.recommendation_type,
                        "event_name": r.event.name if r.event else "Corridor Balancing",
                        "source_depot_name": r.source_depot.name,
                        "destination_depot_name": r.destination_depot.name,
                        "destination_label": r.destination_label,
                        "predicted_demand": r.predicted_demand,
                        "existing_buses": r.existing_buses,
                        "required_buses": r.required_buses,
                        "recommended_buses_count": r.recommended_buses_count,
                        "remaining_shortage": r.remaining_shortage,
                        "distance_km": r.distance_km,
                        "estimated_travel_mins": r.estimated_travel_mins,
                        "estimated_cost_inr": r.estimated_cost_inr,
                        "priority": r.priority,
                        "status": r.status,
                        "solver_name": r.solver_name,
                        "reason": r.reason,
                        "alternative_actions": r.alternative_actions,
                        "created_at": r.created_at.isoformat(),
                    }
                    for r in recs
                ],
            }
        )

    def post(self, request):
        data = request.data
        materialize = bool(data.get("materialize", True))
        event = Event.objects.filter(id=int(data["event_id"])).first() if data.get("event_id") else None

        # Support custom demand targets OR automatic active-event demand evaluation
        raw_demands = data.get("demands") or []
        demand_nodes: list[DemandNode] = []
        target_depot_ids: set[int] = set()

        if raw_demands:
            for idx, item in enumerate(raw_demands):
                dep = get_object_or_404(Depot.objects.select_related("operator"), id=int(item["depot_id"]))
                target_depot_ids.add(dep.id)
                demand_nodes.append(
                    DemandNode(
                        key=f"dem-{idx}",
                        depot_id=dep.id,
                        depot_name=dep.name,
                        operator_code=dep.operator.code,
                        allow_inter_operator=dep.operator.allow_inter_operator_sharing,
                        latitude=dep.latitude,
                        longitude=dep.longitude,
                        predicted_passengers=int(item.get("predicted_passengers", 1500)),
                        bus_capacity=int(item.get("bus_capacity", 50)),
                        trips_per_bus=max(1, int(item.get("trips_per_bus", 1))),
                        existing_buses=int(item.get("existing_buses", 20)),
                        priority=str(item.get("priority") or PriorityChoices.HIGH),
                        destination_label=str(item.get("destination_label") or dep.name),
                        explicit_required_buses=(
                            int(item["required_buses"]) if item.get("required_buses") is not None else None
                        ),
                    )
                )
        elif event and event.primary_depot:
            dep = event.primary_depot
            target_depot_ids.add(dep.id)
            existing_op = dep.present_buses.filter(
                is_simulation=False, status=BusStatusChoices.OPERATING
            ).count()
            splits = event.destination_split_json or {dep.name: 1.0}
            for idx, (corridor_label, share) in enumerate(splits.items()):
                pax = int(round(max(1500, event.current_crowd_estimate) * float(share)))
                ex_share = int(round(existing_op * float(share)))
                demand_nodes.append(
                    DemandNode(
                        key=f"evt-{event.id}-{idx}",
                        depot_id=dep.id,
                        depot_name=dep.name,
                        operator_code=dep.operator.code,
                        allow_inter_operator=dep.operator.allow_inter_operator_sharing,
                        latitude=dep.latitude,
                        longitude=dep.longitude,
                        predicted_passengers=pax,
                        bus_capacity=50,
                        trips_per_bus=1,
                        existing_buses=ex_share,
                        priority=event.priority,
                        destination_label=corridor_label,
                    )
                )
        else:
            # Default: evaluate Mysuru & Ramanagara peak surge against regional surplus pool
            mys = Depot.objects.select_related("operator").filter(code="MYS").first()
            if mys:
                target_depot_ids.add(mys.id)
                demand_nodes.append(
                    DemandNode(
                        key="auto-mys",
                        depot_id=mys.id,
                        depot_name=mys.name,
                        operator_code=mys.operator.code,
                        allow_inter_operator=True,
                        latitude=mys.latitude,
                        longitude=mys.longitude,
                        predicted_passengers=2750,
                        bus_capacity=50,
                        trips_per_bus=1,
                        existing_buses=40,
                        priority=PriorityChoices.CRITICAL,
                        destination_label="Mysuru Peak Surge",
                    )
                )

        donor_depots = Depot.objects.select_related("operator").filter(is_active=True).exclude(
            id__in=target_depot_ids
        )
        supply_overrides: dict[int, tuple[int | None, int | None]] = {}
        for s_ov in data.get("supplies") or []:
            supply_overrides[int(s_ov["depot_id"])] = (
                int(s_ov["required_buses"]) if s_ov.get("required_buses") is not None else None,
                int(s_ov["serviceable_buses"]) if s_ov.get("serviceable_buses") is not None else None,
            )

        supplies = [
            build_live_depot_supply_node(
                d,
                required_buses_override=supply_overrides.get(d.id, (None, None))[0],
                total_serviceable_override=supply_overrides.get(d.id, (None, None))[1],
                is_simulation=False,
            )
            for d in donor_depots
        ]

        benchmark = benchmark_fixed_vs_dynamic_allocation(supplies, demand_nodes)
        plan = benchmark["plan"]

        transfers = []
        if materialize and plan["allocations"]:
            transfers = materialize_allocation_plan(
                plan,
                event=event,
                requested_by=request.user,
                is_simulation=False,
                notify_callback=notify_transfer_recommended,
            )

        return Response(
            {
                "plan": plan,
                "benchmark": {k: v for k, v in benchmark.items() if k != "plan"},
                "created_transfers": [serialize_transfer(t) for t in transfers],
            }
        )


class AutomaticReallocationEvaluateView(APIView):
    """Inspect displaced temporary buses and trigger automatic return-to-origin or secondary reallocation."""

    permission_classes = [IsManagerOrAdmin]

    def get(self, request):
        displaced_buses = Bus.objects.select_related(
            "original_depot", "current_depot", "current_route"
        ).filter(is_simulation=False).exclude(original_depot=models_F_current_depot()) if False else [
            b
            for b in Bus.objects.select_related(
                "original_depot", "current_depot", "current_route"
            ).filter(is_simulation=False)
            if b.is_displaced_from_origin
        ]

        active_temp_transfers = BusTransfer.objects.select_related(
            "source_depot", "destination_depot", "event"
        ).filter(
            is_simulation=False,
            lifecycle_status__in=[
                TransferLifecycleChoices.ACTIVE,
                TransferLifecycleChoices.REALLOCATION_REQUESTED,
                TransferLifecycleChoices.RETURNED,
                TransferLifecycleChoices.REALLOCATED,
            ],
        )[:30]

        preview = evaluate_post_peak_reallocation(materialize=False, is_simulation=False)

        return Response(
            {
                "displaced_buses_count": len(displaced_buses),
                "displaced_buses": [
                    {
                        "id": b.id,
                        "registration_number": b.registration_number,
                        "original_depot": b.original_depot.name,
                        "current_depot": b.current_depot.name,
                        "current_route": b.current_route.name if b.current_route else None,
                        "status": b.status,
                        "in_cooldown": b.in_cooldown,
                    }
                    for b in displaced_buses
                ],
                "active_or_recent_reallocation_transfers": [
                    serialize_transfer(t) for t in active_temp_transfers
                ],
                "live_evaluation": preview,
            }
        )

    def post(self, request):
        data = request.data
        raw_demand_map = data.get("current_demand_by_depot") or {}
        demand_map = {int(k): int(v) for k, v in raw_demand_map.items()}
        force = bool(data.get("force_event_completed", False))
        materialize = bool(data.get("materialize", True))

        secondary_nodes: list[DemandNode] = []
        for idx, item in enumerate(data.get("secondary_shortages") or []):
            dep = get_object_or_404(Depot.objects.select_related("operator"), id=int(item["depot_id"]))
            secondary_nodes.append(
                DemandNode(
                    key=f"sec-{idx}",
                    depot_id=dep.id,
                    depot_name=dep.name,
                    operator_code=dep.operator.code,
                    allow_inter_operator=True,
                    latitude=dep.latitude,
                    longitude=dep.longitude,
                    predicted_passengers=int(item.get("predicted_passengers", 1500)),
                    bus_capacity=50,
                    trips_per_bus=1,
                    existing_buses=int(item.get("existing_buses", 20)),
                    priority=str(item.get("priority") or PriorityChoices.HIGH),
                    destination_label=str(item.get("destination_label") or dep.name),
                )
            )

        res = evaluate_post_peak_reallocation(
            current_demand_by_depot=demand_map,
            secondary_shortages=secondary_nodes,
            force_event_completed=force,
            is_simulation=False,
            requested_by=request.user,
            materialize=materialize,
            notify_callback=notify_transfer_recommended,
        )
        return Response(res)


class TransferListView(APIView):
    """List operational BusTransfers with role/depot filtering, real DB status counts, and full approval audit trail."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        status_q = (request.query_params.get("status") or "").strip().upper()
        base_qs = BusTransfer.objects.select_related(
            "source_depot",
            "destination_depot",
            "assigned_driver",
            "event",
            "recommendation",
        ).prefetch_related("assigned_buses", "approvals", "approvals__approver").filter(
            is_simulation=False
        )

        role = get_user_role(request.user)
        if role == UserRoleChoices.DRIVER:
            drv = getattr(request.user, "driver_record", None)
            if drv:
                base_qs = base_qs.filter(source_depot_id=drv.current_depot_id) | base_qs.filter(
                    assigned_driver=drv
                )

        status_counts = {
            "ALL": base_qs.count(),
            "PROPOSED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.PROPOSED).count(),
            "PENDING_APPROVAL": base_qs.filter(
                lifecycle_status__in=[
                    TransferLifecycleChoices.PENDING_APPROVAL,
                    TransferLifecycleChoices.PROPOSED,
                ]
            ).count(),
            "APPROVED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.APPROVED).count(),
            "DISPATCHED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.DISPATCHED).count(),
            "IN_TRANSIT": base_qs.filter(lifecycle_status=TransferLifecycleChoices.IN_TRANSIT).count(),
            "ARRIVED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.ARRIVED).count(),
            "ACTIVE": base_qs.filter(lifecycle_status=TransferLifecycleChoices.ACTIVE).count(),
            "REALLOCATION_REQUESTED": base_qs.filter(
                lifecycle_status=TransferLifecycleChoices.REALLOCATION_REQUESTED
            ).count(),
            "RETURNED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.RETURNED).count(),
            "REALLOCATED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.REALLOCATED).count(),
            "REJECTED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.REJECTED).count(),
            "CANCELLED": base_qs.filter(lifecycle_status=TransferLifecycleChoices.CANCELLED).count(),
        }

        qs = base_qs
        if status_q and status_q != "ALL":
            if status_q == "PENDING_APPROVAL":
                qs = qs.filter(
                    lifecycle_status__in=[
                        TransferLifecycleChoices.PENDING_APPROVAL,
                        TransferLifecycleChoices.PROPOSED,
                    ]
                )
            else:
                qs = qs.filter(lifecycle_status=status_q)

        transfers = list(qs[:50])
        return Response(
            {
                "count": len(transfers),
                "total_count": status_counts["ALL"],
                "status_counts": status_counts,
                "lifecycle_states": [
                    {"value": k, "label": v} for k, v in TransferLifecycleChoices.choices
                ],
                "transfers": [serialize_transfer(t) for t in transfers],
            }
        )


class TransferActionView(APIView):
    """Execute approval decisions (APPROVE, REJECT, REQUEST_MODIFICATION) or execution steps (DISPATCH, IN_TRANSIT, ARRIVE, ACTIVATE, CANCEL)."""

    permission_classes = [IsAuthenticatedRole]

    def post(self, request, transfer_id: int):
        action = str(request.data.get("action") or "").strip().upper()
        comments = str(request.data.get("comments") or "").strip()

        if action in ("APPROVE", "REJECT", "REQUEST_MODIFICATION"):
            mod_count = (
                int(request.data["modified_buses_count"])
                if request.data.get("modified_buses_count") is not None
                else None
            )
            result = execute_transfer_decision(
                transfer_id,
                actor=request.user,
                action=action,
                stage=request.data.get("stage"),
                comments=comments,
                modified_buses_count=mod_count,
                duration=request.data.get("duration"),
                approve_all_stages=bool(request.data.get("approve_all_stages", False)),
            )
            return Response(result)

        if action in ("DISPATCH", "IN_TRANSIT", "ARRIVE", "ACTIVATE", "CANCEL"):
            delay_mins = int(request.data.get("delay_mins", 0))
            trf_payload = advance_transfer_execution(
                transfer_id,
                actor=request.user,
                transition=action,
                delay_mins=delay_mins,
                notes=comments,
            )
            return Response({"transfer": trf_payload})

        return Response(
            {
                "detail": (
                    "Invalid action. Supported: APPROVE, REJECT, REQUEST_MODIFICATION, "
                    "DISPATCH, IN_TRANSIT, ARRIVE, ACTIVATE, CANCEL."
                )
            },
            status=status.HTTP_400_BAD_REQUEST,
        )


class DriverAssignmentsPortalView(APIView):
    """Driver-focused endpoint returning assigned schedules, active transfer instructions, and trip status updates."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        drv = getattr(request.user, "driver_record", None)
        profile = get_user_profile(request.user)
        depot_id = drv.current_depot_id if drv else (profile.assigned_depot_id if profile else None)

        schedules = BusSchedule.objects.select_related("route", "route__depot", "bus", "driver")
        transfers = BusTransfer.objects.select_related("source_depot", "destination_depot", "event").filter(
            is_simulation=False,
            lifecycle_status__in=[
                TransferLifecycleChoices.APPROVED,
                TransferLifecycleChoices.DISPATCHED,
                TransferLifecycleChoices.IN_TRANSIT,
                TransferLifecycleChoices.ARRIVED,
            ],
        )
        if drv:
            schedules = schedules.filter(driver=drv) | BusSchedule.objects.select_related(
                "route", "route__depot", "bus", "driver"
            ).filter(route__depot_id=depot_id)[:6]
            transfers = transfers.filter(assigned_driver=drv) | transfers.filter(source_depot_id=depot_id)
        elif depot_id:
            schedules = schedules.filter(route__depot_id=depot_id)
            transfers = transfers.filter(source_depot_id=depot_id)

        sched_list = list(schedules[:15])
        trf_list = list(transfers[:15])
        return Response(
            {
                "driver": (
                    {
                        "id": drv.id,
                        "employee_id": drv.employee_id,
                        "full_name": drv.full_name,
                        "depot": drv.current_depot.name,
                        "status": drv.status,
                        "remaining_shift_hours": drv.remaining_shift_hours,
                    }
                    if drv
                    else None
                ),
                "assigned_schedules": [
                    {
                        "id": s.id,
                        "schedule_code": s.schedule_code,
                        "route_name": s.route.name,
                        "depot_name": s.route.depot.name,
                        "bus_number": s.bus.registration_number if s.bus else "TBD",
                        "departure_time": s.departure_time.strftime("%H:%M"),
                        "arrival_time": s.arrival_time.strftime("%H:%M"),
                        "trip_status": s.trip_status,
                    }
                    for s in sched_list
                ],
                "transfer_instructions": [serialize_transfer(t) for t in trf_list],
            }
        )

    def post(self, request):
        sched_id = request.data.get("schedule_id")
        trip_status = str(request.data.get("trip_status") or "").strip().upper()
        if not sched_id or trip_status not in ("DEPARTED", "IN_TRANSIT", "ARRIVED", "COMPLETED"):
            return Response(
                {"detail": "Provide 'schedule_id' and 'trip_status' (DEPARTED/IN_TRANSIT/ARRIVED/COMPLETED)."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        schedules = BusSchedule.objects.all()
        role = get_user_role(request.user)
        if role == UserRoleChoices.DRIVER:
            schedules = schedules.filter(driver__user=request.user)
        elif role == UserRoleChoices.DEPOT_MANAGER:
            schedules = schedules.filter(route__depot_id=request.user.profile.assigned_depot_id)
        sched = get_object_or_404(schedules, id=int(sched_id))
        sched.trip_status = trip_status
        sched.save(update_fields=["trip_status"])
        return Response({"schedule_id": sched.id, "trip_status": sched.trip_status})


class NotificationCenterView(APIView):
    """List user's operational notifications with unread counts, 13 decision fields, and delivery status."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        unread_only = request.query_params.get("unread_only") == "true"
        base_qs = (
            Notification.objects.select_related("transfer")
            .prefetch_related("delivery_attempts")
            .filter(recipient=request.user, is_simulation=False)
        )
        unread_count = base_qs.filter(is_read=False).count()
        qs = base_qs.filter(is_read=False) if unread_only else base_qs
        items = list(qs[:60])

        return Response(
            {
                "unread_count": unread_count,
                "total_count": base_qs.count(),
                "fcm_push_configured": bool(getattr(settings, "FCM_ENABLED", False)),
                "notifications": [serialize_notification(n) for n in items],
            }
        )


class NotificationMarkReadView(APIView):
    """Mark one or all notifications as read."""

    permission_classes = [IsAuthenticatedRole]

    def post(self, request, notification_id: int | None = None):
        now = timezone.now()
        if notification_id is None:
            updated = Notification.objects.filter(
                recipient=request.user, is_read=False
            ).update(is_read=True, read_at=now)
            return Response({"marked_read_count": updated})

        notif = get_object_or_404(Notification, id=notification_id, recipient=request.user)
        notif.is_read = True
        notif.read_at = now
        notif.save(update_fields=["is_read", "read_at"])
        return Response(serialize_notification(notif))


class NotificationRetryView(APIView):
    """Retry failed/pending FCM push delivery for a notification."""

    permission_classes = [IsManagerOrAdmin]

    def post(self, request, notification_id: int):
        notif = get_object_or_404(Notification, id=notification_id, recipient=request.user, is_simulation=False)
        return Response(retry_notification_delivery(notif))


class NotificationInlineDecisionView(APIView):
    """Execute Approve / Reject / Request Modification directly from a Notification card."""

    permission_classes = [IsManagerOrAdmin]

    def post(self, request, notification_id: int):
        notif = get_object_or_404(Notification.objects.select_related("transfer"), id=notification_id, recipient=request.user, is_simulation=False)
        if not notif.transfer_id:
            return Response(
                {"detail": "This notification is informational and has no linked transfer to approve."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        action = str(request.data.get("action") or "APPROVE").strip().upper()
        comments = str(request.data.get("comments") or "").strip()
        mod_count = (
            int(request.data["modified_buses_count"])
            if request.data.get("modified_buses_count") is not None
            else None
        )
        res = execute_transfer_decision(
            notif.transfer_id,
            actor=request.user,
            action=action,
            stage=request.data.get("stage"),
            comments=comments,
            modified_buses_count=mod_count,
            approve_all_stages=bool(request.data.get("approve_all_stages", False)),
        )
        notif.is_read = True
        notif.read_at = timezone.now()
        notif.approval_status = res["transfer"]["lifecycle_status"]
        notif.save(update_fields=["is_read", "read_at", "approval_status"])
        return Response(res)


class AllocationHistoryAndAuditView(APIView):
    """Immutable allocation movement history and security/approval audit trail."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        history = list(
            AllocationHistory.objects.select_related(
                "transfer", "bus", "from_depot", "to_depot", "actor"
            )
            .filter(is_simulation=False)
            .order_by("-recorded_at")[:50]
        )
        audits = list(
            AuditLog.objects.filter(is_simulation=False).order_by("-created_at")[:50]
        )
        return Response(
            {
                "history_count": len(history),
                "history": [
                    {
                        "id": h.id,
                        "transfer_code": h.transfer.transfer_code if h.transfer else None,
                        "bus_number": h.bus.registration_number if h.bus else None,
                        "action_type": h.action_type,
                        "from_depot": h.from_depot.name,
                        "to_depot": h.to_depot.name,
                        "buses_count": h.buses_count,
                        "notes": h.notes,
                        "actor": h.actor.username if h.actor else "system",
                        "recorded_at": h.recorded_at.isoformat(),
                    }
                    for h in history
                ],
                "audit_logs": [
                    {
                        "id": a.id,
                        "actor": a.actor_username,
                        "role": a.actor_role,
                        "action": a.action,
                        "entity_type": a.entity_type,
                        "entity_id": a.entity_id,
                        "description": a.description,
                        "created_at": a.created_at.isoformat(),
                    }
                    for a in audits
                ],
            }
        )


class ParallelEventInput(serializers.Serializer):
    depot_code = serializers.CharField(max_length=30)
    label = serializers.CharField(max_length=100)
    passengers = serializers.IntegerField(min_value=0, max_value=1000000)
    existing_buses = serializers.IntegerField(min_value=0, max_value=10000)


class SimulationDestination(serializers.Serializer):
    label = serializers.CharField(max_length=150)
    share = serializers.FloatField(min_value=0, max_value=1)
    existing_buses = serializers.IntegerField(min_value=0, required=False)
    required_buses = serializers.IntegerField(min_value=0, required=False)


class SimulationSource(serializers.Serializer):
    depot_code = serializers.CharField(max_length=30)
    available_buses = serializers.IntegerField(min_value=0, required=False)
    required_buses = serializers.IntegerField(min_value=0, required=False)


class SimulationInput(serializers.Serializer):
    destinations = serializers.ListField(child=SimulationDestination(), max_length=50, required=False)
    surplus_sources = serializers.ListField(child=SimulationSource(), max_length=50, required=False)

    def validate_destinations(self, values):
        if values and not math.isclose(sum(item["share"] for item in values), 1, abs_tol=1e-6):
            raise serializers.ValidationError("Destination shares must add up to one.")
        return values

    def validate_surplus_sources(self, values):
        if len({item["depot_code"].upper() for item in values}) != len(values):
            raise serializers.ValidationError("Each donor depot can appear only once.")
        return values

    preset = serializers.CharField(required=False)
    event_type = serializers.CharField(required=False)
    event_location = serializers.CharField(required=False)
    event_start_time = serializers.TimeField(required=False, input_formats=["%H:%M"])
    event_end_time = serializers.TimeField(required=False, input_formats=["%H:%M"])
    target_depot_code = serializers.CharField(required=False)
    crowd_size = serializers.IntegerField(min_value=0, max_value=1000000, required=False)
    bus_capacity = serializers.IntegerField(min_value=1, max_value=500, required=False)
    available_buses = serializers.IntegerField(min_value=0, max_value=10000, required=False)
    demand_drop_pct = serializers.FloatField(min_value=0, max_value=100, required=False)
    surplus_buses_override = serializers.IntegerField(min_value=0, max_value=10000, required=False)
    parallel_events = serializers.ListField(child=ParallelEventInput(), max_length=20, required=False)
    destination_weights = serializers.DictField(
        child=serializers.IntegerField(min_value=1, max_value=1000000), required=False
    )


class InteractiveSimulationView(APIView):
    """Interactive Multi-Stage Crowd, Allocation & Reallocation Simulation Engine.

    Strictly isolated from operational database records (writes zero operational mutations;
    runs pure OR-Tools & timeline simulation so administrators can test Mysuru Dasara,
    RCB Match at M. Chinnaswamy Stadium, Unexpected Station Surges, or custom parameters safely).
    """

    permission_classes = [IsAuthenticatedRole]

    PRESETS: dict[str, dict[str, Any]] = {
        "mysuru_dasara": {
            "key": "mysuru_dasara",
            "title": "Scenario 1: Mysuru Dasara Festival Surge",
            "event_location": "Mysuru Central Terminal & Palace Grounds",
            "event_type": EventTypeChoices.FESTIVAL,
            "crowd_size": 2750,
            "bus_capacity": 50,
            "existing_buses": 40,
            "event_end_time": "21:30",
            "post_event_demand_drop_pct": 42.0,
            "target_depot_code": "MYS",
            "destinations": [
                {"label": "Mysuru Dasara Network", "share": 1.0, "existing_buses": 40, "required_buses": 55},
            ],
            "surplus_sources": [
                {"depot_code": "KKP", "available_buses": 30, "required_buses": 20},
                {"depot_code": "HRH", "available_buses": 20, "required_buses": 15},
            ],
        },
        "rcb_match": {
            "key": "rcb_match",
            "title": "Scenario 2: RCB Match at M. Chinnaswamy Stadium",
            "event_location": "M. Chinnaswamy Stadium, Bengaluru",
            "event_type": EventTypeChoices.SPORTS_MATCH,
            "crowd_size": 3000,
            "bus_capacity": 50,
            "existing_buses": 35,
            "event_end_time": "23:00",
            "post_event_demand_drop_pct": 65.0,
            "target_depot_code": "CSH",
            "destinations": [
                {"label": "Stadium to Majestic", "share": 0.50, "existing_buses": 18},
                {"label": "Stadium to Silk Board", "share": 0.3333, "existing_buses": 11},
                {"label": "Stadium to Banashankari", "share": 0.1667, "existing_buses": 6},
            ],
            "surplus_sources": [
                {"depot_code": "KBS", "available_buses": 48, "required_buses": 36},
                {"depot_code": "SLK", "available_buses": 32, "required_buses": 23},
                {"depot_code": "BSK", "available_buses": 30, "required_buses": 22},
            ],
        },
        "unexpected_station_surge": {
            "key": "unexpected_station_surge",
            "title": "Scenario 3: Unexpected Railway & Bus Station Crowd Surge",
            "event_location": "Ramanagara Railway & KSRTC Interchange",
            "event_type": EventTypeChoices.TRANSIT_HUB_SURGE,
            "crowd_size": 2100,
            "bus_capacity": 50,
            "existing_buses": 24,
            "event_end_time": "19:45",
            "post_event_demand_drop_pct": 50.0,
            "target_depot_code": "RMN",
            "destinations": [
                {"label": "Station to Channapatna / Mandya", "share": 0.45, "existing_buses": 11},
                {"label": "Station to Kanakapura / Harohalli", "share": 0.35, "existing_buses": 8},
                {"label": "Station to Magadi Town", "share": 0.20, "existing_buses": 5},
            ],
            "surplus_sources": [
                {"depot_code": "HRH", "available_buses": 28, "required_buses": 19},
                {"depot_code": "CPT", "available_buses": 24, "required_buses": 17},
                {"depot_code": "MGD", "available_buses": 20, "required_buses": 15},
            ],
        },
    }

    def get(self, request):
        depots = list(Depot.objects.select_related("operator").filter(is_active=True))
        return Response(
            {
                "isolated_from_operational_db": True,
                "presets": list(self.PRESETS.values()),
                "available_depots": [
                    {
                        "id": d.id,
                        "code": d.code,
                        "name": d.name,
                        "latitude": d.latitude,
                        "longitude": d.longitude,
                    }
                    for d in depots
                ],
            }
        )

    def post(self, request):
        form = SimulationInput(data=request.data)
        form.is_valid(raise_exception=True)
        data = dict(form.validated_data)
        for key in ("event_start_time", "event_end_time"):
            if key in data:
                data[key] = data[key].strftime("%H:%M")
        preset_key = (data.get("preset") or "").strip().lower()
        base = dict(self.PRESETS.get(preset_key, self.PRESETS["rcb_match"]))

        event_location = str(data.get("event_location") or base["event_location"])
        event_type = str(data.get("event_type") or base["event_type"])
        crowd_size = max(0, int(data.get("crowd_size", base["crowd_size"])))
        bus_capacity = max(1, int(data.get("bus_capacity", base["bus_capacity"])))
        existing_buses_total = max(0, int(data.get("available_buses", base["existing_buses"])))
        event_end_time = str(data.get("event_end_time") or base["event_end_time"])
        if data.get("event_start_time") == event_end_time:
            return Response({"detail": "Select a nonzero service window."}, status=400)
        drop_pct = float(data.get("demand_drop_pct", base["post_event_demand_drop_pct"]))

        depots_by_code = {
            d.code: d for d in Depot.objects.select_related("operator").filter(is_active=True)
        }
        target_code = str(data.get("target_depot_code") or base["target_depot_code"]).upper()
        target_depot = depots_by_code.get(target_code)
        if not target_depot:
            return Response({"detail": "Unknown target depot. Seed the network or select an active depot."}, status=400)

        # Build Destination Demand Nodes
        raw_destinations = data.get("destinations") or base["destinations"]
        weights = data.get("destination_weights")
        if weights:
            if len(weights) > 50 or any(not name.strip() for name in weights):
                return Response({"detail": "Use 1–50 named destinations."}, status=400)
            total = sum(weights.values())
            raw_destinations = [
                {"label": name, "share": weight / total, "existing_buses": weight}
                for name, weight in weights.items()
            ]
        demand_nodes: list[DemandNode] = []
        existing_sum_raw = sum(int(d.get("existing_buses", 1)) for d in raw_destinations)
        if not existing_sum_raw:
            raw_destinations = [dict(d, existing_buses=1) for d in raw_destinations]
            existing_sum_raw = len(raw_destinations)

        cumulative_share = 0
        cumulative_existing = 0
        for idx, dest in enumerate(raw_destinations):
            share = float(dest.get("share", 1.0 / max(1, len(raw_destinations))))
            cumulative_share += share
            cumulative_existing += int(dest.get("existing_buses", 1))
            dest_pax = round(crowd_size * cumulative_share) - sum(d.predicted_passengers for d in demand_nodes)
            scaled_existing = round(existing_buses_total * cumulative_existing / existing_sum_raw) - sum(
                d.existing_buses for d in demand_nodes
            )
            explicit_req = (
                math.ceil(dest_pax / bus_capacity)
                if "crowd_size" in data or "bus_capacity" in data
                else dest.get("required_buses")
            )
            demand_nodes.append(
                DemandNode(
                    key=f"sim-dest-{idx}",
                    depot_id=target_depot.id,
                    depot_name=target_depot.name,
                    operator_code=target_depot.operator.code,
                    allow_inter_operator=True,
                    latitude=target_depot.latitude,
                    longitude=target_depot.longitude,
                    predicted_passengers=dest_pax,
                    bus_capacity=bus_capacity,
                    trips_per_bus=1,
                    existing_buses=scaled_existing,
                    priority=PriorityChoices.CRITICAL,
                    destination_label=str(dest.get("label") or f"{target_depot.name} Corridor {idx + 1}"),
                    explicit_required_buses=explicit_req,
                )
            )

        # Ensure rounding keeps exact total existing buses & exact required buses for clean display
        if demand_nodes:
            diff_ex = existing_buses_total - sum(d.existing_buses for d in demand_nodes)
            demand_nodes[0].existing_buses = max(0, demand_nodes[0].existing_buses + diff_ex)

        for index, event in enumerate(data.get("parallel_events", []), 1):
            depot = depots_by_code.get(event["depot_code"].upper())
            if not depot:
                return Response({"detail": "Unknown simultaneous event depot."}, status=400)
            crowd_size += event["passengers"]
            existing_buses_total += event["existing_buses"]
            demand_nodes.append(DemandNode(
                key=f"parallel-{index}", depot_id=depot.pk, depot_name=depot.name,
                operator_code=depot.operator.code, allow_inter_operator=True,
                latitude=depot.latitude, longitude=depot.longitude,
                predicted_passengers=event["passengers"], bus_capacity=bus_capacity,
                trips_per_bus=1, existing_buses=event["existing_buses"],
                priority=PriorityChoices.CRITICAL,
                destination_label=f"{index}. {depot.name} / {event['label']}",
            ))

        # Build Donor Supply Nodes
        raw_sources = data.get("surplus_sources") or base["surplus_sources"]
        extra_surplus_override = data.get("surplus_buses_override")
        supply_nodes: list[SupplyNode] = []

        receiving = {node.depot_id for node in demand_nodes}
        raw_sources = [src for src in raw_sources
                       if (donor := depots_by_code.get(src["depot_code"].upper())) and donor.pk not in receiving]
        for idx, src in enumerate(raw_sources):
            s_dep = depots_by_code.get(str(src.get("depot_code", "")).upper())
            if not s_dep or s_dep.id == target_depot.id:
                continue
            avail_b = int(src.get("available_buses", 25))
            req_b = int(src.get("required_buses", 18))
            if extra_surplus_override is not None:
                share, remainder = divmod(extra_surplus_override, len(raw_sources))
                per_depot_surplus = share + int(idx < remainder)
                avail_b = req_b + per_depot_surplus

            supply_nodes.append(
                SupplyNode(
                    depot_id=s_dep.id,
                    depot_name=s_dep.name,
                    operator_code=s_dep.operator.code,
                    allow_inter_operator=True,
                    latitude=s_dep.latitude,
                    longitude=s_dep.longitude,
                    total_serviceable_buses=avail_b,
                    required_buses=req_b,
                    min_protected_buses=req_b,
                    available_drivers=avail_b,
                    available_conductors=avail_b,
                )
            )

        benchmark = benchmark_fixed_vs_dynamic_allocation(supply_nodes, demand_nodes)
        plan = benchmark["plan"]

        required_total = sum(d.required_buses for d in demand_nodes)
        shortage_total = plan["total_shortage_buses"]
        surplus_total = plan["total_surplus_buses"]
        allocated_total = plan["total_allocated_buses"]
        remaining_shortage = plan["total_remaining_shortage"]

        # Build Before-and-After Allocation Charts per Destination
        alloc_by_label: dict[str, int] = {}
        for a in plan["allocations"]:
            lbl = a["destination_label"]
            alloc_by_label[lbl] = alloc_by_label.get(lbl, 0) + a["allocated_buses"]

        before_after_chart = []
        for d in demand_nodes:
            lbl = d.destination_label
            added = alloc_by_label.get(lbl, 0)
            before_after_chart.append(
                {
                    "destination": lbl,
                    "predicted_passengers": d.predicted_passengers,
                    "required_buses": d.required_buses,
                    "before_buses": d.existing_buses,
                    "transferred_buses": added,
                    "after_buses": d.existing_buses + added,
                    "remaining_shortage": max(0, d.required_buses - (d.existing_buses + added)),
                }
            )

        # Build 4-Stage Simulation Timeline demonstrating dynamic bus movement & post-event reallocation
        post_crowd = max(0, int(round(crowd_size * (1.0 - min(1, drop_pct / 100.0)))))
        post_required = sum(math.ceil(round(row["predicted_passengers"] * (1 - drop_pct / 100)) / bus_capacity)
                            for row in before_after_chart)
        buses_to_return = min(
            allocated_total,
            max(0, (existing_buses_total + allocated_total) - post_required),
        )
        max_travel = max((a["estimated_travel_mins"] for a in plan["allocations"]), default=0)
        end = datetime.strptime(event_end_time, "%H:%M")
        start = datetime.strptime(data.get("event_start_time", "00:00"), "%H:%M")
        if end <= start:
            end += timedelta(days=1)
        lead_time = max_travel + 15 if allocated_total else 0
        approval_deadline = end - timedelta(minutes=lead_time)
        for allocation in plan["allocations"]:
            departure = end - timedelta(minutes=allocation["estimated_travel_mins"])
            allocation["dispatch_by"] = departure.strftime("%H:%M")
            allocation["previous_day"] = departure.date() < end.date()

        timeline = [
            {
                "stage": 1,
                "time_offset": f"T-{max_travel + 15} min (Pre-End Forecast)",
                "phase": "Crowd Detection & ML/Event Demand Prediction",
                "crowd_passengers": crowd_size,
                "active_buses_at_venue": existing_buses_total,
                "Required_buses": required_total,
                "summary": (
                    f"Predicted {crowd_size:,} passengers at {event_location} (ending {event_end_time}). "
                    f"Detected shortage of {shortage_total} buses against {existing_buses_total} on-site buses."
                ),
            },
            {
                "stage": 2,
                "time_offset": f"T-{max_travel} min (Approval & Dispatch)",
                "phase": "OR-Tools Optimization & Manager-Approved Dispatch",
                "crowd_passengers": crowd_size,
                "active_buses_at_venue": existing_buses_total,
                "Required_buses": required_total,
                "summary": (
                    f"Dispatched {allocated_total} surplus buses from "
                    f"{', '.join(sorted({a['source_depot_name'] for a in plan['allocations']})) or 'nearby depots'} "
                    f"(max ETA {max_travel} min) while protecting minimum service on all donor routes."
                ),
            },
            {
                "stage": 3,
                "time_offset": f"T+0 min ({event_end_time} Peak Dispersal)",
                "phase": "Peak Crowd Boarding & Active Fleet Operation",
                "crowd_passengers": crowd_size,
                "active_buses_at_venue": existing_buses_total + allocated_total,
                "Required_buses": required_total,
                "summary": (
                    f"{existing_buses_total + allocated_total} buses active across {len(demand_nodes)} destination corridors "
                    f"covering {benchmark['dynamic_ortools_allocation']['demand_coverage_pct']}% of passenger demand "
                    f"(vs {benchmark['fixed_allocation']['demand_coverage_pct']}% under fixed allocation)."
                ),
            },
            {
                "stage": 4,
                "time_offset": "T+120 min (Post-Peak Reallocation)",
                "phase": "Demand Drop Detected -> Automatic Return / Reallocation",
                "crowd_passengers": post_crowd,
                "active_buses_at_venue": max(existing_buses_total, (existing_buses_total + allocated_total) - buses_to_return),
                "Required_buses": post_required,
                "summary": (
                    f"Crowd decreased by {drop_pct:.0f}% to {post_crowd:,} pax ({post_required} buses needed). "
                    f"Automatically recommended returning/reallocating {buses_to_return} temporary buses back to donor depots."
                ),
            },
        ]

        return Response(
            {
                "is_simulation": True,
                "operational_records_modified": False,
                "configuration": {
                    "event_location": event_location,
                    "event_type": event_type,
                    "target_depot": target_depot.name,
                    "target_lat": target_depot.latitude,
                    "target_lng": target_depot.longitude,
                    "crowd_size": crowd_size,
                    "bus_capacity": bus_capacity,
                    "event_start_time": data.get("event_start_time"),
                    "approval_by": approval_deadline.strftime("%H:%M") if allocated_total else None,
                    "preposition_required": approval_deadline < start,
                    "event_end_time": event_end_time,
                    "demand_drop_pct": drop_pct,
                },
                "kpis": {
                    "required_buses": required_total,
                    "remaining_passengers": sum(max(0, row["predicted_passengers"] - row["after_buses"] * bus_capacity) for row in before_after_chart),
                    "available_buses_on_site": existing_buses_total,
                    "bus_shortage": shortage_total,
                    "surplus_buses_in_network": surplus_total,
                    "recommended_transfers_count": allocated_total,
                    "remaining_shortage": remaining_shortage,
                    "demand_coverage_pct": benchmark["dynamic_ortools_allocation"]["demand_coverage_pct"],
                    "fixed_coverage_pct": benchmark["fixed_allocation"]["demand_coverage_pct"],
                    "estimated_transfer_cost_inr": plan["total_estimated_cost_inr"],
                },
                "recommended_transfers": plan["allocations"],
                "unmet_demands": plan["unmet_demands"],
                "before_after_chart": before_after_chart,
                "fixed_vs_dynamic_benchmark": {k: v for k, v in benchmark.items() if k != "plan"},
                "timeline": timeline,
            }
        )


class SystemSettingsView(APIView):
    """Read runtime AI/optimization configuration; Super Admin can update parameters."""

    permission_classes = [IsSuperAdminOrReadOnlyForAuthenticated]

    def get(self, request):
        cfg = SystemOptimizationSetting.get_active()
        return Response(
            {
                "bus_default_capacity": cfg.bus_default_capacity,
                "min_route_service_buses": cfg.min_route_service_buses,
                "fuel_cost_per_km_inr": cfg.fuel_cost_per_km_inr,
                "driver_cost_per_hour_inr": cfg.driver_cost_per_hour_inr,
                "monitoring_interval_mins": cfg.monitoring_interval_mins,
                "demand_drop_threshold_pct": cfg.demand_drop_threshold_pct,
                "min_assignment_duration_mins": cfg.min_assignment_duration_mins,
                "transfer_cooldown_mins": cfg.transfer_cooldown_mins,
                "regional_approval_bus_threshold": cfg.regional_approval_bus_threshold,
                "auto_notify_managers": cfg.auto_notify_managers,
                "enable_fcm_push": cfg.enable_fcm_push,
                "database_backend": getattr(settings, "ACTIVE_DATABASE_BACKEND", "default"),
                "celery_eager_mode": getattr(settings, "CELERY_TASK_ALWAYS_EAGER", True),
                "fcm_project_configured": bool(getattr(settings, "FCM_PROJECT_ID", "")),
                "updated_at": cfg.updated_at.isoformat(),
            }
        )

    def patch(self, request):
        cfg = SystemOptimizationSetting.get_active()
        int_fields = (
            "bus_default_capacity",
            "min_route_service_buses",
            "monitoring_interval_mins",
            "min_assignment_duration_mins",
            "transfer_cooldown_mins",
            "regional_approval_bus_threshold",
        )
        float_fields = (
            "fuel_cost_per_km_inr",
            "driver_cost_per_hour_inr",
            "demand_drop_threshold_pct",
        )
        bool_fields = ("auto_notify_managers", "enable_fcm_push")

        for f in int_fields:
            if f in request.data:
                setattr(cfg, f, max(1, int(request.data[f])))
        for f in float_fields:
            if f in request.data:
                setattr(cfg, f, max(0.0, float(request.data[f])))
        for f in bool_fields:
            if f in request.data:
                setattr(cfg, f, bool(request.data[f]))
        cfg.updated_by = request.user
        cfg.save()

        AuditLog.objects.create(
            actor=request.user,
            actor_username=request.user.username,
            actor_role=get_user_role(request.user) or "SUPER_ADMIN",
            action="SETTINGS_UPDATED",
            entity_type="SystemOptimizationSetting",
            entity_id="ACTIVE",
            description="Updated AI & dynamic fleet optimization settings.",
        )
        return self.get(request)
