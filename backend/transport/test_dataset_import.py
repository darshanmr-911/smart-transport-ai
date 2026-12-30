"""Tests for reusable Excel/CSV dataset import pipeline, dirty data cleaning, and provenance preservation."""

import hashlib
from io import BytesIO, StringIO
from pathlib import Path

from django.conf import settings
from django.core.files.uploadedfile import SimpleUploadedFile
from django.core.management import call_command
from django.test import TestCase
from openpyxl import Workbook
from rest_framework.test import APIClient

from .dataset_importer import import_transport_dataset, inspect_builtin_workbooks_provenance
from .models import DatasetImportLog, PassengerDemand, PassengerRecord


class DatasetImportPipelineTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())
        call_command("seed_transport_network", stdout=StringIO())

    def setUp(self):
        self.client = APIClient()

    def _auth_header(self, username: str = "superadmin") -> dict:
        res = self.client.post(
            "/api/auth/login/",
            {"username": username, "password": "Transport@2026"},
            format="json",
        )
        token = res.json()["access"]
        return {"HTTP_AUTHORIZATION": f"Bearer {token}"}

    def test_original_excel_datasets_remain_unmodified_and_provenance_extracted(self):
        data_dir = Path(settings.DATA_DIR)
        files = sorted(data_dir.glob("*.xlsx"))
        self.assertEqual(len(files), 2)
        before_hashes = {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in files}

        # Re-run import over Ramanagara workbook with duplicate detection active
        ram_file = data_dir / "Ramanagara_Depot_Monthly_Passenger_Data_Apr2025_Oct2026.xlsx"
        res = import_transport_dataset(ram_file, skip_existing_duplicates=True)
        self.assertEqual(res["total_rows_read"], 1672)
        self.assertEqual(res["duplicate_rows_skipped"], 1672)
        self.assertEqual(res["rows_imported"], 0)

        prov = inspect_builtin_workbooks_provenance()
        self.assertEqual(len(prov["workbooks"]), 2)
        self.assertEqual(prov["database_provenance_counts"]["actual_historical_rows"], 143)
        self.assertEqual(prov["database_provenance_counts"]["synthetic_dataset_rows"], 2464)

        after_hashes = {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in files}
        self.assertEqual(before_hashes, after_hashes)

    def test_csv_import_handles_inconsistent_columns_varied_dates_missing_duplicates_and_invalid(self):
        dirty_csv = "\n".join(
            [
                "Division,Travel Date,Schedule,Source,Dest,Bus Type,Women,Paid,Total Passengers,Provenance",
                # Valid row 1: DD/MM/YYYY date, missing Total (derived = 1200 + 800 = 2000), Actual
                "Kanakapura,15/11/2026,KKP-901,Kanakapura,Mysuru,Express,1200,800,,Actual",
                # Duplicate of row 1 inside same file -> skipped
                "Kanakapura,2026-11-15,KKP-901,Kanakapura,Mysuru,Express,1200,800,2000,Actual",
                # Valid row 2: 'Dec-2026' date, missing Paid (derived = 1500 - 950 = 550), missing Bus Type -> Ordinary, Virtual -> Synthetic
                "Kanakapura,Dec-2026,KKP-902,Kanakapura,Harohalli,,950,,1500,Virtual",
                # Invalid row 3: negative count -> rejected
                "Kanakapura,2026-11-01,KKP-903,Kanakapura,Ramanagara,Ordinary,-40,200,160,Actual",
                # Invalid row 4: bad date -> rejected
                "Kanakapura,NOT_A_DATE,KKP-904,Kanakapura,Mandya,Ordinary,400,200,600,Actual",
                # Invalid row 5: missing route & source & dest -> rejected
                "Kanakapura,2026-12-01,KKP-905,,,Ordinary,300,200,500,Actual",
            ]
        )

        headers = self._auth_header("superadmin")
        upload = SimpleUploadedFile(
            "kanakapura_dirty_sample.csv",
            dirty_csv.encode("utf-8"),
            content_type="text/csv",
        )
        res = self.client.post(
            "/api/datasets/import/",
            {"file": upload},
            **headers,
        )
        self.assertEqual(res.status_code, 201, res.content)
        body = res.json()
        self.assertEqual(body["total_rows_read"], 6)
        self.assertEqual(body["rows_imported"], 2)
        self.assertEqual(body["actual_rows_count"], 1)
        self.assertEqual(body["synthetic_rows_count"], 1)
        self.assertEqual(body["duplicate_rows_skipped"], 1)
        self.assertEqual(body["invalid_rows_rejected"], 3)
        self.assertGreaterEqual(body["missing_values_cleaned"], 4)

        # Verify normalized PassengerDemand and v1 PassengerRecord updated
        self.assertTrue(
            PassengerRecord.objects.filter(scch_no="KKP-901", total=2000, data_type="Actual").exists()
        )
        self.assertTrue(
            PassengerDemand.objects.filter(
                route__code="KKP-902",
                non_shakthi_passengers=550,
                provenance="SYNTHETIC_DATASET",
            ).exists()
        )
        self.assertEqual(DatasetImportLog.objects.count(), 1)

    def test_excel_upload_and_driver_rbac_rejection(self):
        # Driver cannot import datasets
        drv_headers = self._auth_header("driver_ravi")
        denied = self.client.post(
            "/api/datasets/import/",
            {"csv_content": "Depot,Month,Route,Total\nMysuru,Nov-2026,Mysuru -> Mandya,1800"},
            format="json",
            **drv_headers,
        )
        self.assertEqual(denied.status_code, 403)

        # Build an in-memory .xlsx workbook and upload as Depot Manager
        wb = Workbook()
        ws = wb.active
        ws.title = "CustomSheet"
        ws.append(["Depot Name", "Mon_Year", "Corridor", "Ridership", "Women", "Record Type"])
        ws.append(["Mysuru", "November 2026", "Mysuru -> Mandya", "3,400", "2000", "Actual"])
        buf = BytesIO()
        wb.save(buf)
        buf.seek(0)

        mgr_headers = self._auth_header("mysuru_mgr")
        denied = self.client.post("/api/datasets/import/", {
            "file": SimpleUploadedFile("mysuru_nov2026.xlsx", buf.getvalue())
        }, **mgr_headers)
        self.assertEqual(denied.status_code, 403)
        xlsx_file = SimpleUploadedFile(
            "mysuru_nov2026.xlsx",
            buf.getvalue(),
            content_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        )
        ok_res = self.client.post(
            "/api/datasets/import/",
            {"file": xlsx_file},
            **self._auth_header("superadmin"),
        )
        self.assertEqual(ok_res.status_code, 201, ok_res.content)
        self.assertEqual(ok_res.json()["rows_imported"], 1)

    def test_no_estimated_splits_or_conflicting_month_replacements(self):
        csv = (
            "Depot,Travel Date,Schedule,Source,Dest,Women,Paid,Total Passengers\n"
            "Harohalli,2027-01-01,T1,A,B,10,20,30\n"
            "Harohalli,2027-01-02,T1,A,B,11,20,31\n"
            "Harohalli,2027-01-01,T2,A,B,,,30\n"
            "Harohalli,2027-01-01,T3,A,B,10,20,31\n"
            "Harohalli,2027-01-01,T4,A,B,10.1,20,30\n"
        )
        result = import_transport_dataset(csv.encode(), file_name="check.csv")
        self.assertEqual(result["invalid_rows_rejected"], 4)
        self.assertEqual(result["rows_imported"], 1)
        self.assertEqual(PassengerRecord.objects.get(scch_no="T1", year=2027).total, 30)
        self.assertTrue(PassengerDemand.objects.filter(
            route__code="T1", year=2027, provenance="MANUAL_REPORT"
        ).exists())
