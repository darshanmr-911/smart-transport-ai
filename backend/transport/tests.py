"""Tests for Smart Transport AI models, ingestion, ML engine, and REST API endpoints."""

from io import StringIO

from django.core.management import call_command
from django.test import TestCase
from rest_framework.test import APIClient

from machine_learning.ml_engine import (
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


class RestAPIEndpointTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())

    def setUp(self):
        self.client = APIClient()

    def test_all_core_api_endpoints(self):
        res_health = self.client.get("/api/health/")
        self.assertEqual(res_health.status_code, 200)

        res_dash = self.client.get("/api/dashboard/?depot=All&weather=Heavy%20Rain&year=2026&month=10")
        self.assertEqual(res_dash.status_code, 200)
        self.assertIn("kpis", res_dash.json())
        self.assertEqual(res_dash.json()["weather"]["condition"], "Heavy Rain")

        res_cal = self.client.get("/api/calendar/?depot=Ramanagara&year=2026&month=10")
        self.assertEqual(res_cal.status_code, 200)
        self.assertEqual(len(res_cal.json()["months"]), 12)

        res_evt = self.client.get("/api/events/?depot=Harohalli&weather=Normal")
        self.assertEqual(res_evt.status_code, 200)
        self.assertGreater(res_evt.json()["total_events"], 0)

        res_routes = self.client.get("/api/routes/?depot=Ramanagara&service_type=Ordinary&search=BENGALURU")
        self.assertEqual(res_routes.status_code, 200)
        self.assertIn("routes", res_routes.json())

        res_fleet = self.client.get("/api/fleet/?depot=All&weather=Extreme%20Heat")
        self.assertEqual(res_fleet.status_code, 200)
        self.assertEqual(len(res_fleet.json()["depots"]), 2)

        from django.contrib.auth.models import User

        self.assertEqual(self.client.patch("/api/fleet/Ramanagara/", {}, format="json").status_code, 401)
        self.assertEqual(self.client.post("/api/occupancy/simulate/", {}, format="json").status_code, 401)
        self.client.force_authenticate(User.objects.create_superuser(username="fleet-test"))
        res_patch = self.client.patch(
            "/api/fleet/Ramanagara/",
            {"available_buses": 9},
            format="json",
        )
        self.assertEqual(res_patch.status_code, 200)
        self.assertEqual(res_patch.json()["available_buses"], 9)

        res_rec = self.client.get("/api/recommendations/?depot=All&weather=Bad%20Weather")
        self.assertEqual(res_rec.status_code, 200)
        self.assertGreater(len(res_rec.json()["inter_depot_transfers"]), 0)

        res_occ = self.client.get("/api/occupancy/?depot=All")
        self.assertEqual(res_occ.status_code, 200)
        self.assertEqual(res_occ.json()["summary"]["total_tracked_buses"], 24)

        res_sim = self.client.post(
            "/api/occupancy/simulate/",
            {"depot": "All", "weather": "Heavy Rain"},
            format="json",
        )
        self.assertEqual(res_sim.status_code, 200)
        self.assertTrue(res_sim.json()["simulated"])

        res_alerts = self.client.get("/api/alerts/?depot=All&weather=Bad%20Weather")
        self.assertEqual(res_alerts.status_code, 200)
        self.assertGreater(res_alerts.json()["total_alerts"], 0)

    def test_pdf_and_excel_exports_for_all_report_types(self):
        report_types = ["monthly", "yearly", "peak_day", "route_wise", "bus_utilization"]

        res_preview = self.client.get("/api/reports/?report_type=monthly&depot=All")
        self.assertEqual(res_preview.status_code, 200)
        self.assertEqual(len(res_preview.json()["available_reports"]), 5)

        for rtype in report_types:
            pdf_res = self.client.get(
                f"/api/reports/export/?report_type={rtype}&format=pdf&depot=All&year=2026&month=10"
            )
            self.assertEqual(pdf_res.status_code, 200)
            self.assertEqual(pdf_res["Content-Type"], "application/pdf")
            self.assertTrue(pdf_res.content.startswith(b"%PDF"))

            xls_res = self.client.get(
                f"/api/reports/export/?report_type={rtype}&format=excel&depot=Ramanagara&year=2026&month=10"
            )
            self.assertEqual(xls_res.status_code, 200)
            self.assertIn("spreadsheetml", xls_res["Content-Type"])
            self.assertTrue(xls_res.content.startswith(b"PK"))

