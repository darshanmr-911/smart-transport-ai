"""Google OR-Tools Dynamic Bus Allocation, Reallocation, and Simulation Optimization Engine.

Implements:
- Generic Mixed-Integer Linear Programming (Google OR-Tools SCIP) fleet optimizer.
- Zero hardcoded event scenarios: Mysuru Dasara, RCB Chinnaswamy Stadium match, and
  unexpected station/festival crowd surges are evaluated generically from input demand & supply.
- Hard safety constraints: minimum route service protection, passenger capacity, driver/conductor
  availability, maintenance/breakdown exclusion, operator sharing rules, and cooldown guards.
- Duplicate bus assignment & conflicting transfer prevention via atomic row locking.
- Automatic post-peak bus reallocation & return-to-origin decision engine.
- Fixed vs Dynamic bus allocation quantitative comparison benchmark.
"""

from __future__ import annotations

import math
import uuid
from dataclasses import dataclass, field
from datetime import timedelta
from typing import Any

from django.contrib.auth.models import User
from django.db import transaction
from django.utils import timezone
from ortools.linear_solver import pywraplp

from transport.models import (
    AllocationHistory,
    AllocationRecommendation,
    AuditLog,
    Bus,
    BusStatusChoices,
    BusTransfer,
    Depot,
    DepotDistance,
    Driver,
    DriverStatusChoices,
    Event,
    PriorityChoices,
    Route,
    SystemOptimizationSetting,
    TransferLifecycleChoices,
)

ACTIVE_TRANSFER_STATES = (
    TransferLifecycleChoices.PROPOSED,
    TransferLifecycleChoices.PENDING_APPROVAL,
    TransferLifecycleChoices.APPROVED,
    TransferLifecycleChoices.DISPATCHED,
    TransferLifecycleChoices.IN_TRANSIT,
    TransferLifecycleChoices.ARRIVED,
    TransferLifecycleChoices.ACTIVE,
    TransferLifecycleChoices.REALLOCATION_REQUESTED,
)

PRIORITY_WEIGHTS: dict[str, float] = {
    PriorityChoices.LOW: 1.0,
    PriorityChoices.MEDIUM: 1.6,
    PriorityChoices.HIGH: 2.6,
    PriorityChoices.CRITICAL: 4.2,
}


@dataclass
class SupplyNode:
    depot_id: int
    depot_name: str
    operator_code: str
    allow_inter_operator: bool
    latitude: float
    longitude: float
    total_serviceable_buses: int
    required_buses: int
    min_protected_buses: int
    available_drivers: int
    available_conductors: int
    source_route_id: int | None = None
    source_route_name: str = ""

    @property
    def raw_surplus(self) -> int:
        floor = max(self.required_buses, self.min_protected_buses)
        return max(0, self.total_serviceable_buses - floor)

    @property
    def releasable_buses(self) -> int:
        return max(
            0,
            min(self.raw_surplus, self.available_drivers, self.available_conductors),
        )


@dataclass
class DemandNode:
    key: str
    depot_id: int
    depot_name: str
    operator_code: str
    allow_inter_operator: bool
    latitude: float
    longitude: float
    predicted_passengers: int
    bus_capacity: int
    trips_per_bus: int
    existing_buses: int
    priority: str = PriorityChoices.HIGH
    destination_route_id: int | None = None
    destination_label: str = ""
    explicit_required_buses: int | None = None

    @property
    def required_buses(self) -> int:
        if self.explicit_required_buses is not None:
            return max(0, self.explicit_required_buses)
        denom = max(1, self.bus_capacity * max(1, self.trips_per_bus))
        return math.ceil(self.predicted_passengers / denom) if self.predicted_passengers > 0 else 0

    @property
    def shortage_buses(self) -> int:
        return max(0, self.required_buses - self.existing_buses)


@dataclass
class ArcMetrics:
    distance_km: float
    travel_mins: int
    cost_per_bus_inr: float
    corridor_name: str


def _haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6371.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = math.radians(lat2 - lat1), math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def compute_arc_metrics(
    s: SupplyNode,
    d: DemandNode,
    distance_lookup: dict[tuple[int, int], DepotDistance],
    fuel_cost_per_km: float = 42.0,
    driver_cost_per_hour: float = 260.0,
) -> ArcMetrics:
    if s.depot_id == d.depot_id:
        dist_km = 2.5
        travel_mins = 10
        corridor = f"{s.depot_name} Intra-Depot Route Reassignment"
    elif (s.depot_id, d.depot_id) in distance_lookup:
        dd = distance_lookup[(s.depot_id, d.depot_id)]
        dist_km = float(dd.distance_km)
        travel_mins = int(dd.estimated_travel_mins)
        corridor = dd.corridor_name or f"{s.depot_name} -> {d.depot_name}"
    else:
        raw = _haversine_km(s.latitude, s.longitude, d.latitude, d.longitude)
        dist_km = round(max(3.0, raw * 1.24), 1)
        travel_mins = max(12, int(round((dist_km / 40.0) * 60)))
        corridor = f"{s.depot_name} -> {d.depot_name}"

    cost = round(
        dist_km * fuel_cost_per_km + (travel_mins / 60.0) * driver_cost_per_hour,
        2,
    )
    return ArcMetrics(
        distance_km=dist_km,
        travel_mins=travel_mins,
        cost_per_bus_inr=cost,
        corridor_name=corridor,
    )


