"""Seed normalized operators, depots, distances, routes, buses, drivers, schedules, and RBAC demo users."""

from __future__ import annotations

import math
import os
from datetime import time, timedelta

from django.contrib.auth.models import User
from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone

from transport.models import (
    Bus,
    BusSchedule,
    BusStatusChoices,
    DataProvenanceChoices,
    Depot,
    DepotDistance,
    DepotFleet,
    Driver,
    DriverStatusChoices,
    Event,
    EventTypeChoices,
    FleetAvailability,
    PassengerDemand,
    PassengerRecord,
    PriorityChoices,
    Route,
    SystemOptimizationSetting,
    TransportOperator,
    UserProfile,
    UserRoleChoices,
)

PLACE_COORDS: dict[str, tuple[float, float]] = {
    "RAMANAGARA": (12.7150, 77.2813),
    "RMN": (12.7150, 77.2813),
    "HAROHALLI": (12.6819, 77.4363),
    "KANAKAPURA": (12.5462, 77.4197),
    "KKP": (12.5462, 77.4197),
    "CHANNAPATNA": (12.6518, 77.2067),
    "CPT": (12.6518, 77.2067),
    "MAGADI": (12.9571, 77.2248),
    "MGD": (12.9571, 77.2248),
    "MYSURU": (12.3118, 76.6529),
    "MYSORE": (12.3118, 76.6529),
    "BENGALURU": (12.9767, 77.5713),
    "MAJESTIC": (12.9767, 77.5713),
    "KBS": (12.9767, 77.5713),
    "KR MARKET": (12.9634, 77.5769),
    "BANASHANKARI": (12.9182, 77.5733),
    "BSK": (12.9182, 77.5733),
    "SILK BOARD": (12.9177, 77.6238),
    "CHINNASWAMY STADIUM": (12.9788, 77.5996),
    "BIDADI": (12.7981, 77.3872),
    "MARALAVADI": (12.6164, 77.5236),
    "MANDYA": (12.5218, 76.8951),
    "MALAVALLI": (12.3837, 77.0610),
    "MM HILLS": (12.0339, 77.5920),
    "TIRUPATI": (13.6288, 79.4192),
    "TUMAKURU": (13.3379, 77.1173),
    "ANEKAL": (12.7111, 77.6956),
}

DEPOT_SEED = [
    {
        "code": "RMN",
        "name": "Ramanagara",
        "operator": "KSRTC",
        "region": "Ramanagara Division",
        "city": "Ramanagara",
        "lat": 12.7150,
        "lng": 77.2813,
        "capacity": 120,
        "min_reserve": 4,
        "fleet": {"operating": 88, "available": 7, "maintenance": 5, "breakdown": 2, "reserved": 4},
    },
    {
        "code": "HRH",
        "name": "Harohalli",
        "operator": "KSRTC",
        "region": "Ramanagara Division",
        "city": "Harohalli",
        "lat": 12.6819,
        "lng": 77.4363,
        "capacity": 85,
        "min_reserve": 3,
        "fleet": {"operating": 55, "available": 8, "maintenance": 3, "breakdown": 1, "reserved": 3},
    },
    {
        "code": "KKP",
        "name": "Kanakapura",
        "operator": "KSRTC",
        "region": "Ramanagara Division",
        "city": "Kanakapura",
        "lat": 12.5462,
        "lng": 77.4197,
        "capacity": 65,
        "min_reserve": 2,
        "fleet": {"operating": 20, "available": 10, "maintenance": 2, "breakdown": 1, "reserved": 2},
    },
    {
        "code": "CPT",
        "name": "Channapatna",
        "operator": "KSRTC",
        "region": "Ramanagara Division",
        "city": "Channapatna",
        "lat": 12.6518,
        "lng": 77.2067,
        "capacity": 60,
        "min_reserve": 2,
        "fleet": {"operating": 34, "available": 6, "maintenance": 2, "breakdown": 1, "reserved": 2},
    },
    {
        "code": "MGD",
        "name": "Magadi",
        "operator": "KSRTC",
        "region": "Ramanagara Division",
        "city": "Magadi",
        "lat": 12.9571,
        "lng": 77.2248,
        "capacity": 50,
        "min_reserve": 2,
        "fleet": {"operating": 28, "available": 5, "maintenance": 2, "breakdown": 0, "reserved": 2},
    },
    {
        "code": "MYS",
        "name": "Mysuru",
        "operator": "KSRTC",
        "region": "Mysuru Division",
        "city": "Mysuru",
        "lat": 12.3118,
        "lng": 76.6529,
        "capacity": 140,
        "min_reserve": 4,
        "fleet": {"operating": 40, "available": 2, "maintenance": 3, "breakdown": 1, "reserved": 4},
    },
    {
        "code": "KBS",
        "name": "Majestic",
        "operator": "BMTC",
        "region": "Bengaluru Metro",
        "city": "Bengaluru",
        "lat": 12.9767,
        "lng": 77.5713,
        "capacity": 150,
        "min_reserve": 5,
        "fleet": {"operating": 48, "available": 12, "maintenance": 3, "breakdown": 1, "reserved": 4},
    },
    {
        "code": "CSH",
        "name": "Chinnaswamy Stadium Hub",
        "operator": "BMTC",
        "region": "Bengaluru Metro",
        "city": "Bengaluru",
        "lat": 12.9788,
        "lng": 77.5996,
        "capacity": 90,
        "min_reserve": 2,
        "fleet": {"operating": 35, "available": 0, "maintenance": 1, "breakdown": 0, "reserved": 2},
    },
    {
        "code": "SLK",
        "name": "Silk Board",
        "operator": "BMTC",
        "region": "Bengaluru Metro",
        "city": "Bengaluru",
        "lat": 12.9177,
        "lng": 77.6238,
        "capacity": 85,
        "min_reserve": 3,
        "fleet": {"operating": 30, "available": 9, "maintenance": 2, "breakdown": 1, "reserved": 2},
    },
    {
        "code": "BSK",
        "name": "Banashankari",
        "operator": "BMTC",
        "region": "Bengaluru Metro",
        "city": "Bengaluru",
        "lat": 12.9182,
        "lng": 77.5733,
        "capacity": 80,
        "min_reserve": 3,
        "fleet": {"operating": 28, "available": 8, "maintenance": 2, "breakdown": 0, "reserved": 2},
    },
]

