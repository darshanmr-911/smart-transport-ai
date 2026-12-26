"""Comprehensive tests for Google OR-Tools dynamic bus allocation & automatic reallocation engine.

Covers:
- Scenario 1: Mysuru Dasara (10 surplus Kanakapura + 5 surplus Harohalli -> 15 shortage Mysuru + post-event return).
- Scenario 2: RCB Cricket Match at M. Chinnaswamy Stadium (3,000 pax -> 60 required, 35 existing, 25 extra split across Majestic 30 / Silk Board 20 / Banashankari 10 + post-crowd reallocation).
- Scenario 3: Unexpected crowd increase at any registered station/location.
- Minimum route service protection, crew/maintenance constraints, insufficient fleet reporting, duplicate bus assignment prevention, cooldown/duration guards, multi-event priority contention, and Fixed vs Dynamic benchmark.
"""

from datetime import timedelta
from io import StringIO

from django.core.management import call_command
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from django.db import connections
from django.test import TestCase, TransactionTestCase, skipUnlessDBFeature
from django.utils import timezone

from machine_learning.optimization_engine import (
    DemandNode,
    SupplyNode,
    benchmark_fixed_vs_dynamic_allocation,
    build_live_depot_supply_node,
    evaluate_post_peak_reallocation,
    materialize_allocation_plan,
    solve_fleet_allocation_ortools,
)
from .models import (
    Depot,
    PriorityChoices,
    TransferLifecycleChoices,
)


class DynamicBusOptimizationTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())
        call_command("seed_transport_network", stdout=StringIO())

    def test_scenario_1_mysuru_dasara_allocation_and_post_event_return_or_reallocation(self):
        kkp = Depot.objects.get(code="KKP")
        hrh = Depot.objects.get(code="HRH")
        mys = Depot.objects.get(code="MYS")
        rmn = Depot.objects.get(code="RMN")

        # Kanakapura: 30 buses, requires 20 -> 10 surplus
        # Harohalli: 20 buses, requires 15 -> 5 surplus
        # Mysuru: 40 buses, requires 55 -> 15 shortage (2,750 pax @ 50 cap)
        supplies = [
            SupplyNode(
                depot_id=kkp.id,
                depot_name=kkp.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=kkp.latitude,
                longitude=kkp.longitude,
                total_serviceable_buses=30,
                required_buses=20,
                min_protected_buses=20,
                available_drivers=15,
                available_conductors=15,
            ),
            SupplyNode(
                depot_id=hrh.id,
                depot_name=hrh.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=hrh.latitude,
                longitude=hrh.longitude,
                total_serviceable_buses=20,
                required_buses=15,
                min_protected_buses=15,
                available_drivers=10,
                available_conductors=10,
            ),
        ]
        demands = [
            DemandNode(
                key="mysuru-dasara",
                depot_id=mys.id,
                depot_name=mys.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=mys.latitude,
                longitude=mys.longitude,
                predicted_passengers=2750,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=40,
                priority=PriorityChoices.CRITICAL,
                destination_label="Mysuru Dasara Terminal",
                explicit_required_buses=55,
            )
        ]

        plan = solve_fleet_allocation_ortools(supplies, demands)
        self.assertEqual(plan["status"], "OPTIMAL")
        self.assertEqual(plan["total_surplus_buses"], 15)
        self.assertEqual(plan["total_shortage_buses"], 15)
        self.assertEqual(plan["total_allocated_buses"], 15)
        self.assertEqual(plan["total_remaining_shortage"], 0)

        by_source = {a["source_depot_name"]: a["allocated_buses"] for a in plan["allocations"]}
        self.assertEqual(by_source["Kanakapura"], 10)
        self.assertEqual(by_source["Harohalli"], 5)

        # Materialize transfers, simulate approval -> active deployment, then post-Dasara demand drop!
        transfers = materialize_allocation_plan(plan)
        self.assertEqual(len(transfers), 2)

        # Verify zero duplicate physical bus assignments across both transfers
        assigned_ids_0 = set(transfers[0].assigned_buses.values_list("id", flat=True))
        assigned_ids_1 = set(transfers[1].assigned_buses.values_list("id", flat=True))
        self.assertEqual(len(assigned_ids_0 & assigned_ids_1), 0)

        for trf in transfers:
            trf.lifecycle_status = TransferLifecycleChoices.ACTIVE
            trf.activated_at = timezone.now() - timedelta(hours=4)
            trf.save()

        # Case A: Post-Dasara demand drops in Mysuru (from 2,750 to 1,600 pax -> 32 buses needed < 40 own buses)
        # with no secondary shortage -> recommends returning all 15 buses to Kanakapura (10) & Harohalli (5)!
        return_eval = evaluate_post_peak_reallocation(
            current_demand_by_depot={mys.id: 1600},
            materialize=False,
        )
        self.assertEqual(return_eval["recommendations_count"], 2)
        self.assertTrue(
            all(d["action_mode"] == "RETURN_TO_ORIGINAL_DEPOT" for d in return_eval["decisions"])
        )
        self.assertEqual(sum(d["buses_to_move"] for d in return_eval["decisions"]), 15)

        # Case B: Post-Dasara demand drops in Mysuru while Ramanagara experiences an active festival surge (shortage 8)
        # -> recommends reallocating buses directly to Ramanagara!
        secondary = [
            DemandNode(
                key="rmn-surge",
                depot_id=rmn.id,
                depot_name=rmn.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=rmn.latitude,
                longitude=rmn.longitude,
                predicted_passengers=2400,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=40,
                priority=PriorityChoices.HIGH,
                destination_label="Ramanagara Karaga Surge",
            )
        ]
        realloc_eval = evaluate_post_peak_reallocation(
            current_demand_by_depot={mys.id: 1600},
            secondary_shortages=secondary,
            materialize=True,
        )
        modes = {d["action_mode"] for d in realloc_eval["decisions"]}
        self.assertIn("REALLOCATE_TO_HIGH_DEMAND", modes)

    def test_scenario_2_rcb_chinnaswamy_stadium_destination_allocation_and_benchmark(self):
        csh = Depot.objects.get(code="CSH")
        kbs = Depot.objects.get(code="KBS")
        slk = Depot.objects.get(code="SLK")
        bsk = Depot.objects.get(code="BSK")

        # 3,000 predicted passengers, capacity 50 -> 60 required buses total, 35 existing -> 25 extra buses needed:
        # Stadium -> Majestic: 30 required (18 existing -> 12 shortage)
        # Stadium -> Silk Board: 20 required (11 existing -> 9 shortage)
        # Stadium -> Banashankari: 10 required (6 existing -> 4 shortage)
        demands = [
            DemandNode(
                key="csh-majestic",
                depot_id=csh.id,
                depot_name=csh.name,
                operator_code="BMTC",
                allow_inter_operator=True,
                latitude=csh.latitude,
                longitude=csh.longitude,
                predicted_passengers=1500,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=18,
                priority=PriorityChoices.CRITICAL,
                destination_label="Stadium to Majestic",
                explicit_required_buses=30,
            ),
            DemandNode(
                key="csh-silkboard",
                depot_id=csh.id,
                depot_name=csh.name,
                operator_code="BMTC",
                allow_inter_operator=True,
                latitude=csh.latitude,
                longitude=csh.longitude,
                predicted_passengers=1000,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=11,
                priority=PriorityChoices.CRITICAL,
                destination_label="Stadium to Silk Board",
                explicit_required_buses=20,
            ),
            DemandNode(
                key="csh-banashankari",
                depot_id=csh.id,
                depot_name=csh.name,
                operator_code="BMTC",
                allow_inter_operator=True,
                latitude=csh.latitude,
                longitude=csh.longitude,
                predicted_passengers=500,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=6,
                priority=PriorityChoices.HIGH,
                destination_label="Stadium to Banashankari",
                explicit_required_buses=10,
            ),
        ]

        supplies = [
            SupplyNode(
                depot_id=kbs.id,
                depot_name=kbs.name,
                operator_code="BMTC",
                allow_inter_operator=True,
                latitude=kbs.latitude,
                longitude=kbs.longitude,
                total_serviceable_buses=48,
                required_buses=36,
                min_protected_buses=36,
                available_drivers=15,
                available_conductors=15,
            ),
            SupplyNode(
                depot_id=slk.id,
                depot_name=slk.name,
                operator_code="BMTC",
                allow_inter_operator=True,
                latitude=slk.latitude,
                longitude=slk.longitude,
                total_serviceable_buses=32,
                required_buses=23,
                min_protected_buses=23,
                available_drivers=12,
                available_conductors=12,
            ),
            SupplyNode(
                depot_id=bsk.id,
                depot_name=bsk.name,
                operator_code="BMTC",
                allow_inter_operator=True,
                latitude=bsk.latitude,
                longitude=bsk.longitude,
                total_serviceable_buses=30,
                required_buses=22,
                min_protected_buses=22,
                available_drivers=10,
                available_conductors=10,
            ),
        ]

        benchmark = benchmark_fixed_vs_dynamic_allocation(supplies, demands)
        plan = benchmark["plan"]

        self.assertEqual(plan["total_shortage_buses"], 25)
        self.assertEqual(plan["total_allocated_buses"], 25)
        self.assertEqual(plan["total_remaining_shortage"], 0)
        self.assertEqual(benchmark["fixed_allocation"]["passengers_served_within_capacity"], 1750)
        self.assertEqual(
            benchmark["dynamic_ortools_allocation"]["passengers_served_within_capacity"], 3000
        )
        self.assertEqual(benchmark["dynamic_ortools_allocation"]["demand_coverage_pct"], 100.0)
        self.assertGreater(benchmark["improvement"]["coverage_gain_pct_points"], 40.0)

    def test_minimum_service_protection_insufficient_fleet_and_multi_event_priority(self):
        cpt = Depot.objects.get(code="CPT")
        mgd = Depot.objects.get(code="MGD")
        rmn = Depot.objects.get(code="RMN")

        # Channapatna has 25 buses, min_protected_buses=22 -> can ONLY release 3 buses (never starves own routes!)
        supplies = [
            SupplyNode(
                depot_id=cpt.id,
                depot_name=cpt.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=cpt.latitude,
                longitude=cpt.longitude,
                total_serviceable_buses=25,
                required_buses=20,
                min_protected_buses=22,
                available_drivers=10,
                available_conductors=10,
            )
        ]
        # Two simultaneous surges competing for only 3 releasable buses:
        # 1) Critical Railway Station surge needing 5 buses
        # 2) Low-priority market route needing 4 buses
        demands = [
            DemandNode(
                key="railway-emergency",
                depot_id=rmn.id,
                depot_name=rmn.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=rmn.latitude,
                longitude=rmn.longitude,
                predicted_passengers=750,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=10,
                priority=PriorityChoices.CRITICAL,
                destination_label="Ramanagara Railway Station Unexpected Surge",
            ),
            DemandNode(
                key="magadi-low",
                depot_id=mgd.id,
                depot_name=mgd.name,
                operator_code="KSRTC",
                allow_inter_operator=True,
                latitude=mgd.latitude,
                longitude=mgd.longitude,
                predicted_passengers=600,
                bus_capacity=50,
                trips_per_bus=1,
                existing_buses=8,
                priority=PriorityChoices.LOW,
                destination_label="Magadi Regular Route",
            ),
        ]

        plan = solve_fleet_allocation_ortools(supplies, demands)
        self.assertEqual(plan["status"], "PARTIAL_COVERAGE_SHORTAGE_REMAINING")
        # Minimum service protected: only 3 buses released (25 - 22 = 3)
        self.assertEqual(plan["total_allocated_buses"], 3)
        # All 3 buses prioritized to the CRITICAL railway station surge!
        self.assertEqual(len(plan["allocations"]), 1)
        self.assertEqual(
            plan["allocations"][0]["destination_label"],
            "Ramanagara Railway Station Unexpected Surge",
        )
        self.assertEqual(plan["allocations"][0]["allocated_buses"], 3)
        # Remaining shortage reported with concrete alternative actions
        self.assertEqual(plan["total_remaining_shortage"], 6)
        self.assertEqual(len(plan["unmet_demands"]), 2)
        self.assertIn("Short-turn", plan["unmet_demands"][0]["recommended_alternative_actions"])

    def test_cooldown_and_minimum_duration_guards_prevent_thrashing(self):
        kkp = Depot.objects.get(code="KKP")
        hrh = Depot.objects.get(code="HRH")
        s_node = build_live_depot_supply_node(kkp, required_buses_override=20)
        d_node = DemandNode(
            key="hrh-test",
            depot_id=hrh.id,
            depot_name=hrh.name,
            operator_code="KSRTC",
            allow_inter_operator=True,
            latitude=hrh.latitude,
            longitude=hrh.longitude,
            predicted_passengers=1000,
            bus_capacity=50,
            trips_per_bus=1,
            existing_buses=16,
            priority=PriorityChoices.HIGH,
        )
        plan = solve_fleet_allocation_ortools([s_node], [d_node])
        transfers = materialize_allocation_plan(plan)
        trf = transfers[0]
        trf.lifecycle_status = TransferLifecycleChoices.ACTIVE
        trf.activated_at = timezone.now() - timedelta(minutes=10)  # < 90 min minimum assignment!
        trf.save()

        guarded = evaluate_post_peak_reallocation(current_demand_by_depot={hrh.id: 300})
        self.assertEqual(guarded["recommendations_count"], 0)
        self.assertEqual(guarded["skipped_by_guards"][0]["guard"], "MIN_ASSIGNMENT_DURATION")