def build_alternative_shortage_actions(remaining_shortage: int, destination_label: str) -> str:
    if remaining_shortage <= 0:
        return ""
    return (
        f"Remaining deficit of {remaining_shortage} buses at {destination_label}: "
        "(1) Short-turn high-frequency express shuttles to double effective trips/bus; "
        "(2) Authorize temporary release of statutory depot reserve buses with Regional Manager sign-off; "
        "(3) Activate staggered crowd boarding / feeder metro-rail transfer advisories."
    )


def solve_fleet_allocation_ortools(
    supply_nodes: list[SupplyNode],
    demand_nodes: list[DemandNode],
    *,
    excluded_source_depot_ids: set[int] | None = None,
    max_transfer_time_mins: int | None = None,
    fuel_cost_per_km: float = 42.0,
    driver_cost_per_hour: float = 260.0,
) -> dict[str, Any]:
    """Solve constrained min-cost, max-priority-coverage bus allocation via Google OR-Tools SCIP."""
    excluded = excluded_source_depot_ids or set()
    eligible_supplies = [
        s for s in supply_nodes if s.releasable_buses > 0 and s.depot_id not in excluded
    ]
    active_demands = [d for d in demand_nodes if d.shortage_buses > 0]

    total_surplus = sum(s.releasable_buses for s in eligible_supplies)
    total_shortage = sum(d.shortage_buses for d in active_demands)

    if not active_demands:
        return {
            "solver": "Google OR-Tools SCIP",
            "status": "OPTIMAL_NO_SHORTAGE",
            "total_surplus_buses": total_surplus,
            "total_shortage_buses": 0,
            "total_allocated_buses": 0,
            "total_remaining_shortage": 0,
            "total_estimated_cost_inr": 0.0,
            "allocations": [],
            "unmet_demands": [],
            "supply_summary": [
                {
                    "depot_id": s.depot_id,
                    "depot_name": s.depot_name,
                    "serviceable_buses": s.total_serviceable_buses,
                    "required_buses": s.required_buses,
                    "min_protected_buses": s.min_protected_buses,
                    "releasable_surplus_buses": s.releasable_buses,
                }
                for s in supply_nodes
            ],
        }

    distance_lookup = {
        (dd.source_depot_id, dd.destination_depot_id): dd
        for dd in DepotDistance.objects.filter(is_authorized_corridor=True)
    }

    solver = pywraplp.Solver.CreateSolver("SCIP")
    if solver is None:
        solver = pywraplp.Solver.CreateSolver("CBC")

    x_vars: dict[tuple[int, int], Any] = {}
    arc_info: dict[tuple[int, int], ArcMetrics] = {}

    for s_idx, s in enumerate(eligible_supplies):
        for d_idx, d in enumerate(active_demands):
            # Prevent donor donating to itself unless distinct route reassignment
            if s.depot_id == d.depot_id and s.source_route_id == d.destination_route_id:
                continue
            # Operator authorization check
            if s.operator_code != d.operator_code and not (
                s.allow_inter_operator and d.allow_inter_operator
            ):
                continue

            metrics = compute_arc_metrics(
                s,
                d,
                distance_lookup,
                fuel_cost_per_km=fuel_cost_per_km,
                driver_cost_per_hour=driver_cost_per_hour,
            )
            if max_transfer_time_mins is not None and metrics.travel_mins > max_transfer_time_mins:
                continue

            upper_bound = min(s.releasable_buses, d.shortage_buses)
            x_vars[(s_idx, d_idx)] = solver.IntVar(0, upper_bound, f"x_{s_idx}_{d_idx}")
            arc_info[(s_idx, d_idx)] = metrics

    u_vars: dict[int, Any] = {}
    for d_idx, d in enumerate(active_demands):
        u_vars[d_idx] = solver.IntVar(0, d.shortage_buses, f"unmet_{d_idx}")

    # Constraint 1: Never exceed source depot's releasable surplus (protects min service & crew limits)
    for s_idx, s in enumerate(eligible_supplies):
        out_vars = [
            x_vars[(s_idx, d_idx)]
            for d_idx in range(len(active_demands))
            if (s_idx, d_idx) in x_vars
        ]
        if out_vars:
            solver.Add(sum(out_vars) <= s.releasable_buses)

    # Constraint 2: Demand satisfaction + unmet shortage slack
    for d_idx, d in enumerate(active_demands):
        in_vars = [
            x_vars[(s_idx, d_idx)]
            for s_idx in range(len(eligible_supplies))
            if (s_idx, d_idx) in x_vars
        ]
        solver.Add(sum(in_vars) + u_vars[d_idx] == d.shortage_buses)

    # Objective: Lexicographically minimize priority-weighted unmet shortage, then operational cost + travel time
    BIG_M = 1_000_000.0
    objective_terms = []
    for d_idx, d in enumerate(active_demands):
        p_weight = PRIORITY_WEIGHTS.get(d.priority, 2.6)
        objective_terms.append(BIG_M * p_weight * u_vars[d_idx])

    for (s_idx, d_idx), var in x_vars.items():
        m = arc_info[(s_idx, d_idx)]
        arc_penalty = m.cost_per_bus_inr + 2.5 * m.travel_mins + 0.5 * m.distance_km
        objective_terms.append(arc_penalty * var)

    solver.Minimize(sum(objective_terms))
    result_status = solver.Solve()

    allocations: list[dict[str, Any]] = []
    unmet_demands: list[dict[str, Any]] = []
    total_allocated = 0
    total_cost = 0.0

    if result_status in (pywraplp.Solver.OPTIMAL, pywraplp.Solver.FEASIBLE):
        # Compute per-demand unmet count first so each allocation knows remaining shortage
        unmet_by_d: dict[int, int] = {
            d_idx: int(round(u_vars[d_idx].solution_value())) for d_idx in range(len(active_demands))
        }

        for (s_idx, d_idx), var in x_vars.items():
            qty = int(round(var.solution_value()))
            if qty <= 0:
                continue
            s = eligible_supplies[s_idx]
            d = active_demands[d_idx]
            m = arc_info[(s_idx, d_idx)]
            line_cost = round(qty * m.cost_per_bus_inr, 2)
            total_allocated += qty
            total_cost += line_cost
            dest_label = d.destination_label or d.depot_name
            rem_shortage = unmet_by_d[d_idx]

            allocations.append(
                {
                    "source_depot_id": s.depot_id,
                    "source_depot_name": s.depot_name,
                    "source_route_id": s.source_route_id,
                    "source_route_name": s.source_route_name,
                    "source_lat": s.latitude,
                    "source_lng": s.longitude,
                    "destination_depot_id": d.depot_id,
                    "destination_depot_name": d.depot_name,
                    "destination_route_id": d.destination_route_id,
                    "destination_label": dest_label,
                    "destination_lat": d.latitude,
                    "destination_lng": d.longitude,
                    "predicted_demand": d.predicted_passengers,
                    "existing_buses": d.existing_buses,
                    "required_buses": d.required_buses,
                    "shortage_buses": d.shortage_buses,
                    "allocated_buses": qty,
                    "remaining_shortage": rem_shortage,
                    "distance_km": m.distance_km,
                    "estimated_travel_mins": m.travel_mins,
                    "cost_per_bus_inr": m.cost_per_bus_inr,
                    "total_cost_inr": line_cost,
                    "corridor_name": m.corridor_name,
                    "priority": d.priority,
                    "reason": (
                        f"{dest_label} predicts {d.predicted_passengers:,} passengers requiring "
                        f"{d.required_buses} buses ({d.existing_buses} existing, shortage {d.shortage_buses}); "
                        f"{s.depot_name} has {s.releasable_buses} releasable surplus buses after protecting "
                        f"minimum route service ({max(s.required_buses, s.min_protected_buses)} buses)."
                    ),
                    "alternative_actions": build_alternative_shortage_actions(rem_shortage, dest_label),
                }
            )

        for d_idx, d in enumerate(active_demands):
            rem = unmet_by_d[d_idx]
            if rem > 0:
                dest_label = d.destination_label or d.depot_name
                unmet_demands.append(
                    {
                        "depot_id": d.depot_id,
                        "depot_name": d.depot_name,
                        "destination_route_id": d.destination_route_id,
                        "destination_label": dest_label,
                        "predicted_passengers": d.predicted_passengers,
                        "required_buses": d.required_buses,
                        "existing_buses": d.existing_buses,
                        "shortage_buses": d.shortage_buses,
                        "unmet_shortage_buses": rem,
                        "priority": d.priority,
                        "recommended_alternative_actions": build_alternative_shortage_actions(
                            rem, dest_label
                        ),
                    }
                )

    allocations.sort(key=lambda a: (-a["allocated_buses"], a["estimated_travel_mins"]))
    total_remaining = sum(u["unmet_shortage_buses"] for u in unmet_demands)

    return {
        "solver": "Google OR-Tools SCIP",
        "status": "OPTIMAL" if total_remaining == 0 else "PARTIAL_COVERAGE_SHORTAGE_REMAINING",
        "objective_value": round(solver.Objective().Value(), 2) if active_demands else 0.0,
        "total_surplus_buses": total_surplus,
        "total_shortage_buses": total_shortage,
        "total_allocated_buses": total_allocated,
        "total_remaining_shortage": total_remaining,
        "total_estimated_cost_inr": round(total_cost, 2),
        "allocations": allocations,
        "unmet_demands": unmet_demands,
        "supply_summary": [
            {
                "depot_id": s.depot_id,
                "depot_name": s.depot_name,
                "serviceable_buses": s.total_serviceable_buses,
                "required_buses": s.required_buses,
                "min_protected_buses": s.min_protected_buses,
                "available_drivers": s.available_drivers,
                "releasable_surplus_buses": (
                    0 if s.depot_id in excluded else s.releasable_buses
                ),
            }
            for s in supply_nodes
        ],
        "demand_summary": [
            {
                "key": d.key,
                "depot_id": d.depot_id,
                "depot_name": d.depot_name,
                "destination_label": d.destination_label or d.depot_name,
                "predicted_passengers": d.predicted_passengers,
                "existing_buses": d.existing_buses,
                "required_buses": d.required_buses,
                "shortage_buses": d.shortage_buses,
                "priority": d.priority,
            }
            for d in demand_nodes
        ],
    }


