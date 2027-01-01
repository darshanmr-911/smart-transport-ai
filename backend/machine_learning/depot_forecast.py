"""Depot-level monthly passenger forecasts, compared against naive baselines.

Why depot level: the workbooks in `data/` hold official women/men totals for every month, but only one
real route sheet per depot. The other route-level months are synthetic, so they cannot validate a model.
This module reads the official totals from the `Summary` sheets and never touches the route rows.

How leakage is prevented:
- Every model receives a panel already cut at the forecast origin (see `_visible`), so it cannot see later months.
- One calendar cutoff separates validation from test for both depots, so no validation month is later than a test
  month. The model is chosen on validation months only.
- Prediction intervals are sized from validation errors, then their coverage is checked on the test months.
"""

from __future__ import annotations

import math
from collections.abc import Callable
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd
from sklearn.linear_model import Ridge
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler
from xgboost import XGBRegressor

TARGET_COLUMNS = {
    "total": "Official Total",
    "shakthi": "Official Women",
    "non_shakthi": "Official Men",
}
REFERENCE_MODEL = "Last month"
MIN_HISTORY = 6

Panel = dict[str, pd.Series]
Forecaster = Callable[[Panel, str, pd.Period], float]


def load_official_totals(data_dir: Path | str, target: str = "total") -> Panel:
    """Read each workbook's official monthly totals as {depot: series indexed by month}."""
    column = TARGET_COLUMNS[target]
    panel: Panel = {}
    for path in sorted(Path(data_dir).glob("*_Depot_Monthly_Passenger_Data_*.xlsx")):
        raw = pd.read_excel(path, sheet_name="Summary", header=None)
        header = raw.index[raw[0] == "Month"][0]
        table = raw.iloc[header + 1 :].set_axis(raw.iloc[header], axis=1)
        months = pd.to_datetime(table["Month"], format="%b-%Y", errors="coerce")
        table = table[months.notna()]  # drops the TOTAL and check rows
        series = pd.Series(
            table[column].astype(float).to_numpy(),
            index=pd.PeriodIndex(months.dropna(), freq="M"),
            name=target,
        ).sort_index()
        expected = pd.period_range(series.index[0], series.index[-1], freq="M")
        if not series.index.equals(expected):
            raise ValueError(f"{path.name}: official totals have missing or repeated months.")
        panel[path.name.split("_")[0]] = series
    if not panel:
        raise FileNotFoundError(f"No depot workbooks found in {data_dir}.")
    return panel


def _visible(panel: Panel, origin: pd.Period) -> Panel:
    """Return only what was known at the end of the origin month."""
    return {depot: series[series.index <= origin] for depot, series in panel.items()}


# Baselines ---------------------------------------------------------------------------------------


def last_month(panel: Panel, depot: str, target: pd.Period) -> float:
    return float(panel[depot].iloc[-1])


def three_month_mean(panel: Panel, depot: str, target: pd.Period) -> float:
    return float(panel[depot].iloc[-3:].mean())


def three_month_daily_rate(panel: Panel, depot: str, target: pd.Period) -> float:
    """Three-month mean per calendar day, scaled to the length of the target month."""
    recent = panel[depot].iloc[-3:]
    return float(recent.sum() / recent.index.days_in_month.to_numpy().sum() * target.days_in_month)


def exponential_smoothing(panel: Panel, depot: str, target: pd.Period) -> float:
    """Simple exponential smoothing, with alpha chosen by one-step error inside the visible history."""
    values = panel[depot].to_numpy()

    def run(alpha: float) -> tuple[float, float]:
        level, squared_error = values[0], 0.0
        for value in values[1:]:
            squared_error += (value - level) ** 2
            level += alpha * (value - level)
        return squared_error, level

    return float(min(run(alpha) for alpha in np.arange(0.1, 1.01, 0.1))[1])


# Learned models ----------------------------------------------------------------------------------


def _features(history: pd.Series, target: pd.Period) -> tuple[list[float], float]:
    """Scale-free features, so both depots can share one model. The scale is the three-month mean."""
    recent = history.iloc[-3:]
    scale = float(recent.mean())
    return [
        float(history.iloc[-1]) / scale,
        float(history.iloc[-2]) / scale,
        scale / float(history.iloc[-6:].mean()),
        target.days_in_month / float(recent.index.days_in_month.to_numpy().mean()),
    ], scale


def _pooled_model(build: Callable[[], Any]) -> Forecaster:
    """Fit one model on every past (origin, target) pair of both depots at the same horizon."""

    def forecast(panel: Panel, depot: str, target: pd.Period) -> float:
        horizon = (target - panel[depot].index[-1]).n
        rows, labels = [], []
        for series in panel.values():
            for position in range(3, len(series) - horizon + 1):
                label_month = series.index[position + horizon - 1]
                x, scale = _features(series.iloc[:position], label_month)
                rows.append(x)
                labels.append(float(series[label_month]) / scale)
        x, scale = _features(panel[depot], target)
        return float(build().fit(np.array(rows), np.array(labels)).predict(np.array([x]))[0]) * scale

    return forecast


