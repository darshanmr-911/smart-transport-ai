"""Comprehensive tests for the 2027 Event-Based Real-Time Intelligence module."""

from datetime import date, timedelta
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase
from django.utils import timezone
from openpyxl import Workbook
from rest_framework.test import APIClient

from . import daily_registry
from .event_intelligence import (
    ESTIMATED_DISCLAIMER,
    INSUFFICIENT_EVENT_DATA_MESSAGE,
    LIVE_KSRTC_UNAVAILABLE_MESSAGE,
    _safe_capacity_metrics,
    classify_chronological_status,
    get_feed_status,
    sync_external_event_sources,
)
from .models import (
    AuditLog,
    Bus,
    BusStatusChoices,
    Depot,
    DepotDistance,
    Driver,
    EventFeedSyncLog,
    ManagedCalendarEvent,
    Route,
    TransportOperator,
    WorkbookEvent,
)
from .tasks import sync_external_event_feed_task


def _make_two_year_event_pack():
    """Creates a synthetic workbook with Fixed-Date, Lunar/Changing-Date, and Single-Year events."""
    book = Workbook()
    ws_daily = book.active
    ws_daily.title = "1_Daily_Schedule_Data"
    ws_events = book.create_sheet("2_Event_Master")
    for tab in (ws_daily, ws_events):
        for _ in range(4):
            tab.append(["meta"])

    ws_daily.append([
        "Date", "Depot", "Schedule No", "From", "To", "Service Type",
        "Scheduled Trips", "Seats per bus", "Passengers - Shakthi (free women)",
        "Passengers - Paid (Non-Shakthi)", "Passengers - Total",
    ])
    start = date(2026, 1, 1)
    for n in range(90):
        d = start + timedelta(days=n)
        surge = 1.4 if d in (date(2026, 2, 10), date(2026, 2, 11)) else 1.0
        for depot, sched, orig, dest, base in [
            ("HRH", "H-1", "Harohalli", "Bengaluru", 100),
            ("RMN", "R-1", "Ramanagara", "Mysuru", 120),
        ]:
            tot = int(base * (surge if depot == "HRH" else 1.0))
            free = int(tot * 0.6)
            ws_daily.append([d, depot, sched, orig, dest, "ORD", 2, 50, free, tot - free, tot])

    ws_events.append([
        "Event ID", "Event Name", "Event Type", "Event Location (town/village)",
        "District", "Start Date", "End Date", "Peak Days",
        "Date set by lunar calendar? (Y/N)", "Expected Attendance (people/day)",
        "Attendance Source", "Direction", "Dist RMN", "Dist HRH",
        "Depots Affected", "Special buses", "Same last year", "Duration", "Remarks",
    ])
    # 1. Fixed-date recurring (Jan 14–15 in 2025 & 2026, lunar=N)
    ws_events.append([
        "E-FIX-25", "Republic Transit Fair", "Government/Political", "Statewide", "RMN",
        date(2025, 1, 14), date(2025, 1, 15), "", "N", 20000, "Est", "", 0, 0, "RMN,HRH", "N", "Y", 2, "",
    ])
    ws_events.append([
        "E-FIX-26", "Republic Transit Fair", "Government/Political", "Statewide", "RMN",
        date(2026, 1, 14), date(2026, 1, 15), "", "N", 22000, "Est", "", 0, 0, "RMN,HRH", "N", "Y", 2, "",
    ])
    # 2. Lunar / changing-date recurring (2025: Feb 20–21, 2026: Feb 10–11, shift=-10d, lunar=Y)
    ws_events.append([
        "E-LUN-25", "Temple Karaga Jathre", "Jathre/Local fair", "Harohalli", "RMN",
        date(2025, 2, 20), date(2025, 2, 21), "", "Y", 30000, "Est", "", 26, 0, "HRH", "Y", "Y", 2, "",
    ])
    ws_events.append([
        "E-LUN-26", "Temple Karaga Jathre", "Jathre/Local fair", "Harohalli", "RMN",
        date(2026, 2, 10), date(2026, 2, 11), "", "Y", 32000, "Est", "", 26, 0, "HRH", "Y", "Y", 2, "",
    ])
    # 3. Single-year event -> Awaiting Announcement
    ws_events.append([
        "E-ONE-26", "One-Off Special Event", "Cultural", "Ramanagara", "RMN",
        date(2026, 3, 5), date(2026, 3, 5), "", "Y", 10000, "Est", "", 0, 26, "RMN", "N", "N", 1, "",
    ])
    out = BytesIO()
    book.save(out)
    return SimpleUploadedFile("two_year_events.xlsx", out.getvalue())


