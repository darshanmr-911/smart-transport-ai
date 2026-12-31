"""Route-level planning. Keep observed demand separate from interval estimates."""
from collections import defaultdict
from math import ceil
from datetime import timedelta
from types import SimpleNamespace

from django.utils import timezone
from ortools.sat.python import cp_model

from machine_learning.demand_pipeline import (
    TIME_SLOT_SHARES, load_or_train_best_bundle, predict_route_interval_demand,
)
from machine_learning.optimization_engine import ACTIVE_TRANSFER_STATES, compute_arc_metrics, _haversine_km, ArcMetrics
from .models import (
    Bus, BusSchedule, BusTransfer, DepotDistance, Driver, Event, PassengerDemand,
    PassengerRecord, Route, SystemOptimizationSetting,
)

DEPOTS = ("Harohalli", "Ramanagara")


def occupancy(demand, capacity):
    return round(100 * demand / capacity, 1) if capacity else None


def snapshot(day, slot, *, ignore=None, smart=False):
    cfg = SystemOptimizationSetting.get_active()
    routes = Route.objects.filter(is_active=True, depot__is_active=True,
        **({} if smart else {"depot__name__in": DEPOTS})).select_related("depot", "operator").order_by("pk")
    bundle = load_or_train_best_bundle() if PassengerRecord.objects.exists() else None
    observations = {}
    for record in PassengerDemand.objects.filter(
        period_date=day, time_slot__in=["FULL_DAY", "ALL_DAY"] if slot == "FULL_DAY" else [slot],
        granularity="DAILY" if slot == "FULL_DAY" else "HOURLY",
        is_simulation=False, provenance__in=["ACTUAL_HISTORICAL", "TICKETING", "MANUAL_REPORT"]
    ).order_by("pk"):
        observations[record.route_id] = record

    windows = list(TIME_SLOT_SHARES)[:-1]
    rollover = slot in ("NIGHT", "FULL_DAY")
    following = "MORNING_PEAK" if rollover else windows[windows.index(slot) + 1]
    next_day = day + timedelta(days=int(rollover))
    events = {}
    upcoming = {}
    for event in Event.objects.filter(is_simulation=False, status__in=["ACTIVE", "UPCOMING"],
            start_datetime__date__lte=next_day, end_datetime__date__gte=day).prefetch_related("affected_routes"):
        for route in event.affected_routes.all():
            if timezone.localdate(event.start_datetime) <= day:
                events[route.pk] = event
            if timezone.localdate(event.end_datetime) >= next_day:
                upcoming[route.pk] = event
    trips = defaultdict(list)
    for schedule in BusSchedule.objects.filter(is_active=True).exclude(trip_status="CANCELLED"):
        trips[schedule.day_type, schedule.route_id].append(schedule.trips_count)

    def runs_for(route, date, window):
        day_type = "WEEKEND" if date.weekday() >= 5 else "WEEKDAY"
        planned = trips[day_type, route.pk] or [route.trips_per_bus_per_day]
        return max(1, int(min(planned) * TIME_SLOT_SHARES[window][0]))

    reserved = BusTransfer.objects.filter(is_simulation=False,
        lifecycle_status__in=ACTIVE_TRANSFER_STATES).exclude(pk=ignore)
    outgoing = set(reserved.exclude(lifecycle_status="ACTIVE").values_list("assigned_buses", flat=True))
    locked = set(reserved.values_list("assigned_buses", flat=True))
    inbound = defaultdict(int)
    deployed = {}
    for transfer in reserved.filter(lifecycle_status="ACTIVE", balance__isnull=False).prefetch_related("assigned_buses"):
        for bus in transfer.assigned_buses.all():
            deployed[bus.pk] = transfer.balance["duration"]
    for t in reserved.exclude(lifecycle_status="ACTIVE"):
        inbound[t.destination_route_id] += t.buses_count
    fleet = defaultdict(list)
    for bus in Bus.objects.filter(is_simulation=False, status__in=["OPERATING", "AVAILABLE", "ALLOCATED_TEMP"]
            ).exclude(pk__in=outgoing - {None}).order_by("pk"):
        fleet[bus.current_route_id].append(bus)

    rows = {}
    for r in routes:
        buses = [b for b in fleet[r.pk] if b.current_depot_id == r.depot_id]
        prediction = predict_route_interval_demand(r, target_date=day, time_slot=slot,
            bundle=bundle, event=events.get(r.pk))
        observed = observations.get(r.pk)
        demand = max(prediction["predicted_passengers"], observed.total_passengers if observed else 0)
        runs = runs_for(r, day, slot)
        capacity = sum(b.capacity * (min(runs, deployed[b.pk] // max(1, r.estimated_trip_mins))
                       if b.pk in deployed else runs) for b in buses)
        unit = max(1, r.bus_capacity) * runs
        minimum = max(1, cfg.min_route_service_buses, r.min_buses_required,
                      ceil(r.scheduled_buses * r.operator.min_route_service_ratio))
        # Remove largest vehicles first so any subset of this size is safe.
        spare = 0
        remaining = capacity
        for b in sorted(buses, key=lambda b: -b.capacity):
            if len(buses) - spare <= minimum or remaining - b.capacity * runs < demand:
                break
            remaining -= b.capacity * runs
            spare += 1
        current_spare = spare
        next_demand = None
        if smart and spare:
            next_demand = predict_route_interval_demand(
                r, target_date=next_day, time_slot=following, bundle=bundle,
                event=upcoming.get(r.pk))["predicted_passengers"]
            next_runs = runs_for(r, next_day, following)
            seats = sorted(b.capacity for b in buses if b.pk not in deployed)
            while spare and sum(seats[:max(0, len(seats)-spare)]) * next_runs < next_demand:
                spare -= 1
        shortage = max(0, minimum - len(buses), ceil((demand - capacity) / unit))
        status = ("Overcrowded" if demand > capacity else
                  "Underutilized" if capacity and demand <= capacity * (.8 if smart else .7) else "Balanced")
        rows[r.pk] = dict(id=r.pk, depot=r.depot.name, route=f"{r.code} · {r.name}",
            observed=observed.total_passengers if observed else None,
            provenance=observed.provenance if observed else None,
            predicted=prediction["predicted_passengers"], model=prediction["model_used"],
            event=events[r.pk].name if r.pk in events else None, demand=demand,
            origin=r.origin, destination=r.destination, minimum_buses=minimum,
            frequency_minutes=r.base_frequency_mins,
            max_headway=ceil(r.base_frequency_mins * max(minimum, r.scheduled_buses) / minimum), next_demand=next_demand,
            next_window=following, buses=len(buses), required=len(buses) + shortage - current_spare, trips=runs,
            capacity=capacity, occupancy=occupancy(demand, capacity), status=status,
            shortage=shortage, surplus=spare, pending=inbound[r.pk],
            unmet=max(0, demand-capacity), wait=round(r.base_frequency_mins *
                max(1, demand / max(1, capacity)) / 2, 1) if buses else None,
            _minimum=minimum, _route=r, _buses=[b for b in buses if b.pk not in locked and
                b.original_depot_id == r.depot_id and b.status in ("AVAILABLE", "OPERATING")
                and not (b.cooldown_until and b.cooldown_until > timezone.now())])
        if smart:
            row = rows[r.pk]
            row["surplus"] = min(spare, len(row["_buses"]))
    return rows


def corridor(source, target, distances, cfg, *, smart=False):
    if source.operator_id != target.operator_id or source.service_type != target.service_type:
        return None
    pair = source.depot_id, target.depot_id
    if pair[0] != pair[1] and (pair not in distances or not distances[pair].is_authorized_corridor):
        return None
    def node(r):
        return SimpleNamespace(depot_id=r.depot_id, depot_name=r.depot.name)
    base = compute_arc_metrics(node(source), node(target), distances, cfg.fuel_cost_per_km_inr,
                               cfg.driver_cost_per_hour_inr)
    if not smart:
        return base
    # Origin separation provides a lower bound when depot distance understates deadheading.
    km = round(_haversine_km(source.origin_lat, source.origin_lng,
                             target.origin_lat, target.origin_lng), 2)
    if km <= base.distance_km:
        return base
    minutes = max(base.travel_mins, ceil(km * 60 / 40))
    cost = km * cfg.fuel_cost_per_km_inr + minutes * cfg.driver_cost_per_hour_inr / 60
    return ArcMetrics(km, minutes, round(cost, 2), base.corridor_name)


def drivers(ignore=None):
    busy = BusTransfer.objects.filter(is_simulation=False, lifecycle_status__in=ACTIVE_TRANSFER_STATES
        ).exclude(pk=ignore).values_list("assigned_driver_id", flat=True)
    return Driver.objects.filter(status="AVAILABLE", conductor_available=True,
        assigned_bus=None).exclude(pk__in=set(busy)-{None}).order_by("pk")


def deployment_trips(row, duration):
    return min(row["trips"], duration // max(1, row["_route"].estimated_trip_mins))


def optimize(rows, duration, *, smart=False, scope=None):
    cfg = SystemOptimizationSetting.get_active()
    distances = {(d.source_depot_id, d.destination_depot_id): d for d in DepotDistance.objects.all()}
    model = cp_model.CpModel()
    groups = defaultdict(list)
    limits = {}
    options = []
    scores = []
    crew = list(drivers())
    for s in rows.values():
        if s["status"] != "Underutilized" or not s["surplus"]:
            continue
        src = s["_route"]
        local = [d for d in crew if d.current_depot_id == src.depot_id]
        reserve = Bus.objects.filter(current_depot=src.depot, is_simulation=False,
            status__in=["AVAILABLE", "RESERVED"], current_route=None).count()
        if reserve < src.depot.min_reserve_buses:
            continue
        for t in rows.values():
            runs = deployment_trips(t, duration)
            if not runs:
                continue
            need = ceil(t["unmet"] / (runs * max(1, t["_route"].bus_capacity))) - t["pending"]
            if need <= 0 or t["status"] != "Overcrowded":
                continue
            dst = t["_route"]
            if scope is not None and not scope.intersection((src.depot_id, dst.depot_id)):
                continue
            arc = corridor(src, dst, distances, cfg, smart=smart)
            if not arc:
                continue
            hours = (duration + arc.travel_mins) / 60
            for bus in s["_buses"]:
                if bus.service_type != dst.service_type or bus.capacity < dst.bus_capacity or bus.operator_id != dst.operator_id:
                    continue
                # Group identical shifts. Assign individual drivers after solving.
                for shift in sorted({d.max_shift_hours-d.shift_hours_today for d in local}):
                    if shift < hours:
                        continue
                    x = model.new_bool_var("")
                    for key, limit in [
                        (("bus", bus.pk), 1), (("src", src.pk), s["surplus"]),
                        (("dst", dst.pk), need),
                        (("crew", src.depot_id, shift), sum(d.max_shift_hours-d.shift_hours_today == shift for d in local)),
                    ]:
                        groups[key].append(x)
                        limits[key] = limit
                    options.append((x, s, t, bus, shift, arc))
                    scores.append(x * int(100000 + need*10000 + t["demand"]*10 +
                        (s["surplus"] * 100 if smart else 0) + (t["wait"] or dst.base_frequency_mins)*100 - arc.cost_per_bus_inr - arc.travel_mins*10))
    for key, variables in groups.items():
        model.add(sum(variables) <= limits[key])
    model.maximize(sum(scores))
    solver = cp_model.CpSolver()
    solver.parameters.num_search_workers = 1
    solver.parameters.max_time_in_seconds = 5
    if solver.solve(model) not in (cp_model.OPTIMAL, cp_model.FEASIBLE):
        return []
    moves = []
    for x, s, t, bus, shift, arc in options:
        if solver.value(x):
            driver = next(d for d in crew if d.current_depot_id == bus.current_depot_id
                          and d.max_shift_hours-d.shift_hours_today == shift)
            crew.remove(driver)
            moves.append((s, t, bus, driver, arc))
    return moves
