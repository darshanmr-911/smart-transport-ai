"""Regression tests use isolated workbooks and model storage."""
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

from machine_learning.daily import capacity, compare
from . import daily_registry


def pack(total=30):
    book = Workbook()
    sheet = book.active
    sheet.title = "1_Daily_Schedule_Data"
    events = book.create_sheet("2_Event_Master")
    for tab in (sheet, events):
        for _ in range(4):
            tab.append(["metadata"])
    sheet.append(["Date", "Depot", "Schedule No", "From", "To", "Service Type",
                  "Scheduled Trips", "Seats per bus", "Passengers - Shakthi (free women)",
                  "Passengers - Paid (Non-Shakthi)", "Passengers - Total"])
    start = date(2024, 1, 1)
    for n in [*range(80), 79]:
        sheet.append([start+timedelta(days=n), "HRH", "A", "X", "Y", "ORD", 2, 40, 10, 20, total])
    events.append(["Event ID", "Event Name", "Event Type", "Event Location (town/village)",
                   "Start Date", "End Date", "Depots Affected"])
    events.append(["T", "Test", "Test", "X", start, start, "HRH"])
    out = BytesIO()
    book.save(out)
    return SimpleUploadedFile("test.xlsx", out.getvalue())


class DailyTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = SimpleNamespace(pk=1, is_superuser=True, is_authenticated=True)
        self.client.force_authenticate(self.admin)
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        target = patch.object(daily_registry, "ROOT", Path(folder.name))
        target.start()
        self.addCleanup(target.stop)

    def post(self, action, **kwargs):
        return self.client.post("/api/daily/", {"action": action, **kwargs})

    def test_restrictions_and_validation(self):
        self.assertEqual(self.post("upload", file=pack(31)).status_code, 400)
        self.assertEqual(self.post("upload", file=SimpleUploadedFile("x.xlsx", b"x")).status_code, 400)
        self.admin.is_superuser = False
        self.admin.profile = SimpleNamespace(role="DEPOT_MANAGER")
        for action in ("train", "upload", "rollback"):
            self.assertEqual(self.post(action).status_code, 403)
        self.assertEqual(self.client.get("/api/datasets/import/").status_code, 403)
        self.client.force_authenticate(None)
        self.assertIn(self.client.get("/api/daily/").status_code, [401, 403])

    def test_import_train_rollback_forecast_and_reports(self):
        info = self.post("upload", file=pack()).json()
        self.assertEqual((info["rows"], info["duplicates"]), (80, 1))
        first = self.post("train", dataset=info["dataset"]).json()
        self.assertEqual(first["events"][0]["percent"], 0)
        self.assertEqual(first["periods"]["test"][2], 12)
        with patch.object(daily_registry.daily, "train", side_effect=ValueError("failed")):
            self.assertEqual(self.post("train", dataset=info["dataset"]).status_code, 400)
        self.assertEqual(self.client.get("/api/daily/").json()["active"]["version"], first["version"])
        self.post("train", dataset=info["dataset"])
        self.assertEqual(self.post("rollback", version=first["version"]).status_code, 200)
        pred = self.post("forecast", date="2025-01-01", depot="HRH", schedule="A").json()
        self.assertEqual((pred["version"], pred["passengers"]), (first["version"], 30))
        self.assertIsNone(pred["event_adjusted"])
        for kind in ("events", "training"):
            for fmt, magic in [("pdf", b"%PDF"), ("xlsx", b"PK")]:
                response = self.client.get("/api/daily/", {"report": kind, "export": fmt})
                self.assertTrue(response.content.startswith(magic))

    def test_reuse_and_zero_baseline(self):
        self.assertIsNone(compare(0, 10)["percent"])
        self.assertEqual(compare(20, 10)["percent"], -50)
        plan = capacity(301, 2, 50, 1, 200, 50, 10)
        self.assertEqual((plan["unserved"], plan["additional_trips"]), (201, 5))
        self.assertEqual((plan["additional_buses"], plan["shortage"]), (2, 1))
        with self.assertRaises(ValueError):
            capacity(100, 1, 0, 1, 1, 1, 0)