class EventIntelligenceTests(TestCase):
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

        op = TransportOperator.objects.create(code="KSRTC", name="KSRTC")
        hrh = Depot.objects.create(code="HRH", name="Harohalli", operator=op, latitude=12.68, longitude=77.43, min_reserve_buses=1)
        rmn = Depot.objects.create(code="RMN", name="Ramanagara", operator=op, latitude=12.71, longitude=77.28, min_reserve_buses=1)
        DepotDistance.objects.create(source_depot=rmn, destination_depot=hrh, distance_km=26, estimated_travel_mins=38, is_authorized_corridor=True)
        DepotDistance.objects.create(source_depot=hrh, destination_depot=rmn, distance_km=26, estimated_travel_mins=38, is_authorized_corridor=True)
        Route.objects.create(depot=hrh, code="H-1", name="Harohalli -> Bengaluru", operator=op, origin="Harohalli", destination="Bengaluru", min_buses_required=1, scheduled_buses=2)
        Route.objects.create(depot=rmn, code="R-1", name="Ramanagara -> Mysuru", operator=op, origin="Ramanagara", destination="Mysuru", min_buses_required=1, scheduled_buses=2)
        Bus.objects.create(registration_number="KA-42-1", operator=op, original_depot=rmn, current_depot=rmn, status=BusStatusChoices.AVAILABLE)
        Driver.objects.create(employee_id="D-1", full_name="D1", license_number="L1", home_depot=rmn, current_depot=rmn)

        info = self.client.post("/api/daily/", {"action": "upload", "file": _make_two_year_event_pack()}).json()
        self.dataset_id = info["dataset"]
        self.client.post("/api/daily/", {"action": "train", "dataset": self.dataset_id})

    def test_chronological_classification_and_year_transition(self):
        today = date(2026, 12, 30)
        self.assertEqual(classify_chronological_status(date(2027, 1, 14), date(2027, 1, 15), today), ("Upcoming", 15))
        self.assertEqual(classify_chronological_status(date(2026, 12, 29), date(2026, 12, 31), today), ("Ongoing", 0))
        self.assertEqual(classify_chronological_status(date(2026, 12, 1), date(2026, 12, 5), today), ("Past", None))

    def test_recurrence_estimation_and_calendar_categories_and_duplicates(self):
        # Repeated import must preserve immutable WorkbookEvent count (no duplicates)
        before_count = WorkbookEvent.objects.filter(dataset=self.dataset_id).count()
        self.assertEqual(before_count, 5)
        self.client.post("/api/daily/", {"action": "upload", "file": _make_two_year_event_pack()})
        self.assertEqual(WorkbookEvent.objects.filter(dataset=self.dataset_id).count(), 5)

        cal_res = self.client.get("/api/v2/event-intelligence/calendar/?year=2027&as_of_date=2026-12-30")
        self.assertEqual(cal_res.status_code, 200, cal_res.content)
        cal = cal_res.json()
        self.assertEqual(cal["counts"]["confirmed_upcoming"], 0)
        self.assertEqual(cal["ksrtc_unavailable_message"], LIVE_KSRTC_UNAVAILABLE_MESSAGE)
        self.assertEqual(len(cal["provenance_definitions"]), 8)
        self.assertIn("timestamps", cal)
        for ts_key in (
            "historical_observation_period",
            "dataset_imported_at",
            "model_trained_at",
            "last_event_verified_at",
            "last_external_sync_at",
            "ui_refreshed_at",
        ):
            self.assertIn(ts_key, cal["timestamps"])
        conn_st = cal["connection_status"]
        self.assertEqual(conn_st["connection_status"], "LOCAL_AVAILABLE")
        self.assertTrue(conn_st["local_database_available"])
        self.assertTrue(conn_st["imported_workbook_available"])
        self.assertTrue(conn_st["backend_api_connected"])
        self.assertFalse(conn_st["external_verification_available"])
        self.assertFalse(conn_st["live_ksrtc_connected"])
        self.assertFalse(conn_st["stale_warning"])
        self.assertEqual(
            conn_st["message"],
            "Event calendar available — external verification unavailable.",
        )
        self.assertNotIn("EVENT_FEED_JSON_URL", conn_st["message"])
        self.assertIn("EVENT_FEED_JSON_URL", conn_st["technical_detail"])

        est_by_name = {e["name"]: e for e in cal["ai_estimated"]}
        # Fixed-date recurring
        fix = est_by_name["Republic Transit Fair"]
        self.assertEqual(fix["calendar_basis"], "Fixed-Date")
        self.assertEqual(fix["estimated_start"], "2027-01-14")
        self.assertEqual(fix["estimated_end"], "2027-01-15")
        self.assertEqual(fix["disclaimer"], ESTIMATED_DISCLAIMER)

        # Lunar/changing-date recurring uses a date range rather than claiming exact date
        lun = est_by_name["Temple Karaga Jathre"]
        self.assertEqual(lun["calendar_basis"], "Lunar / Changing-Date")
        self.assertEqual(lun["estimation_status"], "AI-Estimated")
        self.assertLess(lun["estimated_start"], lun["estimated_end"])
        self.assertEqual(lun["disclaimer"], ESTIMATED_DISCLAIMER)

        # Single-year historical event -> Awaiting Announcement
        one = est_by_name["One-Off Special Event"]
        self.assertEqual(one["estimation_status"], "Awaiting Announcement")
        self.assertIsNone(one["estimated_start"])

        # Historical filter by year works across 2025 & 2026
        h2025 = self.client.get("/api/v2/event-intelligence/calendar/?historical_year=2025").json()
        self.assertTrue(all(h["year"] == 2025 for h in h2025["historical"]))
        self.assertEqual(len(h2025["historical"]), 2)

    def test_manual_event_crud_revision_history_archive_delete_and_rbac(self):
        # Cannot set CONFIRMED without source & URL
        bad = self.client.post("/api/v2/event-intelligence/manual-events/", {
            "name": "District Expo",
            "location_name": "Ramanagara",
            "start_date": "2027-05-10",
            "end_date": "2027-05-12",
            "depots": ["RMN"],
            "verification_status": "CONFIRMED",
        }, format="json")
        self.assertEqual(bad.status_code, 400)

        # Create unconfirmed manual event
        created = self.client.post("/api/v2/event-intelligence/manual-events/", {
            "name": "District Expo",
            "event_type": "Exhibition",
            "location_name": "Ramanagara",
            "start_date": "2027-05-10",
            "end_date": "2027-05-12",
            "depots": ["RMN"],
            "routes": ["R-1"],
            "verification_status": "UNCONFIRMED",
        }, format="json")
        self.assertEqual(created.status_code, 201, created.content)
        ev_id = created.json()["id"]

        # Edit with official evidence -> moves to Confirmed Upcoming & records previous_dates revision
        updated = self.client.patch(f"/api/v2/event-intelligence/manual-events/{ev_id}/", {
            "start_date": "2027-05-14",
            "end_date": "2027-05-16",
            "verification_status": "CONFIRMED",
            "information_source": "Ramanagara District Notification",
            "source_url": "https://example.gov.in/expo-2027",
        }, format="json")
        self.assertEqual(updated.status_code, 200, updated.content)
        self.assertTrue(updated.json()["is_verified"])
        self.assertEqual(len(updated.json()["previous_dates"]), 1)
        self.assertEqual(updated.json()["previous_dates"][0]["start_date"], "2027-05-10")

        # Verify appears in confirmed_upcoming
        cal = self.client.get("/api/v2/event-intelligence/calendar/?year=2027&as_of_date=2026-12-30").json()
        self.assertEqual(cal["counts"]["confirmed_upcoming"], 1)

        # Soft-archive & restore
        arch = self.client.patch(f"/api/v2/event-intelligence/manual-events/{ev_id}/", {"is_archived": True}, format="json")
        self.assertTrue(arch.json()["is_archived"])
        rest = self.client.patch(f"/api/v2/event-intelligence/manual-events/{ev_id}/", {"is_archived": False}, format="json")
        self.assertFalse(rest.json()["is_archived"])

        # Driver blocked from creating manual events
        self.admin.is_superuser = False
        self.admin.profile = SimpleNamespace(role="DRIVER")
        self.assertEqual(self.client.post("/api/v2/event-intelligence/manual-events/", {"name": "X", "location_name": "Y"}, format="json").status_code, 403)
        self.admin.is_superuser = True

        # Delete requires confirm=true
        self.assertEqual(self.client.delete(f"/api/v2/event-intelligence/manual-events/{ev_id}/").status_code, 400)
        self.assertEqual(self.client.delete(f"/api/v2/event-intelligence/manual-events/{ev_id}/?confirm=true").status_code, 200)
        self.assertFalse(ManagedCalendarEvent.objects.filter(id=ev_id).exists())
        self.assertTrue(AuditLog.objects.filter(action="MANUAL_EVENT_DELETED").exists())

    def test_event_analysis_prediction_zero_guards_and_exports(self):
        # Zero-capacity safety check
        z_cap = _safe_capacity_metrics(100, 2, 0, 1, 840, 90, 10)
        self.assertIsNone(z_cap["additional_trips"])
        self.assertEqual(z_cap["unserved"], 100)

        lun_series = WorkbookEvent.objects.filter(evidence__name="Temple Karaga Jathre").first().series
        res = self.client.post("/api/v2/event-intelligence/analysis/", {
            "series": lun_series,
            "depot": "HRH",
            "minutes": 840,
            "duration": 90,
            "turnaround": 10,
            "lead": 60,
        }, format="json")
        self.assertEqual(res.status_code, 200, res.content)
        body = res.json()
        self.assertTrue(body["sufficient_data"])
        self.assertTrue(body["is_scenario_based"])
        self.assertEqual(body["disclaimer"], ESTIMATED_DISCLAIMER)
        self.assertGreater(body["predicted_event_daily_demand"], body["normal_daily_demand"])
        self.assertEqual(
            body["predicted_shakthi_passengers"] + body["predicted_non_shakthi_passengers"],
            body["predicted_event_daily_demand"],
        )

        # PDF & Excel binary exports
        for fmt, magic in [("pdf", b"%PDF"), ("xlsx", b"PK")]:
            exp = self.client.get(f"/api/v2/event-intelligence/analysis/?series={lun_series}&depot=HRH&export={fmt}")
            self.assertEqual(exp.status_code, 200)
            self.assertTrue(exp.content.startswith(magic))

        # Manual event with no historical daily window returns exact insufficient-data message
        mev = ManagedCalendarEvent.objects.create(
            name="Unseen New Concert", location_name="Harohalli", depots_json=["HRH"]
        )
        insuff = self.client.get(f"/api/v2/event-intelligence/analysis/?manual_event_id={mev.id}&depot=HRH").json()
        self.assertFalse(insuff["sufficient_data"])
        self.assertEqual(insuff["message"], INSUFFICIENT_EVENT_DATA_MESSAGE)

    def test_external_feed_unconfigured_failure_stale_and_confirmed_preservation(self):
        # 1. Unconfigured -> DATA_UNAVAILABLE
        unconf = sync_external_event_sources(trigger="MANUAL", feed_url="")
        self.assertEqual(unconf["connection_status"], "DATA_UNAVAILABLE")

        # 2. Seed a CONFIRMED manual event; unverified external update must NOT overwrite it
        mev = ManagedCalendarEvent.objects.create(
            name="Republic Transit Fair",
            location_name="Statewide",
            start_date=date(2027, 1, 14),
            end_date=date(2027, 1, 15),
            depots_json=["RMN", "HRH"],
            verification_status="CONFIRMED",
            information_source="Official Notification",
            source_url="https://example.gov.in/official",
        )
        ok_resp = MagicMock()
        ok_resp.raise_for_status = MagicMock()
        ok_resp.json.return_value = {
            "events": [
                {"name": "Republic Transit Fair", "start_date": "2027-01-20", "end_date": "2027-01-21", "verified": False},
                {"name": "New Official Fair", "start_date": "2027-06-01", "end_date": "2027-06-02", "verified": True, "source": "Gov Press", "url": "https://example.gov.in/fair"},
            ]
        }
        with patch("transport.event_intelligence.requests.get", return_value=ok_resp):
            synced = sync_external_event_sources(trigger="TEST", feed_url="https://example.gov.in/feed.json")
        self.assertEqual(synced["connection_status"], "CONNECTED")
        mev.refresh_from_db()
        self.assertEqual(mev.start_date, date(2027, 1, 14))  # preserved!
        self.assertTrue(ManagedCalendarEvent.objects.filter(name="New Official Fair", verification_status="CONFIRMED").exists())

        # 3. Network failure preserves last_successful_at and reports DISCONNECTED
        with patch("transport.event_intelligence.requests.get", side_effect=RuntimeError("timeout")):
            failed = sync_external_event_sources(trigger="TEST", feed_url="https://example.gov.in/feed.json")
        self.assertEqual(failed["connection_status"], "DISCONNECTED")
        self.assertIsNotNone(failed["feed_status"]["last_successful_update"])

        # 4. Stale data detection (>24 hours old)
        EventFeedSyncLog.objects.all().delete()
        old_time = timezone.now() - timedelta(hours=30)
        EventFeedSyncLog.objects.create(
            is_external_configured=True,
            connection_status="CONNECTED",
            last_successful_at=old_time,
        )
        with patch.dict("os.environ", {"EVENT_FEED_JSON_URL": "https://example.gov.in/feed.json"}):
            st = get_feed_status()
            self.assertEqual(st["connection_status"], "STALE_DATA")
            self.assertTrue(st["stale_warning"])

        # 5. Celery task runs cleanly (local workbook events exist -> LOCAL_AVAILABLE, not stale)
        with patch.dict("os.environ", {"EVENT_FEED_JSON_URL": ""}):
            out = sync_external_event_feed_task()
            self.assertEqual(out["connection_status"], "DATA_UNAVAILABLE")
            st_local = get_feed_status()
            self.assertEqual(st_local["connection_status"], "LOCAL_AVAILABLE")
            self.assertFalse(st_local["stale_warning"])
            self.assertTrue(st_local["local_database_available"])
            self.assertFalse(st_local["external_verification_available"])

        # 6. When no local events exist and external feed is unconfigured -> DATA_UNAVAILABLE, still not stale
        WorkbookEvent.objects.all().delete()
        ManagedCalendarEvent.objects.all().delete()
        with patch.dict("os.environ", {"EVENT_FEED_JSON_URL": ""}):
            st_empty = get_feed_status()
            self.assertEqual(st_empty["connection_status"], "DATA_UNAVAILABLE")
            self.assertFalse(st_empty["local_database_available"])
            self.assertFalse(st_empty["stale_warning"])

    def test_propose_event_transfer_rbac_provenance_and_zero_shortage(self):
        # 1. Driver blocked (403)
        self.admin.is_superuser = False
        self.admin.profile = SimpleNamespace(role="DRIVER")
        blocked = self.client.post(
            "/api/v2/event-intelligence/propose-transfer/",
            {"depot": "HRH"},
            format="json",
        )
        self.assertEqual(blocked.status_code, 403)
        self.admin.is_superuser = True

        # 2. Zero additional physical buses -> feasible=False, no artificial proposal
        with patch(
            "transport.event_intelligence.build_event_analysis_and_prediction",
            return_value={
                "sufficient_data": True,
                "event_name": "Quiet Observance",
                "depot": "HRH",
                "depot_name": "Harohalli",
                "predicted_event_daily_demand": 800,
                "recommended_additional_buses": 0,
                "is_scenario_based": True,
            },
        ):
            none_res = self.client.post(
                "/api/v2/event-intelligence/propose-transfer/",
                {"depot": "HRH"},
                format="json",
            )
        self.assertEqual(none_res.status_code, 200, none_res.content)
        self.assertFalse(none_res.json()["feasible"])
        self.assertEqual(none_res.json()["created_transfers"], [])

        # 3. Real shortage -> OR-Tools creates PENDING_APPROVAL BusTransfer with scenario provenance
        # Ensure donor depot RMN has a releasable spare bus & driver
        rmn = Depot.objects.get(code="RMN")
        rmn.min_reserve_buses = 0
        rmn.save(update_fields=["min_reserve_buses"])
        from django.contrib.auth.models import User
        from .models import BusTransfer, DriverStatusChoices
        real_admin = User.objects.create_superuser("evt_admin", "a@example.com", "Pass@1234")
        self.client.force_authenticate(real_admin)
        Driver.objects.update(status=DriverStatusChoices.AVAILABLE)
        with patch(
            "transport.event_intelligence.build_event_analysis_and_prediction",
            return_value={
                "sufficient_data": True,
                "event_name": "Temple Karaga Jathre",
                "depot": "HRH",
                "depot_name": "Harohalli",
                "predicted_event_daily_demand": 1800,
                "recommended_additional_buses": 1,
                "is_scenario_based": True,
            },
        ):
            ok_res = self.client.post(
                "/api/v2/event-intelligence/propose-transfer/",
                {"depot": "HRH"},
                format="json",
            )
        self.assertEqual(ok_res.status_code, 201, ok_res.content)
        body = ok_res.json()
        self.assertTrue(body["feasible"])
        self.assertEqual(body["provenance"], "ESTIMATED_DATA")
        self.assertEqual(len(body["created_transfers"]), 1)
        trf = body["created_transfers"][0]
        self.assertEqual(trf["lifecycle_status"], "PENDING_APPROVAL")
        self.assertEqual(trf["provenance"], "ESTIMATED_DATA")
        self.assertEqual(trf["buses_approved"], 0)
        self.assertIn("AI-Estimated Scenario", trf["reason"])
        self.assertTrue(BusTransfer.objects.filter(id=trf["id"], lifecycle_status="PENDING_APPROVAL").exists())