@skipUnlessDBFeature("has_select_for_update")
class ConcurrentReservations(TransactionTestCase):
    def test_two_allocators_cannot_reserve_the_same_bus(self):
        call_command("load_depot_data", stdout=StringIO())
        call_command("seed_transport_network", stdout=StringIO())
        kkp = Depot.objects.get(code="KKP")
        hrh = Depot.objects.get(code="HRH")
        s_node = build_live_depot_supply_node(kkp, required_buses_override=20)
        d_node = DemandNode(
            key="hrh-test",
            depot_id=hrh.id,
            depot_name=hrh.name,
            operator_code="KSRTC",
            allow_inter_operator=True,
            latitude=hrh.latitude,
            longitude=hrh.longitude,
            predicted_passengers=1000,
            bus_capacity=50,
            trips_per_bus=1,
            existing_buses=16,
            priority=PriorityChoices.HIGH,
        )
        plan = solve_fleet_allocation_ortools([s_node], [d_node])
        barrier = Barrier(2)

        def reserve():
            try:
                barrier.wait(timeout=10)
                transfers = materialize_allocation_plan(plan)
                return {bus.pk for transfer in transfers for bus in transfer.assigned_buses.all()}
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            first, second = [future.result() for future in [pool.submit(reserve), pool.submit(reserve)]]
        self.assertTrue(first or second)
        self.assertFalse(first & second)
