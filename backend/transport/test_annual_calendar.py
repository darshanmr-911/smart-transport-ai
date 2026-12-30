"""Tests for Harohalli/Ramanagara 2025–2026 Annual Calendar ingestion, normalization, and 2027 conversion."""

from __future__ import annotations

import io
from datetime import datetime
from types import SimpleNamespace
from unittest.mock import patch

import openpyxl
from django.core.exceptions import ValidationError
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase
from rest_framework.test import APIClient

from .annual_calendar import (
    import_annual_calendar_workbook,
    normalize_event_name,
    parse_annual_calendar_workbook,
    update_canonical_event,
)
from .event_intelligence import build_event_calendar
from .models import (
    AnnualCalendarImport,
    CanonicalCalendarEvent,
    HistoricalCalendarOccurrence,
)


def _build_fixture_workbook() -> bytes:
    """Build a faithful minimal .xlsx matching both Harohalli and Ramanagara 2025–2026 structure."""
    wb = openpyxl.Workbook()

    ws_h = wb.active
    ws_h.title = "Harohalli"
    ws_h["B2"] = "Annual Calendar of Major Festivals & Local Jathres 2026 Harohalli"
    ws_h["B4"], ws_h["C4"] = "Month", "Festival/Event Name"
    ws_h["B5"], ws_h["C5"] = "Jan-26", "New Year / Makara Sankranthi / Republic Day"
    ws_h["B6"], ws_h["C6"] = "Feb-26", "Kabbalamma Festival / Mahashivarathri MM hills"
    ws_h["B7"], ws_h["C7"] = "Aug-26", "Varamahalakshmi Vrata / Krishna Janmashtami / Independence Day/Ramanagara Chamundeshwari karaga"
    ws_h["B8"], ws_h["C8"] = "Nov-26", "Kannada Rajyotsva / Diwali"

    ws_h["B19"] = "Annual Calendar of Major Festivals & Local Jathres 2025 Harohalli"
    ws_h["B21"], ws_h["C21"] = "Month", "Festival/Event Name"
    ws_h["B22"], ws_h["C22"] = "Jan-25", "New Year / Makara Sankranthi / Republic Day"
    ws_h["B23"], ws_h["C23"] = "Feb-25", "Kabbalamma Festival / Mahashivarathri MM hills"
    ws_h["B24"], ws_h["C24"] = "Jul-25", "Local Monsoon Jathres / Ramanagara Chamundeshwari Karaga"
    ws_h["B25"], ws_h["C25"] = "Sep-25", "Eid-Milad / Onam / Mahalaya Amavasye"
    ws_h["B26"], ws_h["C26"] = "Nov-25", "Kannada Rajyotsava / Kadalekai Parishe Bengaluru"
    ws_h["B27"], ws_h["C27"] = "Dec-25", "Vaikuntha Ekadashi / Hanuma Jayanti / Christmas"

    ws_r = wb.create_sheet("Ramanagara")
    ws_r["C2"] = '"Annual Calendar of Major Festivals & Local Jathres 2026 Ramanagara"'
    ws_r["A4"], ws_r["B4"], ws_r["C4"] = "SI.NO", "Month", "Festival/Event Name"
    ws_r["A5"], ws_r["B5"], ws_r["C5"] = 1, "January-26", "Kengal Anjaneya Swamy Festival / Sankranthi"
    ws_r["A6"], ws_r["B6"], ws_r["C6"] = 2, "February-26", "Sutturu Jathre mysore / Kabbalamma Festival / Mahashivarathri MM hill"
    ws_r["A7"], ws_r["B7"], ws_r["C7"] = 4, "April-26", "Hanuman Jayanthi / Bengaluru Karaga"
    ws_r["A8"], ws_r["B8"], ws_r["C8"] = 6, "June-26", "Jagannath Rath Yatra Processions (Bengaluru & Mysuru) / Kanakapura and Harohalli Maramma Festival"
    ws_r["A9"], ws_r["B9"], ws_r["C9"] = 8, "August-26", "Ramanagara Sri Chamundeshwari Karaga Mahotsava / Krishna Janmastami"

    ws_r["C18"] = '"Annual Calendar of Major Festivals & Local Jathres 2025 Ramanagara"'
    ws_r["A20"], ws_r["B20"], ws_r["C20"] = "SI.NO", "Month", "Festival/Event Name"
    ws_r["A21"], ws_r["B21"], ws_r["C21"] = 1, "January-25", "Sankranthi / Sutturu Jathre Mysore"
    ws_r["A22"], ws_r["B22"], ws_r["C22"] = 2, "February-25", "Kabbalamma Festival / Mahashivarathri MM hill"
    ws_r["A23"], ws_r["B23"], ws_r["C23"] = 4, "April-25", "Hanuman Jayanthi / Bengaluru Karaga"
    ws_r["A24"], ws_r["B24"], ws_r["C24"] = 6, "June-25", "Jagannath Rath Yatra Processions (Bengaluru & Mysuru) / Kanakapura and Harohalli Maramma Festival"
    # Faithful Excel auto-date anomaly (row 29 style)
    ws_r["A29"], ws_r["B29"], ws_r["C29"] = 9, datetime(2026, 9, 25), "Sharada Navaratri & Vijayadashami Gowdagere/ ISKCON Bengaluru & Mysuru Sri Krishna Janmashtami"
    ws_r["B29"].number_format = "d-mmm"

    buf = io.BytesIO()
    wb.save(buf)
    return buf.getvalue()