def build_live_depot_supply_node(
    depot: Depot,
    *,
    required_buses_override: int | None = None,
    total_serviceable_override: int | None = None,
    is_simulation: bool = False,
) -> SupplyNode:
    """Inspect real serviceable buses (excluding maintenance, breakdown, reserved, in-transit, cooldown, and already locked buses)."""
    now = timezone.now()
    locked_bus_ids = set(
        BusTransfer.objects.filter(
            is_simulation=is_simulation,
            lifecycle_status__in=ACTIVE_TRANSFER_STATES,
        ).values_list("assigned_buses__id", flat=True)
    )
    locked_bus_ids.discard(None)

    serviceable_qs = Bus.objects.filter(
        current_depot=depot,
        is_simulation=is_simulation,
        status__in=[BusStatusChoices.OPERATING, BusStatusChoices.AVAILABLE],
    ).exclude(id__in=locked_bus_ids)

    # Exclude buses currently inside transfer cooldown window
    ready_buses = [b for b in serviceable_qs if not (b.cooldown_until and b.cooldown_until > now)]
    total_serviceable = (
        total_serviceable_override if total_serviceable_override is not None else len(ready_buses)
    )

    route_min_sum = sum(
        r.min_buses_required for r in Route.objects.filter(depot=depot, is_active=True)
    )
    operating_count = Bus.objects.filter(
        current_depot=depot,
        is_simulation=is_simulation,
        status=BusStatusChoices.OPERATING,
    ).count()

    if required_buses_override is not None:
        required_buses = required_buses_override
        min_protected = min(required_buses_override, max(1, depot.min_reserve_buses))
    else:
        required_buses = max(depot.min_reserve_buses, min(operating_count, max(1, route_min_sum)))
        min_protected = max(
            depot.min_reserve_buses,
            int(math.ceil(operating_count * depot.operator.min_route_service_ratio)),
        )

    avail_drivers = Driver.objects.filter(
        current_depot=depot,
        status=DriverStatusChoices.AVAILABLE,
    ).count()
    if not is_simulation:
        # An override must never release a bus already serving a route.
        min_protected = max(min_protected, operating_count)
    if is_simulation and total_serviceable_override is not None:
        avail_drivers = max(avail_drivers, total_serviceable_override)

    return SupplyNode(
        depot_id=depot.id,
        depot_name=depot.name,
        operator_code=depot.operator.code,
        allow_inter_operator=depot.operator.allow_inter_operator_sharing,
        latitude=depot.latitude,
        longitude=depot.longitude,
        total_serviceable_buses=total_serviceable,
        required_buses=required_buses,
        min_protected_buses=min_protected,
        available_drivers=avail_drivers,
        available_conductors=avail_drivers,
    )