MODELS: dict[str, Forecaster] = {
    REFERENCE_MODEL: last_month,
    "3-month mean": three_month_mean,
    "3-month daily rate": three_month_daily_rate,
    "Exponential smoothing": exponential_smoothing,
    "Ridge": _pooled_model(lambda: make_pipeline(StandardScaler(), Ridge(alpha=1.0))),
    "XGBoost": _pooled_model(
        lambda: XGBRegressor(n_estimators=60, max_depth=2, learning_rate=0.1, random_state=42, n_jobs=1, verbosity=0)
    ),
}


# Evaluation --------------------------------------------------------------------------------------


def backtest(panel: Panel, horizon: int = 1, test_months: int = 4) -> pd.DataFrame:
    """Rolling-origin forecasts for every model, labelled 'validation' or 'test' by target month.

    The test period starts `test_months` before the end of the depot whose records stop first.
    """
    test_start = min(series.index[-1] for series in panel.values()) - test_months + 1
    rows = []
    for depot, series in panel.items():
        if test_months < 1 or horizon < 1 or series.index[0] + MIN_HISTORY + horizon - 1 >= test_start:
            raise ValueError(f"{depot}: not enough months for horizon {horizon} and {test_months} test months.")
        for position in range(MIN_HISTORY + horizon - 1, len(series)):
            target = series.index[position]
            visible = _visible(panel, target - horizon)
            for name, model in MODELS.items():
                rows.append(
                    {
                        "depot": depot,
                        "month": target,
                        "split": "test" if target >= test_start else "validation",
                        "model": name,
                        "actual": float(series.iloc[position]),
                        "forecast": model(visible, depot, target),
                    }
                )
    frame = pd.DataFrame(rows)
    frame["error_pct"] = 100 * (frame["forecast"] - frame["actual"]) / frame["actual"]
    return frame


def score(frame: pd.DataFrame) -> pd.DataFrame:
    """MAE, MAPE, bias, and error saved compared with repeating last month's value."""
    table = (
        frame.assign(absolute=(frame["forecast"] - frame["actual"]).abs(), absolute_pct=frame["error_pct"].abs())
        .groupby("model", sort=False)
        .agg(
            n=("actual", "size"),
            mae=("absolute", "mean"),
            mape=("absolute_pct", "mean"),
            bias_pct=("error_pct", "mean"),
        )
    )
    table["skill_vs_last_month"] = 1 - table["mape"] / table.loc[REFERENCE_MODEL, "mape"]
    return table


def _interval_half_width(errors_pct: pd.Series, level: float) -> float:
    """Split-conformal half-width: the finite-sample quantile of absolute percentage errors."""
    ordered = np.sort(errors_pct.abs().to_numpy())
    rank = math.ceil((len(ordered) + 1) * level)
    if rank > len(ordered):
        raise ValueError(f"{len(ordered)} validation errors cannot support a {level:.0%} interval.")
    return float(ordered[rank - 1])


def evaluate_depot_forecasts(
    panel: Panel, horizon: int = 1, test_months: int = 4, level: float = 0.8
) -> dict[str, Any]:
    """Pick a model on validation months, score it on test months, then forecast `horizon` months past the data."""
    frame = backtest(panel, horizon, test_months)
    validation, test = frame[frame["split"] == "validation"], frame[frame["split"] == "test"]
    validation_scores, test_scores = score(validation), score(test)
    selected = str(validation_scores["mape"].idxmin())

    half_width = _interval_half_width(validation.loc[validation["model"] == selected, "error_pct"], level)
    chosen_test = test[test["model"] == selected]
    # Errors are measured relative to the actual value, so invert that relation to get the bounds.
    covered = chosen_test["error_pct"].abs() <= half_width

    forecasts = []
    for depot, series in panel.items():
        month = series.index[-1] + horizon
        point = MODELS[selected](_visible(panel, series.index[-1]), depot, month)
        forecasts.append(
            {
                "depot": depot,
                "month": str(month),
                "forecast": round(point),
                "low": round(point / (1 + half_width / 100)),
                "high": round(point / (1 - half_width / 100)),
            }
        )
    return {
        "horizon": horizon,
        "selected_model": selected,
        "validation": validation_scores,
        "test": test_scores,
        "interval_level": level,
        "interval_half_width_pct": half_width,
        "interval_test_coverage": float(covered.mean()),
        "forecasts": forecasts,
    }
