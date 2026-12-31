"""Tests for 9-tab workbook event evidence, append-only EventReview revisions, and explainable surge plans."""
from datetime import date, timedelta
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch

from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase
from openpyxl import Workbook
from rest_framework.test import APIClient

from . import daily_registry
from .models import (
    AllocationRecommendation,
    AuditLog,
    Bus,
    BusStatusChoices,
    BusTransfer,
    Depot,
    DepotDistance,
    Driver,
    EventReview,
    Route,
    TransportOperator,
    WorkbookEvent,
)


def _make_9tab_pack():
    book = Workbook()
    ws_daily = book.active
    ws_daily.title = "1_Daily_Schedule_Data"
    ws_events = book.create_sheet("2_Event_Master")
    ws_ops = book.create_sheet("3_Special_Ops_Log")
    ws_sched = book.create_sheet("4_Schedule_Master")
    ws_fleet = book.create_sheet("5_Fleet_Master")
    ws_pos = book.create_sheet("6_Depot_Daily_Fleet")
    ws_dist = book.create_sheet("7_Depot_Distance")
    ws_ctx = book.create_sheet("8_Daily_Context")
    ws_audit = book.create_sheet("9_Data_Audit")

    for tab in (ws_daily, ws_events, ws_ops, ws_sched, ws_fleet, ws_pos, ws_dist, ws_ctx):
        for _ in range(4):
            tab.append(["meta"])
    for _ in range(3):
        ws_audit.append(["meta"])

    ws_daily.append([
        "Date", "Depot", "Schedule No", "From", "To", "Service Type",
        "Scheduled Trips", "Seats per bus", "Passengers - Shakthi (free women)",
        "Passengers - Paid (Non-Shakthi)", "Passengers - Total",
    ])
    start = date(2026, 1, 1)
    # 90 days across HRH & RMN with a clear +50% surge on Event E1 (Feb 10–11)
    for n in range(90):
        d = start + timedelta(days=n)
        in_e1 = d in (date(2026, 2, 10), date(2026, 2, 11))
        for depot, sched, orig, dest, base in [
            ("HRH", "H-1", "Harohalli", "Bengaluru", 120),
            ("RMN", "R-1", "Ramanagara", "Mysuru", 140),
        ]:
            tot = int(base * (1.5 if in_e1 and depot == "HRH" else 1.0))
            free = int(tot * 0.6)
            paid = tot - free
            ws_daily.append([d, depot, sched, orig, dest, "ORD", 2, 50, free, paid, tot])

    ws_events.append([
        "Event ID", "Event Name", "Event Type", "Event Location (town/village)",
        "District", "Start Date", "End Date", "Peak Days", "Lunar", "Attendance",
        "Depots Affected",
    ])
    # Note: daily.parse reads exact named columns including Start Date, End Date, Depots Affected
    ws_events.append([
        "E1", "Karaga & Local Jathre", "Festival", "Harohalli", "Ramanagara",
        date(2026, 2, 10), date(2026, 2, 11), "1", "Full moon", 12000, "HRH",
    ])

    ws_ops.append([
        "Date", "Event ID", "Depot", "Route", "Action", "Trips", "Buses", "Borrowed", "Lent",
    ])
    ws_ops.append([
        date(2026, 2, 10), "E1", "HRH", "Harohalli - Bengaluru (ORD)", "Extra", 3, 2, 1, 0,
    ])

    ws_sched.append(["Schedule No", "Depot", "From", "To", "Notes", "Service Type"])
    ws_sched.append(["H-1", "HRH", "Harohalli", "Bengaluru", "", "ORD"])
    ws_sched.append(["R-1", "RMN", "Ramanagara", "Mysuru", "", "ORD"])

    ws_fleet.append(["Bus", "Depot"])
    ws_fleet.append(["KA-42-F-0001", "HRH"])
    ws_fleet.append(["KA-42-F-0002", "RMN"])

    ws_pos.append(["Date", "Depot", "Total", "Op", "Maint", "Res", "Spares"])
    ws_pos.append([date(2026, 2, 10), "HRH", 10, 7, 1, 0, 2])

    ws_dist.append(["From", "To", "Km", "Cost", "Minutes"])
    ws_dist.append(["Harohalli", "Ramanagara", 26, 1000, 38])
    ws_dist.append(["Ramanagara", "Harohalli", 26, 1000, 38])

    ws_ctx.append(["Date", "Weather", "Holiday"])
    ws_ctx.append([date(2026, 2, 10), "Clear", "Y"])

    ws_audit.append(["Check", "Status", "Rows", "Notes"])
    ws_audit.append(["Daily reconciliation", "OK", 180, "Synthetic fixture"])

    out = BytesIO()
    book.save(out)
    return SimpleUploadedFile("nine_tab_fixture.xlsx", out.getvalue())


class EventEvidenceAndPlanningTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = SimpleNamespace(
            pk=1, username="superadmin", is_superuser=True, is_authenticated=True
        )
        self.client.force_authenticate(self.admin)
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        patcher = patch.object(daily_registry, "ROOT", Path(folder.name))
        patcher.start()
        self.addCleanup(patcher.stop)

        # Minimal two-depot operational network for read-only OR-Tools preview
        op = TransportOperator.objects.create(code="KSRTC", name="KSRTC")
        self.hrh = Depot.objects.create(
            code="HRH", name="Harohalli", operator=op,
            latitude=12.6819, longitude=77.4363, min_reserve_buses=1,
        )
        self.rmn = Depot.objects.create(
            code="RMN", name="Ramanagara", operator=op,
            latitude=12.7150, longitude=77.2813, min_reserve_buses=1,
        )
        DepotDistance.objects.create(
            source_depot=self.rmn, destination_depot=self.hrh,
            distance_km=26.0, estimated_travel_mins=38, is_authorized_corridor=True,
        )
        DepotDistance.objects.create(
            source_depot=self.hrh, destination_depot=self.rmn,
            distance_km=26.0, estimated_travel_mins=38, is_authorized_corridor=True,
        )
        Route.objects.create(
            depot=self.hrh, code="H-1", name="Harohalli -> Bengaluru",
            operator=op, origin="Harohalli", destination="Bengaluru",
            min_buses_required=1, scheduled_buses=2,
        )
        Route.objects.create(
            depot=self.rmn, code="R-1", name="Ramanagara -> Mysuru",
            operator=op, origin="Ramanagara", destination="Mysuru",
            min_buses_required=1, scheduled_buses=2,
        )
        for i in range(3):
            Bus.objects.create(
                registration_number=f"KA-42-RMN-{i}", operator=op,
                original_depot=self.rmn, current_depot=self.rmn,
                status=BusStatusChoices.AVAILABLE if i > 0 else BusStatusChoices.OPERATING,
            )
            Driver.objects.create(
                employee_id=f"DRV-R-{i}", full_name=f"R {i}", license_number=f"LR{i}",
                home_depot=self.rmn, current_depot=self.rmn,
            )
        Bus.objects.create(
            registration_number="KA-42-HRH-0", operator=op,
            original_depot=self.hrh, current_depot=self.hrh,
            status=BusStatusChoices.OPERATING,
        )
        Driver.objects.create(
            employee_id="DRV-H-0", full_name="H 0", license_number="LH0",
            home_depot=self.hrh, current_depot=self.hrh,
        )

    def _post(self, action, **kwargs):
        return self.client.post("/api/daily/", {"action": action, **kwargs})

    def test_nine_tab_evidence_reviews_surge_plan_and_reports(self):
        # 1. Ingest 9-tab workbook and verify WorkbookEvent evidence & zero auxiliary sum leakage
        imp_res = self._post("upload", file=_make_9tab_pack())
        self.assertEqual(imp_res.status_code, 201, imp_res.content)
        info = imp_res.json()
        self.assertEqual(info["rows"], 180)
        self.assertEqual(info["coverage"]["matched_operations"], 1)
        self.assertEqual(info["coverage"]["distance_links"], 2)
        self.assertEqual(WorkbookEvent.objects.filter(dataset=info["dataset"]).count(), 1)
        ev_row = WorkbookEvent.objects.get(dataset=info["dataset"])
        det = ev_row.evidence["details"][0]
        self.assertEqual(det["depot"], "HRH")
        self.assertEqual(det["min_spares"], 2)
        self.assertEqual(det["transfer_minutes"], 38)
        self.assertEqual(det["holiday_days"], 1)
        self.assertAlmostEqual(det["percent"], 50.0, places=1)
        self.assertEqual(det["operations"][0]["matching_schedules"], ["H-1"])
        # Auxiliary tables never inflate daily passenger totals
        self.assertEqual(info["depots"]["HRH"]["sum"], 90 * 120 + 2 * 60)

        # 2. Train 4 models (Mean, Weekday, Ridge, Forest) + non-event counterfactual
        trained = self._post("train", dataset=info["dataset"])
        self.assertEqual(trained.status_code, 200, trained.content)
        model_info = trained.json()
        self.assertEqual(set(model_info["validation"].keys()), {"Mean", "Weekday", "Ridge", "Forest"})
        self.assertEqual(set(model_info["test_candidates"].keys()), {"Mean", "Weekday", "Ridge", "Forest"})
        self.assertGreater(model_info["normal_rows"], 0)

        # 3. Append-only EventReview verification & validation guards
        series_id = ev_row.series
        # Invalid URL rejected
        bad_url = self._post(
            "review_event",
            series=series_id, year=2027, verification="Confirmed",
            start="2027-02-10", end="2027-02-11",
            source="District Gazette", url="javascript:alert(1)",
        )
        self.assertEqual(bad_url.status_code, 400)
        # Reversed dates rejected
        bad_dates = self._post(
            "review_event",
            series=series_id, year=2027, verification="Confirmed",
            start="2027-02-12", end="2027-02-10",
            source="District Gazette", url="https://example.gov.in/2027",
        )
        self.assertEqual(bad_dates.status_code, 400)

        # Non-admin blocked from review_event
        self.admin.is_superuser = False
        self.admin.profile = SimpleNamespace(role="DEPOT_MANAGER")
        self.assertEqual(
            self._post(
                "review_event", series=series_id, year=2027, verification="Confirmed",
                start="2027-02-10", end="2027-02-11",
                source="Gazette", url="https://example.gov.in/g1",
            ).status_code,
            403,
        )
        self.admin.is_superuser = True

        r1 = self._post(
            "review_event", series=series_id, year=2027, verification="Tentative",
            start="2027-02-09", end="2027-02-10",
            source="Temple Trust Notice", url="https://example.gov.in/tentative",
        )
        r2 = self._post(
            "review_event", series=series_id, year=2027, verification="Confirmed",
            start="2027-02-10", end="2027-02-11",
            source="Official District Order", url="https://example.gov.in/confirmed",
        )
        self.assertEqual(r1.status_code, 201, r1.content)
        self.assertEqual(r2.status_code, 201, r2.content)
        self.assertEqual(r1.json()["revision"], 1)
        self.assertEqual(r2.json()["revision"], 2)
        self.assertEqual(EventReview.objects.filter(series=series_id, year=2027).count(), 2)
        self.assertEqual(AuditLog.objects.filter(action="EVENT_CALENDAR_REVIEWED").count(), 2)

        # 4. Explainable read-only event surge plan (writes zero operational transfer/rec rows)
        before_trf = BusTransfer.objects.count()
        before_rec = AllocationRecommendation.objects.count()
        plan_res = self._post(
            "event_plan",
            series=series_id,
            depot="HRH",
            start="2027-02-10",
            end="2027-02-11",
            minutes=840,
            duration=90,
            turnaround=10,
            lead=60,
        )
        self.assertEqual(plan_res.status_code, 200, plan_res.content)
        plan = plan_res.json()
        self.assertTrue(plan["read_only"])
        self.assertIn("Non-event planning model", plan["counterfactual_model"])
        self.assertAlmostEqual(plan["historical_change_pct"], 50.0, places=1)
        self.assertEqual(plan["baseline_daily_passengers"], 120)
        self.assertEqual(plan["scenario_daily_passengers"], 180)
        self.assertEqual(plan["capacity_summary"]["unserved"], 80)
        self.assertEqual(plan["capacity_summary"]["additional_trips"], 2)
        self.assertEqual(plan["latest_review"]["verification"], "Confirmed")
        self.assertEqual(plan["latest_review"]["revision"], 2)
        self.assertEqual(BusTransfer.objects.count(), before_trf)
        self.assertEqual(AllocationRecommendation.objects.count(), before_rec)

        # 5. Enhanced reports: training includes Ridge, events includes verification, event_evidence exports PDF & XLSX
        tr_preview = self.client.get("/api/daily/", {"report": "training"}).json()
        model_names = {r[0] for r in tr_preview["rows"]}
        self.assertEqual(model_names, {"Mean", "Weekday", "Ridge", "Forest"})
        # 4 validation rows + 4 held-out test rows
        self.assertEqual(len(tr_preview["rows"]), 8)

        ev_report = self.client.get("/api/daily/", {"report": "events"}).json()
        self.assertIn("2027 Verification", ev_report["headers"])
        self.assertIn("Confirmed", ev_report["rows"][0][-1])

        for kind in ("training", "events", "event_evidence"):
            for fmt, magic in [("pdf", b"%PDF"), ("xlsx", b"PK")]:
                resp = self.client.get("/api/daily/", {"report": kind, "export": fmt})
                self.assertEqual(resp.status_code, 200)
                self.assertTrue(resp.content.startswith(magic))
