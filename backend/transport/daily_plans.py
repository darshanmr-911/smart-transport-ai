"""Read-only daily scenarios. No transfer or recommendation writes."""
from collections import Counter

import pandas as pd

from machine_learning.daily import DEPOTS, predict
from machine_learning.optimization_engine import (
    DemandNode, build_live_depot_supply_node, solve_fleet_allocation_ortools,
)
from .models import Bus, Depot, DepotDistance, Route


def schedule_days(bundle, start, end):
    if start > end or (end-start).days > 365 or start.isoformat() <= bundle["info"]["end"]:
        raise ValueError("Select 1–366 days after the last training date")
    dates = pd.DataFrame({"date": pd.date_range(start, end)})
    routes = bundle["routes"].drop(columns=["date"])
    frame = dates.merge(routes, how="cross")
    frame["predicted"] = predict(bundle["model"], frame, bundle["info"]["selected"]).round().astype(int)
    frame["capacity"] = frame.trips * frame.seats
    frame["unserved"] = (frame.predicted-frame.capacity).clip(lower=0)
    frame["extra"] = (frame.unserved+frame.seats-1)//frame.seats
    return frame


def network(bundle, day, minutes, duration, turnaround, lead):
    if min(duration, minutes) <= 0 or min(lead, turnaround) < 0:
        raise ValueError("Invalid time budget")
    cycles = (minutes+turnaround)//(duration+turnaround)
    if cycles < 1:
        raise ValueError("No trip fits the operating window")
    days = schedule_days(bundle, day, day)
    days["required"] = (days.trips+days.extra+cycles-1)//cycles
    supplies, demands, summary = [], [], []
    for code, name in DEPOTS.items():
        depot = Depot.objects.filter(name__iexact=name, is_active=True).first()
        rows = days[days.depot == code]
        if depot is None or rows.empty:
            raise ValueError("Both active depots and schedule sets are required")
        fleet = Counter(Bus.objects.filter(current_depot=depot, is_simulation=False)
                        .values_list("status", flat=True))
        node = build_live_depot_supply_node(depot)
        target = max(int(rows.required.sum()), fleet["OPERATING"], node.required_buses,
                     sum(Route.objects.filter(depot=depot, is_active=True).values_list("min_buses_required", flat=True)))
        node.required_buses = target
        supplies.append(node)
        local = min(node.total_serviceable_buses, fleet["OPERATING"]+node.available_drivers)
        demands.append(DemandNode(code, depot.pk, name, node.operator_code, node.allow_inter_operator,
                                  depot.latitude, depot.longitude, int(rows.predicted.sum()), 1, 1,
                                  local, explicit_required_buses=target))
        summary.append(dict(depot=code, predicted=int(rows.predicted.sum()), required=target,
                            operating=fleet["OPERATING"], available=fleet["AVAILABLE"],
                            maintenance=fleet["MAINTENANCE"], reserved=fleet["RESERVED"],
                            releasable=node.releasable_buses, shortage=max(0, target-local)))
    # Do not allow the solver's distance fallback on an unverified corridor.
    for source in supplies:
        for dest in demands:
            if source.depot_id == dest.depot_id or not dest.shortage_buses:
                continue
            if not DepotDistance.objects.filter(source_depot_id=source.depot_id,
                    destination_depot_id=dest.depot_id, is_authorized_corridor=True,
                    estimated_travel_mins__lte=lead).exists():
                source.available_drivers = 0
    plan = solve_fleet_allocation_ortools(supplies, demands, max_transfer_time_mins=lead)
    return dict(depots=summary, allocations=plan["allocations"],
                shortage=plan["total_remaining_shortage"], date=day.isoformat(),
                note="Synthetic one-day preview using last scheduled trips and current fleet snapshot. "
                     "Confirm crew, departure times, return and manager approval before dispatch.")