class AnnualCalendarTests(TestCase):
    def setUp(self):
        self.fixture_bytes = _build_fixture_workbook()
        self.admin = SimpleNamespace(
            pk=1, username="cal_admin", is_superuser=True, is_authenticated=True
        )
        self.client = APIClient()
        self.client.force_authenticate(user=self.admin)

    def test_normalization_aliases_and_distinct_preservation(self):
        self.assertEqual(normalize_event_name("Makara Sankranthi")[0], "Makara Sankranti")
        self.assertEqual(normalize_event_name("Sankranthi")[0], "Makara Sankranti")
        self.assertEqual(normalize_event_name("Mahashivarathri MM hill")[0], "M.M. Hills Shivaratri Jathre")
        self.assertEqual(normalize_event_name("Mahashivarathri MM hills")[0], "M.M. Hills Shivaratri Jathre")
        self.assertEqual(normalize_event_name("Diwali")[0], "Deepavali")
        self.assertEqual(normalize_event_name("Melukote Jathre")[0], "Melukote Vairamudi Jathre")
        self.assertEqual(normalize_event_name("Kannada Rajyotsva")[0], "Kannada Rajyotsava")
        self.assertEqual(normalize_event_name("Krishna Janmastami")[0], "Krishna Janmashtami")
        self.assertEqual(
            normalize_event_name("ISKCON Bengaluru & Mysuru Sri Krishna Janmashtami")[0],
            "ISKCON Bengaluru & Mysuru Sri Krishna Janmashtami",
        )
        self.assertNotEqual(
            normalize_event_name("Hanuma Jayanti")[0],
            normalize_event_name("Hanuman Jayanthi")[0],
        )

    def test_parser_splits_slashes_preserves_compounds_and_flags_row29_anomaly(self):
        parsed = parse_annual_calendar_workbook(self.fixture_bytes)
        self.assertEqual(parsed["worksheets"], ["Harohalli", "Ramanagara"])
        self.assertEqual(len(parsed["discrepancies"]), 1)
        disc = parsed["discrepancies"][0]
        self.assertEqual(disc["worksheet"], "Ramanagara")
        self.assertEqual(disc["row_number"], 29)
        self.assertEqual(disc["validated_year_month"], "2025-09")
        self.assertIn("2026, 9, 25", disc["raw_value"])

        names = {e["canonical_name"] for e in parsed["extracted_events"]}
        self.assertIn("Sharada Navaratri & Vijayadashami Gowdagere", names)
        self.assertIn("ISKCON Bengaluru & Mysuru Sri Krishna Janmashtami", names)
        self.assertIn("Kanakapura and Harohalli Maramma Festival", names)
        self.assertIn("Jagannath Rath Yatra Processions (Bengaluru & Mysuru)", names)
        self.assertIn("Ramanagara Sri Chamundeshwari Karaga Mahotsava", names)

    def test_idempotent_import_shared_depots_and_dpar_scope_safety(self):
        r1 = import_annual_calendar_workbook(
            self.fixture_bytes, file_name="fixture.xlsx", actor_username="cal_admin"
        )
        r2 = import_annual_calendar_workbook(
            self.fixture_bytes, file_name="fixture.xlsx", actor_username="cal_admin"
        )
        self.assertEqual(r1["unique_events_count"], r2["unique_events_count"])
        self.assertEqual(AnnualCalendarImport.objects.count(), 1)
        occ_count = HistoricalCalendarOccurrence.objects.count()
        self.assertEqual(occ_count, r1["extracted_events_count"])

        # Shared event across both depots
        karaga = CanonicalCalendarEvent.objects.get(
            canonical_name="Ramanagara Sri Chamundeshwari Karaga Mahotsava"
        )
        self.assertTrue(karaga.is_shared_depot)
        self.assertEqual(karaga.depots_json, ["HRH", "RMN"])
        self.assertEqual(karaga.verification_status, "ESTIMATED")
        self.assertEqual(karaga.estimated_period_label, "July–August 2027")

        # Statewide DPAR observances confirmed (both depots); local Jathre MUST NOT be confirmed from DPAR
        sankranti = CanonicalCalendarEvent.objects.get(canonical_name="Makara Sankranti")
        self.assertEqual(sankranti.verification_status, "CONFIRMED")
        self.assertEqual(str(sankranti.confirmed_start_date), "2027-01-15")
        self.assertEqual(sankranti.depots_json, ["HRH", "RMN"])

        maha_shiv = CanonicalCalendarEvent.objects.get(canonical_name="Maha Shivaratri")
        self.assertEqual(maha_shiv.verification_status, "CONFIRMED")
        self.assertEqual(str(maha_shiv.confirmed_start_date), "2027-03-06")

        mm_hills = CanonicalCalendarEvent.objects.get(canonical_name="M.M. Hills Shivaratri Jathre")
        self.assertEqual(mm_hills.verification_status, "ESTIMATED")
        self.assertIn("M.M. Hills Shivaratri Jathre dates require separate", mm_hills.estimation_methodology)

        # Onam confirmed via DPAR 12 HHL 2026 Annexure Note 1 (Sunday 12 Sep 2027)
        onam = CanonicalCalendarEvent.objects.get(canonical_name="Onam")
        self.assertEqual(onam.verification_status, "CONFIRMED")
        self.assertEqual(str(onam.confirmed_start_date), "2027-09-12")
        self.assertEqual(onam.depots_json, ["HRH", "RMN"])

        # Single-year unconfirmed local entry -> AWAITING_ANNOUNCEMENT
        vaikuntha = CanonicalCalendarEvent.objects.get(canonical_name="Vaikuntha Ekadashi")
        self.assertEqual(vaikuntha.verification_status, "AWAITING_ANNOUNCEMENT")
        self.assertIsNone(vaikuntha.estimated_start_date)

    def test_calendar_api_both_filter_awaiting_subsection_and_admin_confirmation(self):
        import_annual_calendar_workbook(
            self.fixture_bytes, file_name="fixture.xlsx", actor_username="cal_admin"
        )

        # Calendar payload includes awaiting_announcement, month_counts (12), depot_counts & BOTH depot filter
        with patch("transport.event_intelligence.registry.summary", return_value={"active": None}):
            cal_both = build_event_calendar(depot="BOTH", today_override="2026-12-30")
            cal_all = build_event_calendar(today_override="2026-12-30")
            cal_jan = build_event_calendar(month=1, target_year=2027, today_override="2026-12-30")
            cal_feb = build_event_calendar(month=2, target_year=2027, today_override="2026-12-30")
        self.assertEqual(len(cal_all["month_counts"]), 12)
        self.assertIn("HRH", cal_all["depot_counts"])
        self.assertIn("RMN", cal_all["depot_counts"])
        self.assertTrue(cal_both["confirmed_upcoming"])
        for ev in cal_both["confirmed_upcoming"]:
            self.assertEqual(set(ev["depots"]), {"HRH", "RMN"})
        # Spanning-month filter: Sutturu Jathre Mysuru (Jan-Feb) appears in both Jan and Feb
        self.assertTrue(any(e["name"] == "Sutturu Jathre Mysuru" for e in cal_jan["ai_estimated"]))
        self.assertTrue(any(e["name"] == "Sutturu Jathre Mysuru" for e in cal_feb["ai_estimated"]))
        self.assertTrue(any(e["name"] == "Vaikuntha Ekadashi" for e in cal_all["awaiting_announcement"]))

        # Admin confirmation rejects missing source/url
        kabba = CanonicalCalendarEvent.objects.get(canonical_name="Kabbalamma Festival")
        with self.assertRaises(ValidationError):
            update_canonical_event(
                kabba.id,
                {"verification_status": "CONFIRMED", "confirmed_start_date": "2027-02-14"},
                actor_username="cal_admin",
            )

        # Valid confirmation moves ESTIMATED -> CONFIRMED and preserves previous_dates_json
        resp = self.client.patch(
            f"/api/v2/event-intelligence/canonical-events/{kabba.id}/",
            {
                "verification_status": "CONFIRMED",
                "confirmed_start_date": "2027-02-14",
                "confirmed_end_date": "2027-02-15",
                "verification_source": "Ramanagara District Administration",
                "verification_url": "https://ramanagara.nic.in/kabbalamma-2027",
            },
            format="json",
        )
        self.assertEqual(resp.status_code, 200)
        kabba.refresh_from_db()
        self.assertEqual(kabba.verification_status, "CONFIRMED")
        self.assertEqual(len(kabba.previous_dates_json), 1)
        self.assertEqual(kabba.previous_dates_json[0]["verification_status"], "ESTIMATED")
        self.assertEqual(len(kabba.verification_history_json), 1)

        # Re-importing the workbook MUST preserve the admin confirmation!
        import_annual_calendar_workbook(
            self.fixture_bytes, file_name="fixture.xlsx", actor_username="cal_admin"
        )
        kabba.refresh_from_db()
        self.assertEqual(kabba.verification_status, "CONFIRMED")

    def test_upload_endpoint_and_bad_file_rejection(self):
        bad = SimpleUploadedFile("notes.txt", b"not excel", content_type="text/plain")
        resp_bad = self.client.post("/api/v2/event-intelligence/import-calendar/", {"file": bad})
        self.assertEqual(resp_bad.status_code, 400)

        good = SimpleUploadedFile(
            "annual_calendar.xlsx",
            self.fixture_bytes,
            content_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        )
        resp_ok = self.client.post("/api/v2/event-intelligence/import-calendar/", {"file": good})
        self.assertEqual(resp_ok.status_code, 201)
        self.assertEqual(resp_ok.json()["discrepancies"][0]["row_number"], 29)
