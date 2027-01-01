"""Tests for depot-level forecasts: official totals, leakage guards, and model selection."""

from io import StringIO

import pandas as pd
from django.conf import settings
from django.core.management import CommandError, call_command
from django.test import SimpleTestCase

from machine_learning.depot_forecast import (
    MODELS,
    backtest,
    evaluate_depot_forecasts,
    load_official_totals,
)


class DepotForecastTests(SimpleTestCase):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.panel = load_official_totals(settings.DATA_DIR)
        cls.frame = backtest(cls.panel)

    def test_reads_official_totals_rather_than_route_row_sums(self):
        self.assertEqual({d: len(s) for d, s in self.panel.items()}, {"Harohalli": 17, "Ramanagara": 19})
        # Printed totals on the depot sheets, copied from each workbook's Summary sheet.
        self.assertEqual(self.panel["Harohalli"].sum(), 11_494_046)
        self.assertEqual(self.panel["Ramanagara"].sum(), 25_507_996)
        # The October 2026 route rows add up to 1,368,399; the official total is higher.
        self.assertEqual(self.panel["Ramanagara"]["2026-10"], 1_379_508)

    def test_women_and_men_add_up_to_the_total(self):
        women = load_official_totals(settings.DATA_DIR, "shakthi")
        men = load_official_totals(settings.DATA_DIR, "non_shakthi")
        for depot, total in self.panel.items():
            pd.testing.assert_series_equal(women[depot] + men[depot], total, check_names=False)

    def test_changing_later_months_never_changes_an_earlier_forecast(self):
        cutoff = pd.Period("2026-03", freq="M")
        for horizon in (1, 3):
            tampered = {d: s.where(s.index <= cutoff, s * 10) for d, s in self.panel.items()}
            before, after = backtest(self.panel, horizon), backtest(tampered, horizon)
            known = before["month"] - horizon <= cutoff
            self.assertTrue(known.any() and not known.all())
            pd.testing.assert_series_equal(before.loc[known, "forecast"], after.loc[known, "forecast"])
            self.assertFalse(before.loc[~known, "forecast"].equals(after.loc[~known, "forecast"]))

    def test_every_validation_month_precedes_every_test_month(self):
        months = self.frame.groupby("split")["month"].agg(["min", "max"])
        self.assertLess(months.loc["validation", "max"], months.loc["test", "min"])

    def test_changing_test_months_never_changes_model_choice_or_interval_width(self):
        test_start = self.frame.loc[self.frame["split"] == "test", "month"].min()
        tampered = {d: s.where(s.index < test_start, s * 10) for d, s in self.panel.items()}
        before, after = evaluate_depot_forecasts(self.panel), evaluate_depot_forecasts(tampered)
        self.assertEqual(before["selected_model"], after["selected_model"])
        self.assertEqual(before["interval_half_width_pct"], after["interval_half_width_pct"])
        pd.testing.assert_frame_equal(before["validation"], after["validation"])
        self.assertFalse(before["test"].equals(after["test"]))

    def test_steady_demand_is_forecast_exactly_by_smoothing_baselines(self):
        months = pd.period_range("2025-01", periods=16, freq="M")
        frame = backtest({"Steady": pd.Series(1000.0, index=months)})
        steady = frame[frame["model"].isin(["Last month", "3-month mean", "Exponential smoothing"])]
        self.assertAlmostEqual(steady["error_pct"].abs().max(), 0.0)

    def test_command_reports_every_model_without_a_database(self):
        out = StringIO()
        call_command("evaluate_depot_forecast", stdout=out)
        for name in MODELS:
            self.assertIn(name, out.getvalue())
        self.assertIn("Ramanagara 2026-11", out.getvalue())
        with self.assertRaises(CommandError):
            call_command("evaluate_depot_forecast", horizon=12, stdout=StringIO())