EXACT_HIGHWAY_KM: dict[tuple[str, str], tuple[float, int, str]] = {
    ("HRH", "RMN"): (26.0, 38, "Harohalli -> Bidadi -> Ramanagara Link"),
    ("KKP", "HRH"): (18.0, 26, "NH-948 Kanakapura -> Harohalli"),
    ("KKP", "RMN"): (28.0, 42, "Kanakapura -> Ramanagara District Road"),
    ("KKP", "MYS"): (112.0, 140, "Kanakapura -> Malavalli -> Bannur -> Mysuru"),
    ("HRH", "MYS"): (118.0, 148, "Harohalli -> Ramanagara -> NH-275 Mysuru Expressway"),
    ("RMN", "MYS"): (95.0, 105, "NH-275 Bengaluru-Mysuru Access Highway"),
    ("CPT", "MYS"): (83.0, 92, "NH-275 Channapatna -> Mandya -> Mysuru"),
    ("CPT", "RMN"): (12.5, 18, "NH-275 Channapatna <-> Ramanagara"),
    ("HRH", "BSK"): (29.0, 46, "NH-948 Kanakapura Road -> Banashankari TTMC"),
    ("CSH", "KBS"): (4.5, 16, "MG Road / Cubbon Park -> Kempegowda Majestic"),
    ("CSH", "SLK"): (11.5, 32, "Richmond -> Hosur Road -> Silk Board Junction"),
    ("CSH", "BSK"): (10.2, 28, "Lalbagh -> Jayanagar -> Banashankari TTMC"),
    ("KBS", "SLK"): (13.8, 36, "Majestic -> Town Hall -> Hosur Road -> Silk Board"),
    ("KBS", "BSK"): (9.6, 26, "Majestic -> Chamarajpet -> Banashankari"),
    ("BSK", "SLK"): (8.4, 22, "Outer Ring Road Banashankari <-> Silk Board"),
}

