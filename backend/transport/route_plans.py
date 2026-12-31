"""Public route-pair comparisons and review identity for Smart Route Reallocation."""
import hashlib
import json
from collections import defaultdict


def comparison(row):
    keys = ("id", "depot", "route", "origin", "destination", "demand", "buses", "required",
            "after_buses", "occupancy", "after_occupancy", "after_unmet", "surplus",
            "minimum_buses", "frequency_minutes", "next_demand")
    return {key: row[key] for key in keys}


def reviewed_plan(rows, moves, day, slot, duration):
    groups = defaultdict(list)
    for source, target, bus, driver, arc in moves:
        groups[source["id"], target["id"]].append((bus.pk, driver.pk, arc))
    result = {}
    for pair, vehicles in sorted(groups.items()):
        source, target = (comparison(rows[key]) for key in pair)
        arc = vehicles[0][2]
        result[pair] = dict(
            source=source, destination=target, count=len(vehicles),
            minutes=arc.travel_mins, distance=arc.distance_km,
            cost=round(arc.cost_per_bus_inr * len(vehicles), 2),
            reason=(f"{source['surplus']} releasable after the next demand check. "
                    f"Retains at least {source['minimum_buses']} buses. "
                    f"Compatible crew and service on {arc.corridor_name}."),
        )
    identity = [str(day), slot, duration, list(result.values()),
                sorted((s["id"], t["id"], b.pk, d.pk) for s,t,b,d,_ in moves)]
    return result, hashlib.sha256(json.dumps(identity, sort_keys=True).encode()).hexdigest()
