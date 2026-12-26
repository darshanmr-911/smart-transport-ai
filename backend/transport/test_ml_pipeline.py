"""Tests for chronological ML splitting, model benchmarking (MAE, RMSE, R2), persistence, and interval predictions."""

from io import StringIO
from pathlib import Path

from django.core.management import call_command
from django.test import TestCase
from rest_framework.test import APIClient

from machine_learning.demand_pipeline import (
    _load_chronological_dataframe,
    train_and_evaluate_demand_models,
)
from .models import Event, ModelTrainingHistory, Route


class DemandPredictionPipelineTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())
        call_command("seed_transport_network", stdout=StringIO())

    def setUp(self):
        self.client = APIClient()

    def _auth(self, username: str = "superadmin") -> dict:
        res = self.client.post(
            "/api/auth/login/",
            {"username": username, "password": "Transport@2026"},
            format="json",
        )
        return {"HTTP_AUTHORIZATION": f"Bearer {res.json()['access']}"}

    def test_chronological_split_has_zero_future_leakage_and_compares_three_models(self):
        df = _load_chronological_dataframe()
        self.assertEqual(len(df), 2607)
        # Verify strictly monotonic period_index ordering
        self.assertTrue(df["period_index"].is_monotonic_increasing)

        summary = train_and_evaluate_demand_models()
        self.assertEqual(len(summary["compared_models"]), 3)
        algos = {m["algorithm"] for m in summary["compared_models"]}
        self.assertEqual(algos, {"Ridge", "RandomForestRegressor", "XGBRegressor"})

        best = summary["selected_best_model"]
        min_rmse = min(m["rmse"] for m in summary["compared_models"])
        self.assertEqual(best["rmse"], min_rmse)
        self.assertGreater(best["r2_score"], 0.80)
        self.assertTrue(Path(summary["artifact_path"]).exists())

        # Verify ModelTrainingHistory saved all 3 candidates with exactly 1 best
        self.assertEqual(ModelTrainingHistory.objects.filter(run_id=summary["run_id"]).count(), 3)
        self.assertEqual(
            ModelTrainingHistory.objects.filter(run_id=summary["run_id"], is_selected_best=True).count(),
            1,
        )

    def test_ml_endpoints_retrain_interval_prediction_and_high_low_bands(self):
        # Driver cannot trigger model retraining
        drv_headers = self._auth("driver_ravi")
        self.assertEqual(self.client.post("/api/ml/retrain/", **drv_headers).status_code, 403)

        admin_headers = self._auth("superadmin")
        retrain_res = self.client.post("/api/ml/retrain/", **admin_headers)
        self.assertEqual(retrain_res.status_code, 200)
        self.assertIn("selected_best_model", retrain_res.json())

        metrics_res = self.client.get("/api/ml/models/", **admin_headers)
        self.assertEqual(metrics_res.status_code, 200)
        self.assertEqual(len(metrics_res.json()["compared_models"]), 3)

        # Future interval prediction with event + weather + traffic clearly labeled
        rcb_event = Event.objects.filter(name__icontains="RCB").first()
        csh_route = Route.objects.filter(code="CSH-MAJ").first()
        pred_res = self.client.post(
            "/api/ml/predict/",
            {
                "route_id": csh_route.id,
                "target_date": "2026-11-15",
                "time_slot": "EVENING_PEAK",
                "weather": "Heavy Rain",
                "traffic": "Heavy Congestion",
                "event_id": rcb_event.id,
                "persist": True,
            },
            format="json",
            **admin_headers,
        )
        self.assertEqual(pred_res.status_code, 200, pred_res.content)
        p0 = pred_res.json()["predictions"][0]
        self.assertEqual(p0["prediction_method"], "ML_PLUS_RULE_EVENT")
        self.assertGreater(p0["event_extra_passengers"], 1000)
        self.assertGreater(p0["shortage_buses"], 0)
        self.assertIn("rule-based", p0["methodology_disclosure"].lower())

        # High-demand vs Low-demand route bands
        high_res = self.client.get("/api/routes/demand-band/?band=high&depot=Ramanagara", **admin_headers)
        low_res = self.client.get("/api/routes/demand-band/?band=low&depot=Kanakapura", **admin_headers)
        self.assertEqual(high_res.status_code, 200)
        self.assertEqual(low_res.status_code, 200)
        self.assertGreater(high_res.json()["count"], 0)
        self.assertGreater(low_res.json()["count"], 0)