REGIONAL_EXTRA_ROUTES = [
    ("KKP", "KKP-01", "Kanakapura", "Banashankari", "Ordinary", 44.0, 75, 4, 8),
    ("KKP", "KKP-02", "Kanakapura", "Mysuru", "Express", 112.0, 140, 3, 6),
    ("KKP", "KKP-03", "Kanakapura", "Ramanagara", "Ordinary", 28.0, 45, 3, 6),
    ("CPT", "CPT-01", "Channapatna", "Mysuru", "Express", 83.0, 95, 4, 10),
    ("CPT", "CPT-02", "Channapatna", "Bengaluru", "Express", 60.0, 85, 5, 12),
    ("MGD", "MGD-01", "Magadi", "Majestic", "Ordinary", 51.0, 85, 4, 10),
    ("MYS", "MYS-01", "Mysuru", "Bengaluru", "Express", 143.0, 165, 8, 16),
    ("MYS", "MYS-02", "Mysuru", "Chamundi Hills", "Ordinary", 13.0, 30, 5, 12),
    ("MYS", "MYS-03", "Mysuru", "Nanjangud", "Ordinary", 26.0, 40, 4, 12),
    ("KBS", "KBS-01", "Majestic", "Electronic City", "Express", 21.0, 50, 6, 14),
    ("KBS", "KBS-02", "Majestic", "Whitefield", "Ordinary", 23.0, 65, 6, 14),
    ("CSH", "CSH-MAJ", "Chinnaswamy Stadium", "Majestic", "Ordinary", 4.5, 18, 5, 15),
    ("CSH", "CSH-SLK", "Chinnaswamy Stadium", "Silk Board", "Express", 11.5, 34, 4, 12),
    ("CSH", "CSH-BSK", "Chinnaswamy Stadium", "Banashankari", "Ordinary", 10.2, 30, 3, 8),
    ("SLK", "SLK-01", "Silk Board", "Hebbal", "Express", 24.0, 60, 5, 12),
    ("BSK", "BSK-01", "Banashankari", "ITPL", "Express", 25.0, 65, 5, 12),
]


def _haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6371.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def _lookup_place_coords(place_name: str, fallback: tuple[float, float]) -> tuple[float, float]:
    upper = place_name.upper().strip()
    for key, coords in PLACE_COORDS.items():
        if key in upper:
            return coords
    return fallback