def materialize_allocation_plan(
    plan: dict[str, Any],
    *,
    event: Event | None = None,
    requested_by: User | None = None,
    recommendation_type: str = "INITIAL_ALLOCATION",
    is_simulation: bool = False,
    notify_callback=None,
) -> list[BusTransfer]:
    """Persist recommendations & pending-approval BusTransfers atomically, locking unique buses to prevent conflicts."""
    cfg = SystemOptimizationSetting.get_active()
    now = timezone.now()
    created_transfers: list[BusTransfer] = []

    with transaction.atomic():
        # Serialize overlapping source plans before reading the reservations.
        source_ids = {item["source_depot_id"] for item in plan.get("allocations", [])}
        list(Depot.objects.select_for_update().filter(pk__in=source_ids).order_by("pk"))
        already_locked_ids = set(
            BusTransfer.objects
            .filter(
                is_simulation=is_simulation,
                lifecycle_status__in=ACTIVE_TRANSFER_STATES,
            )
            .values_list("assigned_buses__id", flat=True)
        )
        already_locked_ids.discard(None)

        for item in plan.get("allocations", []):
            src_depot = Depot.objects.get(id=item["source_depot_id"])
            dst_depot = Depot.objects.get(id=item["destination_depot_id"])
            dst_route = (
                Route.objects.filter(id=item["destination_route_id"]).first()
                if item.get("destination_route_id")
                else None
            )
            src_route = (
                Route.objects.filter(id=item["source_route_id"]).first()
                if item.get("source_route_id")
                else None
            )

            # Lock eligible specific physical buses from source depot (prefer AVAILABLE surplus first, then OPERATING above min floor)
            candidate_buses = list(
                Bus.objects.select_for_update()
                .filter(
                    current_depot=src_depot,
                    is_simulation=is_simulation,
                    status__in=[BusStatusChoices.AVAILABLE, BusStatusChoices.OPERATING],
                )
                .exclude(id__in=already_locked_ids)
                .order_by("status", "id")
            )
            # Prioritize AVAILABLE over OPERATING and skip cooldown buses
            candidate_buses.sort(
                key=lambda b: (0 if b.status == BusStatusChoices.AVAILABLE else 1, b.id)
            )
            ready_candidates = [
                b for b in candidate_buses if not (b.cooldown_until and b.cooldown_until > now)
            ]

            requested_qty = max(0, int(item["allocated_buses"]))
            if not is_simulation:
                ready_candidates = [b for b in ready_candidates if b.status == BusStatusChoices.AVAILABLE]
                supply = build_live_depot_supply_node(src_depot)
                requested_qty = min(requested_qty, supply.releasable_buses)
            selected_buses = ready_candidates[:requested_qty]
            actual_qty = len(selected_buses) if not is_simulation else requested_qty
            if actual_qty <= 0:
                continue

            for b in selected_buses:
                already_locked_ids.add(b.id)

            uid = uuid.uuid4().hex[:6].upper()
            rec_code = f"REC-{now:%Y%m%d}-{uid}"
            trf_code = f"TRF-{now:%Y%m%d}-{uid}"

            rec = AllocationRecommendation.objects.create(
                recommendation_code=rec_code,
                recommendation_type=recommendation_type,
                event=event,
                source_depot=src_depot,
                destination_depot=dst_depot,
                source_route=src_route,
                destination_route=dst_route,
                destination_label=item.get("destination_label") or dst_depot.name,
                predicted_demand=item["predicted_demand"],
                existing_buses=item["existing_buses"],
                required_buses=item["required_buses"],
                recommended_buses_count=actual_qty,
                remaining_shortage=item["remaining_shortage"],
                distance_km=item["distance_km"],
                estimated_travel_mins=item["estimated_travel_mins"],
                estimated_cost_inr=round(actual_qty * item["cost_per_bus_inr"], 2),
                priority=item["priority"],
                status="PENDING_APPROVAL",
                solver_name=plan.get("solver", "Google OR-Tools SCIP"),
                reason=item["reason"],
                alternative_actions=item.get("alternative_actions", ""),
                is_simulation=is_simulation,
            )

            driver = (
                Driver.objects.filter(
                    current_depot=src_depot,
                    status=DriverStatusChoices.AVAILABLE,
                ).exclude(assigned_transfers__balance__isnull=False,
                          assigned_transfers__lifecycle_status__in=ACTIVE_TRANSFER_STATES).first()
                if not is_simulation
                else None
            )

            needs_regional = (
                actual_qty >= cfg.regional_approval_bus_threshold
                or src_depot.region != dst_depot.region
                or src_depot.operator_id != dst_depot.operator_id
            )

            transfer = BusTransfer.objects.create(
                transfer_code=trf_code,
                recommendation=rec,
                event=event,
                source_depot=src_depot,
                destination_depot=dst_depot,
                source_route=src_route,
                destination_route=dst_route,
                destination_label=item.get("destination_label") or dst_depot.name,
                predicted_demand=item["predicted_demand"],
                existing_buses_snapshot=item["existing_buses"],
                required_buses_snapshot=item["required_buses"],
                buses_count=actual_qty,
                assigned_driver=driver,
                lifecycle_status=TransferLifecycleChoices.PENDING_APPROVAL,
                requires_regional_approval=needs_regional,
                distance_km=item["distance_km"],
                estimated_travel_mins=item["estimated_travel_mins"],
                estimated_cost_inr=round(actual_qty * item["cost_per_bus_inr"], 2),
                priority=item["priority"],
                reason=item["reason"],
                requested_by=requested_by,
                is_simulation=is_simulation,
            )
            if selected_buses:
                transfer.assigned_buses.set(selected_buses)

            AllocationHistory.objects.create(
                transfer=transfer,
                bus=selected_buses[0] if selected_buses else None,
                action_type="PROPOSED",
                from_depot=src_depot,
                to_depot=dst_depot,
                from_route=src_route,
                to_route=dst_route,
                buses_count=actual_qty,
                notes=item["reason"],
                actor=requested_by,
                is_simulation=is_simulation,
            )

            AuditLog.objects.create(
                actor=requested_by,
                actor_username=requested_by.username if requested_by else "optimizer",
                actor_role="OPTIMIZATION_ENGINE",
                action="TRANSFER_RECOMMENDED",
                entity_type="BusTransfer",
                entity_id=transfer.transfer_code,
                after_state_json={
                    "source": src_depot.name,
                    "destination": transfer.destination_label,
                    "buses_count": actual_qty,
                    "lifecycle_status": transfer.lifecycle_status,
                },
                description=f"Recommended transferring {actual_qty} buses from {src_depot.name} to {transfer.destination_label}.",
                is_simulation=is_simulation,
            )

            created_transfers.append(transfer)

            if notify_callback is not None:
                notify_callback(transfer, rec)

    return created_transfers


