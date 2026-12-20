"""Tests for Smart Transport AI models, ingestion, and ML prediction engine."""

from io import StringIO

from django.core.management import call_command
from django.test import TestCase

from .ml_engine import (
    get_automatic_alerts,
    get_bus_allocation_recommendations,
    get_events_festival_predictions,
    get_monthly_calendar,
    get_route_predictions,
)
from .models import DepotChoices, DepotFleet, LiveBusOccupancy, PassengerRecord


class DataIngestionTests(TestCase):
    def test_load_depot_data_command(self):
        out = StringIO()
        call_command("load_depot_data", stdout=out)

        self.assertEqual(PassengerRecord.objects.count(), 2607)
        self.assertEqual(
            PassengerRecord.objects.filter(depot=DepotChoices.RAMANAGARA).count(),
            1672,
        )
        self.assertEqual(
            PassengerRecord.objects.filter(depot=DepotChoices.HAROHALLI).count(),
            935,
        )
        self.assertEqual(DepotFleet.objects.count(), 2)
        self.assertEqual(LiveBusOccupancy.objects.count(), 24)
        self.assertTrue(LiveBusOccupancy.objects.filter(status="Overloaded").exists())
        self.assertTrue(LiveBusOccupancy.objects.filter(status="High").exists())
        self.assertTrue(LiveBusOccupancy.objects.filter(status="Normal").exists())


class MLEngineTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())

    def test_monthly_calendar_and_unseen_future_months(self):
        cal_normal = get_monthly_calendar(year=2026, selected_month=12, depot="All", weather="Normal")
        self.assertEqual(len(cal_normal["months"]), 12)
        dec_detail = cal_normal["selected_month_detail"]
        self.assertEqual(dec_detail["month_no"], 12)
        self.assertGreater(dec_detail["total"], 1000000)
        self.assertEqual(dec_detail["source"], "AI Predicted")
        self.assertEqual(len(dec_detail["daily_breakdown"]), 31)

        cal_rain = get_monthly_calendar(year=2026, selected_month=12, depot="All", weather="Heavy Rain")
        self.assertGreater(
            cal_rain["selected_month_detail"]["total"],
            cal_normal["selected_month_detail"]["total"],
        )

    def test_events_routes_allocations_and_alerts(self):
        events = get_events_festival_predictions(depot="All", weather="Bad Weather")
        self.assertGreaterEqual(events["total_events"], 9)
        self.assertTrue(any("Dasara" in e["name"] for e in events["events"]))
        self.assertTrue(any("Maramma" in e["name"] for e in events["events"]))

        routes = get_route_predictions(depot="Ramanagara", service_type="Express", weather="Normal")
        self.assertGreater(routes["count"], 0)
        self.assertTrue(all(r["depot"] == "Ramanagara" for r in routes["routes"]))
        self.assertTrue(all(r["service_type"] == "Express" for r in routes["routes"]))

        alloc = get_bus_allocation_recommendations(depot="All", weather="Heavy Rain", year=2026, month_no=10)
        self.assertGreater(len(alloc["route_recommendations"]), 0)
        self.assertGreater(len(alloc["inter_depot_transfers"]), 0)

        alerts = get_automatic_alerts(depot="All", weather="Bad Weather", year=2026, month_no=10)
        self.assertGreater(alerts["total_alerts"], 3)
        alert_types = {a["type"] for a in alerts["alerts"]}
        self.assertIn("WEATHER_DELAY", alert_types)
        self.assertIn("ROUTE_OVERCROWDED", alert_types)
        self.assertIn("FESTIVAL_APPROACHING", alert_types)