class Command(BaseCommand):
    help = "Seed normalized Smart Transport AI network, fleet, routes, schedules, events, and RBAC accounts."

    def handle(self, *args, **options):
        demo_password = os.getenv("DEMO_DEFAULT_PASSWORD", "Transport@2026")

        with transaction.atomic():
            SystemOptimizationSetting.get_active()

            ksrtc, _ = TransportOperator.objects.update_or_create(
                code="KSRTC",
                defaults={
                    "name": "Karnataka State Road Transport Corporation",
                    "region": "Southern Karnataka",
                    "headquarters": "Bengaluru",
                    "allow_inter_operator_sharing": True,
                    "fuel_cost_per_km_inr": 42.0,
                    "driver_cost_per_hour_inr": 260.0,
                    "min_route_service_ratio": 0.60,
                },
            )
            bmtc, _ = TransportOperator.objects.update_or_create(
                code="BMTC",
                defaults={
                    "name": "Bengaluru Metropolitan Transport Corporation",
                    "region": "Bengaluru Metropolitan Area",
                    "headquarters": "Bengaluru",
                    "allow_inter_operator_sharing": True,
                    "fuel_cost_per_km_inr": 44.0,
                    "driver_cost_per_hour_inr": 275.0,
                    "min_route_service_ratio": 0.60,
                },
            )
            operators = {"KSRTC": ksrtc, "BMTC": bmtc}

            depots_by_code: dict[str, Depot] = {}
            depots_by_name: dict[str, Depot] = {}
            for d in DEPOT_SEED:
                op = operators[d["operator"]]
                fl = d["fleet"]
                total_fleet = sum(fl.values())
                depot_obj, _ = Depot.objects.update_or_create(
                    code=d["code"],
                    defaults={
                        "name": d["name"],
                        "operator": op,
                        "region": d["region"],
                        "city": d["city"],
                        "latitude": d["lat"],
                        "longitude": d["lng"],
                        "total_capacity": d["capacity"],
                        "min_reserve_buses": d["min_reserve"],
                        "address": f"{d['name']} Central Bus Depot, {d['city']}, Karnataka",
                        "is_active": True,
                    },
                )
                depots_by_code[d["code"]] = depot_obj
                depots_by_name[d["name"]] = depot_obj

                # Keep v1 DepotFleet synchronized for Ramanagara & Harohalli (keep existing if present)
                if d["name"] in ("Ramanagara", "Harohalli"):
                    DepotFleet.objects.get_or_create(
                        depot=d["name"],
                        defaults={
                            "total_buses": total_fleet,
                            "operating_buses": fl["operating"],
                            "available_buses": fl["available"],
                            "maintenance_buses": fl["maintenance"],
                            "breakdown_buses": fl["breakdown"],
                            "reserved_buses": fl["reserved"],
                        },
                    )

            # Seed pairwise DepotDistance records
            depot_codes = list(depots_by_code.keys())
            for c1 in depot_codes:
                for c2 in depot_codes:
                    if c1 == c2:
                        continue
                    d1, d2 = depots_by_code[c1], depots_by_code[c2]
                    exact = EXACT_HIGHWAY_KM.get((c1, c2)) or EXACT_HIGHWAY_KM.get((c2, c1))
                    if exact:
                        dist_km, travel_mins, corridor = exact
                    else:
                        raw = _haversine_km(d1.latitude, d1.longitude, d2.latitude, d2.longitude)
                        dist_km = round(max(4.0, raw * 1.24), 1)
                        avg_speed_kmh = 44.0 if d1.operator_id == ksrtc.id else 26.0
                        travel_mins = max(12, int(round((dist_km / avg_speed_kmh) * 60)))
                        corridor = f"{d1.name} <-> {d2.name} Regional Link"

                    fuel_cost = round(dist_km * d1.operator.fuel_cost_per_km_inr, 2)
                    DepotDistance.objects.update_or_create(
                        source_depot=d1,
                        destination_depot=d2,
                        defaults={
                            "distance_km": dist_km,
                            "estimated_travel_mins": travel_mins,
                            "fuel_cost_per_bus_inr": fuel_cost,
                            "corridor_name": corridor,
                            "is_authorized_corridor": True,
                        },
                    )

            # Sync Routes from loaded PassengerRecord rows (Ramanagara & Harohalli)
            routes_created = 0
            distinct_pr_routes = (
                PassengerRecord.objects.values(
                    "depot",
                    "scch_no",
                    "origin",
                    "destination",
                    "route",
                    "service_type",
                    "inter_intra",
                    "route_group",
                )
                .distinct()
            )
            for r in distinct_pr_routes:
                depot_obj = depots_by_name.get(r["depot"])
                if not depot_obj:
                    continue
                o_lat, o_lng = _lookup_place_coords(
                    r["origin"],
                    (depot_obj.latitude, depot_obj.longitude),
                )
                d_lat, d_lng = _lookup_place_coords(
                    r["destination"],
                    (12.9767, 77.5713),
                )
                dist = round(max(12.0, _haversine_km(o_lat, o_lng, d_lat, d_lng) * 1.22), 1)
                trip_mins = max(25, int(round((dist / 40.0) * 60)))
                _, created = Route.objects.update_or_create(
                    depot=depot_obj,
                    code=r["scch_no"],
                    defaults={
                        "name": r["route"],
                        "operator": depot_obj.operator,
                        "origin": r["origin"],
                        "destination": r["destination"],
                        "origin_lat": o_lat,
                        "origin_lng": o_lng,
                        "destination_lat": d_lat,
                        "destination_lng": d_lng,
                        "distance_km": dist,
                        "estimated_trip_mins": trip_mins,
                        "service_type": r["service_type"] or "Ordinary",
                        "inter_intra": r["inter_intra"] or "Intra-State",
                        "route_group": r["route_group"] or "",
                        "bus_capacity": 50,
                        "min_buses_required": 1,
                        "scheduled_buses": 1,
                        "trips_per_bus_per_day": 4,
                        "base_frequency_mins": 30,
                        "is_active": True,
                    },
                )
                if created:
                    routes_created += 1

            # Seed Regional / Metro routes for other depots
            for d_code, r_code, orig, dest, stype, dist_km, trip_m, min_b, sched_b in REGIONAL_EXTRA_ROUTES:
                depot_obj = depots_by_code[d_code]
                o_lat, o_lng = _lookup_place_coords(orig, (depot_obj.latitude, depot_obj.longitude))
                d_lat, d_lng = _lookup_place_coords(dest, (12.9767, 77.5713))
                Route.objects.update_or_create(
                    depot=depot_obj,
                    code=r_code,
                    defaults={
                        "name": f"{orig} -> {dest}",
                        "operator": depot_obj.operator,
                        "origin": orig,
                        "destination": dest,
                        "origin_lat": o_lat,
                        "origin_lng": o_lng,
                        "destination_lat": d_lat,
                        "destination_lng": d_lng,
                        "distance_km": dist_km,
                        "estimated_trip_mins": trip_m,
                        "service_type": stype,
                        "inter_intra": "Intra-State",
                        "route_group": f"{depot_obj.region} Corridor",
                        "bus_capacity": 50,
                        "min_buses_required": min_b,
                        "scheduled_buses": sched_b,
                        "trips_per_bus_per_day": 4 if depot_obj.operator_id == ksrtc.id else 6,
                        "base_frequency_mins": 20,
                        "is_active": True,
                    },
                )

            # Sync PassengerDemand normalized table from PassengerRecord if empty
            if PassengerRecord.objects.exists() and not PassengerDemand.objects.filter(is_simulation=False).exists():
                route_lookup = {
                    (rt.depot.name, rt.code): rt
                    for rt in Route.objects.select_related("depot").all()
                }
                pd_batch = []
                for pr in PassengerRecord.objects.all().iterator():
                    rt = route_lookup.get((pr.depot, pr.scch_no))
                    dep = depots_by_name.get(pr.depot)
                    if not rt or not dep:
                        continue
                    prov = (
                        DataProvenanceChoices.ACTUAL_HISTORICAL
                        if "actual" in pr.data_type.lower()
                        else DataProvenanceChoices.SYNTHETIC_DATASET
                    )
                    pd_batch.append(
                        PassengerDemand(
                            depot=dep,
                            route=rt,
                            period_date=timezone.datetime(pr.year, pr.month_no, 1).date(),
                            time_slot="MONTHLY_AGGREGATE",
                            year=pr.year,
                            month_no=pr.month_no,
                            granularity="MONTHLY",
                            shakthi_passengers=pr.shakthi,
                            non_shakthi_passengers=pr.non_shakthi,
                            total_passengers=pr.total,
                            is_holiday=bool(pr.festivals_events),
                            festival_or_event_name=pr.festivals_events[:250],
                            provenance=prov,
                            is_simulation=False,
                        )
                    )
                if pd_batch:
                    PassengerDemand.objects.bulk_create(pd_batch, batch_size=1000)

            # Seed Buses & Drivers per depot (idempotent if buses don't exist yet)
            if not Bus.objects.filter(is_simulation=False).exists():
                buses_to_create = []
                drivers_to_create = []
                for d in DEPOT_SEED:
                    depot_obj = depots_by_code[d["code"]]
                    depot_routes = list(Route.objects.filter(depot=depot_obj))
                    fl = d["fleet"]
                    rto_code = "01" if d["operator"] == "BMTC" else ("09" if d["code"] == "MYS" else "42")
                    seq = 1
                    status_counts = [
                        (BusStatusChoices.OPERATING, fl["operating"]),
                        (BusStatusChoices.AVAILABLE, fl["available"]),
                        (BusStatusChoices.MAINTENANCE, fl["maintenance"]),
                        (BusStatusChoices.BREAKDOWN, fl["breakdown"]),
                        (BusStatusChoices.RESERVED, fl["reserved"]),
                    ]
                    for b_status, count in status_counts:
                        for _ in range(count):
                            reg = f"KA-{rto_code}-{d['code']}-{1000 + seq}"
                            assigned_route = (
                                depot_routes[(seq - 1) % len(depot_routes)]
                                if (depot_routes and b_status == BusStatusChoices.OPERATING)
                                else None
                            )
                            buses_to_create.append(
                                Bus(
                                    registration_number=reg,
                                    operator=depot_obj.operator,
                                    original_depot=depot_obj,
                                    current_depot=depot_obj,
                                    current_route=assigned_route,
                                    service_type=assigned_route.service_type if assigned_route else "Ordinary",
                                    capacity=50,
                                    status=b_status,
                                    assigned_since=timezone.now() - timedelta(hours=4),
                                    is_simulation=False,
                                )
                            )
                            seq += 1

                    # Drivers: operating + available + 2 standby
                    driver_total = fl["operating"] + fl["available"] + 2
                    for d_idx in range(1, driver_total + 1):
                        d_status = (
                            DriverStatusChoices.ON_DUTY
                            if d_idx <= fl["operating"]
                            else DriverStatusChoices.AVAILABLE
                        )
                        drivers_to_create.append(
                            Driver(
                                employee_id=f"DRV-{d['code']}-{d_idx:03d}",
                                full_name=f"{d['name']} Crew {d_idx:02d}",
                                phone=f"+9198450{depot_obj.id:02d}{d_idx:03d}",
                                license_number=f"KA{rto_code}2022{depot_obj.id:02d}{d_idx:04d}",
                                home_depot=depot_obj,
                                current_depot=depot_obj,
                                conductor_available=True,
                                status=d_status,
                                shift_hours_today=4.0 if d_status == DriverStatusChoices.ON_DUTY else 1.5,
                                max_shift_hours=9.0,
                            )
                        )

                Bus.objects.bulk_create(buses_to_create, batch_size=500)
                Driver.objects.bulk_create(drivers_to_create, batch_size=500)

            # Seed sample BusSchedules & FleetAvailability snapshots
            if not BusSchedule.objects.exists():
                sched_batch = []
                for depot_obj in Depot.objects.all():
                    sample_routes = list(Route.objects.filter(depot=depot_obj)[:6])
                    sample_buses = list(
                        Bus.objects.filter(current_depot=depot_obj, status=BusStatusChoices.OPERATING)[:6]
                    )
                    sample_drivers = list(Driver.objects.filter(current_depot=depot_obj)[:6])
                    for idx, rt in enumerate(sample_routes):
                        sched_batch.append(
                            BusSchedule(
                                schedule_code=f"SCH-{depot_obj.code}-{idx + 1:02d}",
                                route=rt,
                                bus=sample_buses[idx] if idx < len(sample_buses) else None,
                                driver=sample_drivers[idx] if idx < len(sample_drivers) else None,
                                departure_time=time(6 + idx, 30),
                                arrival_time=time(8 + idx, 0),
                                frequency_mins=rt.base_frequency_mins,
                                trips_count=rt.trips_per_bus_per_day,
                                day_type="WEEKDAY",
                                trip_status="OPERATING",
                                is_active=True,
                            )
                        )
                BusSchedule.objects.bulk_create(sched_batch)

            if not FleetAvailability.objects.filter(is_simulation=False).exists():
                for d in DEPOT_SEED:
                    depot_obj = depots_by_code[d["code"]]
                    fl = d["fleet"]
                    FleetAvailability.objects.create(
                        depot=depot_obj,
                        total_buses=sum(fl.values()),
                        operating_buses=fl["operating"],
                        min_protected_buses=max(1, int(fl["operating"] * 0.6)),
                        available_surplus_buses=fl["available"],
                        maintenance_buses=fl["maintenance"],
                        breakdown_buses=fl["breakdown"],
                        reserved_buses=fl["reserved"],
                        available_drivers=fl["available"] + 2,
                        available_conductors=fl["available"] + 2,
                        required_buses=fl["operating"],
                        shortage_buses=0,
                        is_simulation=False,
                    )

            # Seed Real-World Demonstration Events (data-driven presets, never hardcoded into solver)
            now = timezone.now()
            dasara_event, _ = Event.objects.update_or_create(
                name="Mysuru Dasara Mahotsava",
                is_simulation=False,
                defaults={
                    "event_type": EventTypeChoices.FESTIVAL,
                    "location_name": "Mysuru Palace & Central Bus Terminal",
                    "latitude": 12.3118,
                    "longitude": 76.6529,
                    "primary_depot": depots_by_code["MYS"],
                    "start_datetime": now + timedelta(hours=2),
                    "end_datetime": now + timedelta(days=3),
                    "expected_attendance": 45000,
                    "current_crowd_estimate": 2750,
                    "surge_multiplier": 1.38,
                    "priority": PriorityChoices.CRITICAL,
                    "status": "ACTIVE",
                    "destination_split_json": {
                        "Mysuru -> Bengaluru": 0.45,
                        "Mysuru -> Chamundi Hills": 0.35,
                        "Mysuru -> Nanjangud": 0.20,
                    },
                    "is_rule_based_surge_estimate": True,
                    "notes": "Major state festival surge requiring inter-depot bus reinforcement into Mysuru.",
                },
            )
            dasara_event.affected_depots.set(
                [depots_by_code["MYS"], depots_by_code["KKP"], depots_by_code["HRH"], depots_by_code["RMN"]]
            )

            rcb_event, _ = Event.objects.update_or_create(
                name="RCB T20 Match — M. Chinnaswamy Stadium",
                is_simulation=False,
                defaults={
                    "event_type": EventTypeChoices.SPORTS_MATCH,
                    "location_name": "M. Chinnaswamy Stadium, Bengaluru",
                    "latitude": 12.9788,
                    "longitude": 77.5996,
                    "primary_depot": depots_by_code["CSH"],
                    "start_datetime": now - timedelta(hours=1),
                    "end_datetime": now + timedelta(hours=2),
                    "expected_attendance": 32000,
                    "current_crowd_estimate": 3000,
                    "surge_multiplier": 1.70,
                    "priority": PriorityChoices.CRITICAL,
                    "status": "ACTIVE",
                    "destination_split_json": {
                        "Chinnaswamy Stadium -> Majestic": 0.50,
                        "Chinnaswamy Stadium -> Silk Board": 0.3333,
                        "Chinnaswamy Stadium -> Banashankari": 0.1667,
                    },
                    "is_rule_based_surge_estimate": True,
                    "notes": "Post-match dispersal wave toward Majestic, Silk Board, and Banashankari corridors.",
                },
            )
            rcb_event.affected_depots.set(
                [depots_by_code["CSH"], depots_by_code["KBS"], depots_by_code["SLK"], depots_by_code["BSK"]]
            )

            # Seed RBAC Users for all 4 roles
            demo_users = [
                ("superadmin", "Aditi", "Sharma", UserRoleChoices.SUPER_ADMIN, None, "All Karnataka"),
                ("regional_mgr", "Rajesh", "Gowda", UserRoleChoices.REGIONAL_MANAGER, None, "Ramanagara & Mysuru Division"),
                ("ramanagara_mgr", "Naveen", "Kumar", UserRoleChoices.DEPOT_MANAGER, "RMN", "Ramanagara Division"),
                ("harohalli_mgr", "Priya", "Rao", UserRoleChoices.DEPOT_MANAGER, "HRH", "Ramanagara Division"),
                ("kanakapura_mgr", "Mahesh", "Babu", UserRoleChoices.DEPOT_MANAGER, "KKP", "Ramanagara Division"),
                ("mysuru_mgr", "Suresh", "Urs", UserRoleChoices.DEPOT_MANAGER, "MYS", "Mysuru Division"),
                ("stadium_mgr", "Vikram", "Shetty", UserRoleChoices.DEPOT_MANAGER, "CSH", "Bengaluru Metro"),
                ("driver_ravi", "Ravi", "Shankar", UserRoleChoices.DRIVER, "HRH", "Ramanagara Division"),
                ("driver_kiran", "Kiran", "Naik", UserRoleChoices.DRIVER, "KKP", "Ramanagara Division"),
            ]

            for uname, fname, lname, role, d_code, reg in demo_users:
                user, created = User.objects.get_or_create(
                    username=uname,
                    defaults={
                        "first_name": fname,
                        "last_name": lname,
                        "email": f"{uname}@smarttransport.local",
                        "is_staff": role == UserRoleChoices.SUPER_ADMIN,
                        "is_superuser": role == UserRoleChoices.SUPER_ADMIN,
                        "is_active": True,
                    },
                )
                if created:
                    user.set_password(demo_password)
                    user.save()

                depot_obj = depots_by_code[d_code] if d_code else None
                profile, _ = UserProfile.objects.update_or_create(
                    user=user,
                    defaults={
                        "role": role,
                        "operator": depot_obj.operator if depot_obj else ksrtc,
                        "assigned_depot": depot_obj,
                        "managed_region": reg,
                        "phone": "+919845000100",
                    },
                )
                if role == UserRoleChoices.REGIONAL_MANAGER:
                    profile.managed_depots.set(Depot.objects.all())

                if role == UserRoleChoices.DRIVER and depot_obj:
                    drv = Driver.objects.filter(current_depot=depot_obj, user__isnull=True).first()
                    if drv:
                        drv.user = user
                        drv.full_name = f"{fname} {lname}"
                        drv.save(update_fields=["user", "full_name"])

        self.stdout.write(
            self.style.SUCCESS(
                f"Seeded {TransportOperator.objects.count()} operators, "
                f"{Depot.objects.count()} depots, "
                f"{DepotDistance.objects.count()} depot corridors, "
                f"{Route.objects.count()} routes, "
                f"{Bus.objects.filter(is_simulation=False).count()} buses, "
                f"{Driver.objects.count()} drivers, and "
                f"{UserProfile.objects.count()} RBAC accounts."
            )
        )