def evaluate_post_peak_reallocation(
    *,
    current_demand_by_depot: dict[int, int] | None = None,
    secondary_shortages: list[DemandNode] | None = None,
    force_event_completed: bool = False,
    is_simulation: bool = False,
    requested_by: User | None = None,
    materialize: bool = False,
    notify_callback=None,
) -> dict[str, Any]:
    """Monitor active temporary bus deployments and recommend Return-to-Origin or Reallocation when demand drops."""
    cfg = SystemOptimizationSetting.get_active()
    now = timezone.now()
    demand_map = current_demand_by_depot or {}
    other_shortages = [d for d in (secondary_shortages or []) if d.shortage_buses > 0]
    distance_lookup = {
        (dd.source_depot_id, dd.destination_depot_id): dd
        for dd in DepotDistance.objects.filter(is_authorized_corridor=True)
    }

    active_transfers = list(
        BusTransfer.objects.select_related(
            "source_depot",
            "destination_depot",
            "source_depot__operator",
            "destination_depot__operator",
            "event",
        ).filter(
            is_simulation=is_simulation,
            balance__isnull=True,
            lifecycle_status=TransferLifecycleChoices.ACTIVE,
        )
    )

    decisions: list[dict[str, Any]] = []
    skipped_guards: list[dict[str, Any]] = []
    created_followup_transfers: list[BusTransfer] = []

    for trf in active_transfers:
        # Guard 1: Transfer cooldown check
        if not force_event_completed and trf.cooldown_until and trf.cooldown_until > now:
            skipped_guards.append(
                {
                    "transfer_code": trf.transfer_code,
                    "guard": "COOLDOWN_ACTIVE",
                    "detail": f"Cooldown active until {trf.cooldown_until.isoformat()}.",
                }
            )
            continue

        # Guard 2: Minimum assignment duration check
        active_start = trf.activated_at or trf.arrived_at or trf.created_at
        elapsed_mins = (now - active_start).total_seconds() / 60.0
        if not force_event_completed and elapsed_mins < cfg.min_assignment_duration_mins:
            skipped_guards.append(
                {
                    "transfer_code": trf.transfer_code,
                    "guard": "MIN_ASSIGNMENT_DURATION",
                    "detail": (
                        f"Assigned for {elapsed_mins:.0f}m (< {cfg.min_assignment_duration_mins}m minimum)."
                    ),
                }
            )
            continue

        # Guard 3: Demand drop threshold check
        peak_demand = max(1, trf.predicted_demand or (trf.required_buses_snapshot * cfg.bus_default_capacity))
        current_demand = demand_map.get(
            trf.destination_depot_id,
            int(peak_demand * 0.55) if force_event_completed else peak_demand,
        )
        drop_pct = round(((peak_demand - current_demand) / peak_demand) * 100.0, 1)

        if not force_event_completed and drop_pct < cfg.demand_drop_threshold_pct:
            skipped_guards.append(
                {
                    "transfer_code": trf.transfer_code,
                    "guard": "DEMAND_STILL_ELEVATED",
                    "detail": f"Demand drop is {drop_pct}% (< {cfg.demand_drop_threshold_pct}% threshold).",
                }
            )
            continue

        new_required = math.ceil(current_demand / max(1, cfg.bus_default_capacity))
        base_own_buses = max(1, trf.existing_buses_snapshot)
        still_needed_extra = max(0, new_required - base_own_buses)
        releasable_now = max(0, trf.buses_count - still_needed_extra)
        if releasable_now <= 0:
            continue

        # Compare Option A: Return to original source_depot vs Option B: Reallocate to another high-demand shortage
        curr_supply = SupplyNode(
            depot_id=trf.destination_depot_id,
            depot_name=trf.destination_depot.name,
            operator_code=trf.destination_depot.operator.code,
            allow_inter_operator=trf.destination_depot.operator.allow_inter_operator_sharing,
            latitude=trf.destination_depot.latitude,
            longitude=trf.destination_depot.longitude,
            total_serviceable_buses=releasable_now,
            required_buses=0,
            min_protected_buses=0,
            available_drivers=releasable_now,
            available_conductors=releasable_now,
        )

        best_secondary: tuple[DemandNode, ArcMetrics] | None = None
        for cand in other_shortages:
            if cand.depot_id == trf.destination_depot_id or cand.shortage_buses <= 0:
                continue
            m = compute_arc_metrics(
                curr_supply,
                cand,
                distance_lookup,
                fuel_cost_per_km=cfg.fuel_cost_per_km_inr,
                driver_cost_per_hour=cfg.driver_cost_per_hour_inr,
            )
            if best_secondary is None or m.travel_mins < best_secondary[1].travel_mins:
                best_secondary = (cand, m)

        origin_demand_dummy = DemandNode(
            key=f"origin-{trf.source_depot_id}",
            depot_id=trf.source_depot_id,
            depot_name=trf.source_depot.name,
            operator_code=trf.source_depot.operator.code,
            allow_inter_operator=True,
            latitude=trf.source_depot.latitude,
            longitude=trf.source_depot.longitude,
            predicted_passengers=0,
            bus_capacity=cfg.bus_default_capacity,
            trips_per_bus=1,
            existing_buses=0,
        )
        return_metrics = compute_arc_metrics(
            curr_supply,
            origin_demand_dummy,
            distance_lookup,
            fuel_cost_per_km=cfg.fuel_cost_per_km_inr,
            driver_cost_per_hour=cfg.driver_cost_per_hour_inr,
        )

        if best_secondary is not None:
            sec_node, sec_metrics = best_secondary
            move_qty = min(releasable_now, sec_node.shortage_buses)
            sec_node.existing_buses += move_qty
            action_mode = "REALLOCATE_TO_HIGH_DEMAND"
            target_depot = Depot.objects.get(id=sec_node.depot_id)
            target_label = sec_node.destination_label or target_depot.name
            chosen_metrics = sec_metrics
            reason = (
                f"Post-peak demand at {trf.destination_depot.name} dropped by {drop_pct}% "
                f"({peak_demand:,} -> {current_demand:,} pax), freeing {releasable_now} temporary buses. "
                f"Reallocating {move_qty} buses directly to active high-demand shortage at {target_label} "
                f"({sec_metrics.distance_km} km, {sec_metrics.travel_mins} min)."
            )
        else:
            move_qty = releasable_now
            action_mode = "RETURN_TO_ORIGINAL_DEPOT"
            target_depot = trf.source_depot
            target_label = trf.source_depot.name
            chosen_metrics = return_metrics
            reason = (
                f"Post-peak demand at {trf.destination_depot.name} dropped by {drop_pct}% "
                f"({peak_demand:,} -> {current_demand:,} pax). Returning {move_qty} buses to original home depot "
                f"{trf.source_depot.name} ({return_metrics.distance_km} km, {return_metrics.travel_mins} min)."
            )

        decision_entry = {
            "parent_transfer_id": trf.id,
            "parent_transfer_code": trf.transfer_code,
            "action_mode": action_mode,
            "from_depot_id": trf.destination_depot_id,
            "from_depot_name": trf.destination_depot.name,
            "original_home_depot_name": trf.source_depot.name,
            "to_depot_id": target_depot.id,
            "to_depot_name": target_depot.name,
            "destination_label": target_label,
            "buses_to_move": move_qty,
            "demand_drop_pct": drop_pct,
            "previous_demand": peak_demand,
            "current_demand": current_demand,
            "distance_km": chosen_metrics.distance_km,
            "estimated_travel_mins": chosen_metrics.travel_mins,
            "estimated_cost_inr": round(move_qty * chosen_metrics.cost_per_bus_inr, 2),
            "reason": reason,
        }
        decisions.append(decision_entry)

        if materialize:
            with transaction.atomic():
                trf.lifecycle_status = TransferLifecycleChoices.REALLOCATION_REQUESTED
                trf.save(update_fields=["lifecycle_status", "updated_at"])

                uid = uuid.uuid4().hex[:6].upper()
                rec = AllocationRecommendation.objects.create(
                    recommendation_code=f"REC-RLC-{uid}",
                    recommendation_type=(
                        "RETURN_TO_ORIGIN"
                        if action_mode == "RETURN_TO_ORIGINAL_DEPOT"
                        else "REALLOCATION"
                    ),
                    event=trf.event,
                    source_depot=trf.destination_depot,
                    destination_depot=target_depot,
                    destination_label=target_label,
                    predicted_demand=current_demand,
                    existing_buses=trf.existing_buses_snapshot + trf.buses_count,
                    required_buses=new_required,
                    recommended_buses_count=move_qty,
                    distance_km=chosen_metrics.distance_km,
                    estimated_travel_mins=chosen_metrics.travel_mins,
                    estimated_cost_inr=round(move_qty * chosen_metrics.cost_per_bus_inr, 2),
                    priority=PriorityChoices.MEDIUM,
                    status="PENDING_APPROVAL",
                    reason=reason,
                    is_simulation=is_simulation,
                )
                followup = BusTransfer.objects.create(
                    transfer_code=f"TRF-RLC-{uid}",
                    recommendation=rec,
                    event=trf.event,
                    source_depot=trf.destination_depot,
                    destination_depot=target_depot,
                    destination_label=target_label,
                    predicted_demand=current_demand,
                    existing_buses_snapshot=trf.existing_buses_snapshot,
                    required_buses_snapshot=new_required,
                    buses_count=move_qty,
                    lifecycle_status=TransferLifecycleChoices.PENDING_APPROVAL,
                    distance_km=chosen_metrics.distance_km,
                    estimated_travel_mins=chosen_metrics.travel_mins,
                    estimated_cost_inr=round(move_qty * chosen_metrics.cost_per_bus_inr, 2),
                    priority=PriorityChoices.MEDIUM,
                    reason=reason,
                    requested_by=requested_by,
                    is_return_transfer=(action_mode == "RETURN_TO_ORIGINAL_DEPOT"),
                    parent_transfer=trf,
                    cooldown_until=now + timedelta(minutes=cfg.transfer_cooldown_mins),
                    is_simulation=is_simulation,
                )
                parent_buses = list(trf.assigned_buses.all()[:move_qty])
                if parent_buses:
                    followup.assigned_buses.set(parent_buses)

                AllocationHistory.objects.create(
                    transfer=followup,
                    bus=parent_buses[0] if parent_buses else None,
                    action_type="REALLOCATION_REQUESTED",
                    from_depot=trf.destination_depot,
                    to_depot=target_depot,
                    buses_count=move_qty,
                    notes=reason,
                    actor=requested_by,
                    is_simulation=is_simulation,
                )
                created_followup_transfers.append(followup)
                decision_entry["followup_transfer_id"] = followup.id
                decision_entry["followup_transfer_code"] = followup.transfer_code
                if notify_callback is not None:
                    notify_callback(followup, rec)

    return {
        "evaluated_active_transfers": len(active_transfers),
        "recommendations_count": len(decisions),
        "decisions": decisions,
        "skipped_by_guards": skipped_guards,
    }


