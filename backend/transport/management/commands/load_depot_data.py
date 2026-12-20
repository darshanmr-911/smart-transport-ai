"""Management command to load Ramanagara & Harohalli depot datasets and seed fleet/live occupancy."""

import random
from pathlib import Path

import pandas as pd
from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from transport.models import DepotChoices, DepotFleet, LiveBusOccupancy, PassengerRecord


DATASET_FILES = [
    (
        DepotChoices.RAMANAGARA,
        "Ramanagara_Depot_Monthly_Passenger_Data_Apr2025_Oct2026.xlsx",
    ),
    (
        DepotChoices.HAROHALLI,
        "Harohalli_Depot_Monthly_Passenger_Data_Apr2025_Aug2026.xlsx",
    ),
]

DEFAULT_FLEET_CONFIG = {
    DepotChoices.RAMANAGARA: {
        "total_buses": 106,
        "operating_buses": 88,
        "available_buses": 7,
        "maintenance_buses": 5,
        "breakdown_buses": 2,
        "reserved_buses": 4,
    },
    DepotChoices.HAROHALLI: {
        "total_buses": 70,
        "operating_buses": 55,
        "available_buses": 8,
        "maintenance_buses": 3,
        "breakdown_buses": 1,
        "reserved_buses": 3,
    },
}


class Command(BaseCommand):
    help = (
        "Load Master_Data from Ramanagara and Harohalli Excel files into the database, "
        "and seed default DepotFleet and simulated LiveBusOccupancy records."
    )

    def add_arguments(self, parser):
        parser.add_argument(
            "--data-dir",
            type=str,
            default=str(settings.DATA_DIR),
            help="Path to the data directory containing the depot Excel files.",
        )

    def handle(self, *args, **options):
        data_dir = Path(options["data_dir"]).resolve()
        if not data_dir.exists():
            raise CommandError(f"Data directory does not exist: {data_dir}")

        records_to_create = []
        per_depot_counts = {}
        latest_routes_by_depot = {
            DepotChoices.RAMANAGARA: [],
            DepotChoices.HAROHALLI: [],
        }

        for depot_name, filename in DATASET_FILES:
            filepath = data_dir / filename
            if not filepath.exists():
                raise CommandError(f"Missing dataset file: {filepath}")

            df = pd.read_excel(filepath, sheet_name="Master_Data")
            df = df.fillna("")

            depot_records = []
            max_year = int(df["Year"].max())
            max_month_no = int(df[df["Year"] == max_year]["Month_No"].max())

            for row in df.to_dict(orient="records"):
                route_group = str(
                    row.get("Route_Group") or row.get("Event_Group") or ""
                ).strip()
                record = PassengerRecord(
                    depot=depot_name,
                    month=str(row["Month"]).strip(),
                    year=int(row["Year"]),
                    month_no=int(row["Month_No"]),
                    si_no=int(row["SI_NO"]),
                    scch_no=str(row["SCCH_NO"]).strip(),
                    origin=str(row["From"]).strip(),
                    destination=str(row["To"]).strip(),
                    route=str(row["Route"]).strip(),
                    service_type=str(row["Service_Type"]).strip(),
                    inter_intra=str(row["Inter_Intra"]).strip(),
                    shakthi=int(row["Shakthi"]),
                    non_shakthi=int(row["Non_Shakthi"]),
                    total=int(row["Total"]),
                    route_group=route_group,
                    festivals_events=str(row.get("Festivals_Events", "")).strip(),
                    data_type=str(row.get("Data_Type", "Actual")).strip(),
                )
                depot_records.append(record)

                if int(row["Year"]) == max_year and int(row["Month_No"]) == max_month_no:
                    latest_routes_by_depot[depot_name].append(record)

            records_to_create.extend(depot_records)
            per_depot_counts[depot_name] = len(depot_records)

        with transaction.atomic():
            PassengerRecord.objects.all().delete()
            PassengerRecord.objects.bulk_create(records_to_create, batch_size=1000)

            for depot_name, fleet_vals in DEFAULT_FLEET_CONFIG.items():
                DepotFleet.objects.update_or_create(
                    depot=depot_name,
                    defaults=fleet_vals,
                )

            LiveBusOccupancy.objects.all().delete()
            rng = random.Random(42)
            live_buses = []

            # Seed 24 representative live buses across Ramanagara (14) and Harohalli (10)
            seed_plan = [
                (DepotChoices.RAMANAGARA, "KA-42-F-", 1101, 14),
                (DepotChoices.HAROHALLI, "KA-42-F-", 2101, 10),
            ]
            for depot_name, prefix, start_num, sample_count in seed_plan:
                candidates = sorted(
                    latest_routes_by_depot[depot_name],
                    key=lambda r: r.total,
                    reverse=True,
                )
                selected = candidates[:sample_count]
                for idx, route_rec in enumerate(selected):
                    # Distribute across Normal, High, and Overloaded based on route demand rank
                    if idx < 3:
                        passengers = rng.randint(52, 64)  # Overloaded
                    elif idx < 8:
                        passengers = rng.randint(39, 50)  # High
                    else:
                        passengers = rng.randint(18, 36)  # Normal

                    bus_number = f"{prefix}{start_num + idx}"
                    live_buses.append(
                        LiveBusOccupancy(
                            bus_number=bus_number,
                            depot=depot_name,
                            scch_no=route_rec.scch_no,
                            origin=route_rec.origin,
                            destination=route_rec.destination,
                            route=route_rec.route,
                            service_type=route_rec.service_type,
                            capacity=50,
                            current_passengers=passengers,
                            status=LiveBusOccupancy.compute_status(passengers, 50),
                        )
                    )

            LiveBusOccupancy.objects.bulk_create(live_buses)

        total_loaded = sum(per_depot_counts.values())
        self.stdout.write(
            self.style.SUCCESS(
                f"Loaded {total_loaded} passenger records "
                f"(Ramanagara: {per_depot_counts[DepotChoices.RAMANAGARA]}, "
                f"Harohalli: {per_depot_counts[DepotChoices.HAROHALLI]}), "
                f"seeded {DepotFleet.objects.count()} depot fleet profiles, "
                f"and initialized {LiveBusOccupancy.objects.count()} live buses."
            )
        )