def benchmark_fixed_vs_dynamic_allocation(
    supply_nodes: list[SupplyNode],
    demand_nodes: list[DemandNode],
) -> dict[str, Any]:
    """Compare static fixed fleet assignment against OR-Tools dynamic fleet allocation with measurable KPIs."""
    dynamic_plan = solve_fleet_allocation_ortools(supply_nodes, demand_nodes)

    total_passengers = sum(d.predicted_passengers for d in demand_nodes)
    fixed_capacity_served = 0
    for d in demand_nodes:
        cap = d.existing_buses * d.bus_capacity * max(1, d.trips_per_bus)
        fixed_capacity_served += min(d.predicted_passengers, cap)

    allocated_by_dest: dict[tuple[int, str], int] = {}
    for a in dynamic_plan["allocations"]:
        k = (a["destination_depot_id"], a["destination_label"])
        allocated_by_dest[k] = allocated_by_dest.get(k, 0) + a["allocated_buses"]

    dynamic_capacity_served = 0
    for d in demand_nodes:
        k = (d.depot_id, d.destination_label or d.depot_name)
        dyn_buses = d.existing_buses + allocated_by_dest.get(k, 0)
        cap = dyn_buses * d.bus_capacity * max(1, d.trips_per_bus)
        dynamic_capacity_served += min(d.predicted_passengers, cap)

    fixed_unserved = max(0, total_passengers - fixed_capacity_served)
    dynamic_unserved = max(0, total_passengers - dynamic_capacity_served)

    fixed_cov_pct = round((fixed_capacity_served / max(1, total_passengers)) * 100.0, 2)
    dyn_cov_pct = round((dynamic_capacity_served / max(1, total_passengers)) * 100.0, 2)

    fixed_idle_surplus = sum(s.releasable_buses for s in supply_nodes)
    dynamic_idle_surplus = max(0, fixed_idle_surplus - dynamic_plan["total_allocated_buses"])

    return {
        "total_demand_passengers": total_passengers,
        "fixed_allocation": {
            "passengers_served_within_capacity": fixed_capacity_served,
            "unserved_or_overcrowded_passengers": fixed_unserved,
            "demand_coverage_pct": fixed_cov_pct,
            "shortage_buses_unaddressed": dynamic_plan["total_shortage_buses"],
            "idle_surplus_buses": fixed_idle_surplus,
        },
        "dynamic_ortools_allocation": {
            "passengers_served_within_capacity": dynamic_capacity_served,
            "unserved_or_overcrowded_passengers": dynamic_unserved,
            "demand_coverage_pct": dyn_cov_pct,
            "buses_redeployed": dynamic_plan["total_allocated_buses"],
            "remaining_shortage_buses": dynamic_plan["total_remaining_shortage"],
            "idle_surplus_buses": dynamic_idle_surplus,
            "estimated_transfer_cost_inr": dynamic_plan["total_estimated_cost_inr"],
        },
        "improvement": {
            "additional_passengers_served": dynamic_capacity_served - fixed_capacity_served,
            "coverage_gain_pct_points": round(dyn_cov_pct - fixed_cov_pct, 2),
            "overcrowding_reduction_pct": round(
                ((fixed_unserved - dynamic_unserved) / max(1, fixed_unserved)) * 100.0,
                2,
            )
            if fixed_unserved > 0
            else 0.0,
        },
        "plan": dynamic_plan,
    }
