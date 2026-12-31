"""Chronological ML Demand Prediction & Model Comparison Pipeline (Random Forest, XGBoost, Ridge).

Implements:
- Strict chronological train/test splitting (zero future data leakage).
- Lagged historical features computed strictly backward in time per (depot, scch_no).
- Model benchmarking across Ridge Regression, Random Forest, and XGBoost on MAE, RMSE, and R².
- Automatic best-model selection, joblib persistence, and ModelTrainingHistory logging.
- Future time-interval demand prediction with clearly labeled rule-based/simulation adjustments
  for event attendance, event start/end windows, day-of-week, weather, and traffic conditions.
"""

from __future__ import annotations

import calendar
import math
import uuid
from datetime import date, datetime
from pathlib import Path
from typing import Any

import joblib
import numpy as np
import pandas as pd
from django.conf import settings
from django.contrib.auth.models import User
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import RandomForestRegressor
from sklearn.linear_model import Ridge
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder, StandardScaler
from xgboost import XGBRegressor

from transport.models import (
    DemandLevelChoices,
    DemandPrediction,
    Depot,
    Event,
    ModelTrainingHistory,
    PassengerRecord,
    Route,
)

from .ml_engine import FESTIVAL_INTENSITY_BY_MONTH, MONTH_ABBR, WEATHER_PROFILES, normalize_weather

ARTIFACT_FILENAME = "best_demand_model.joblib"

DAY_OF_WEEK_FACTORS: dict[int, float] = {
    0: 1.07,  # Monday commuter peak
    1: 0.98,  # Tuesday
    2: 0.97,  # Wednesday
    3: 0.99,  # Thursday
    4: 1.09,  # Friday outbound surge
    5: 1.05,  # Saturday shopping/temple travel
    6: 0.93,  # Sunday
}

TIME_SLOT_SHARES: dict[str, tuple[float, str]] = {
    "MORNING_PEAK": (0.28, "06:30 - 10:30 Morning Commuter Peak"),
    "MIDDAY": (0.22, "10:30 - 16:00 Midday Off-Peak"),
    "EVENING_PEAK": (0.32, "16:00 - 20:30 Evening Return & Event Peak"),
    "NIGHT": (0.18, "20:30 - 23:30 Late Evening Dispersal"),
    "FULL_DAY": (1.00, "05:30 - 23:30 Full Operating Day"),
}

TRAFFIC_FACTORS: dict[str, dict[str, Any]] = {
    "Normal": {"demand_factor": 1.00, "turnaround_penalty": 1.00},
    "Moderate": {"demand_factor": 1.04, "turnaround_penalty": 1.08},
    "Heavy Congestion": {"demand_factor": 1.10, "turnaround_penalty": 1.18},
    "Gridlock / Event Dispersal": {"demand_factor": 1.16, "turnaround_penalty": 1.28},
}


def _artifact_path() -> Path:
    base = Path(getattr(settings, "ML_ARTIFACTS_DIR", Path(settings.BASE_DIR) / "machine_learning" / "artifacts"))
    base.mkdir(parents=True, exist_ok=True)
    return base / ARTIFACT_FILENAME


def _load_chronological_dataframe() -> pd.DataFrame:
    qs = PassengerRecord.objects.all().values(
        "depot",
        "month",
        "year",
        "month_no",
        "si_no",
        "scch_no",
        "origin",
        "destination",
        "route",
        "service_type",
        "inter_intra",
        "shakthi",
        "non_shakthi",
        "total",
        "route_group",
        "festivals_events",
        "data_type",
    )
    rows = list(qs)
    if not rows:
        return pd.DataFrame()

    df = pd.DataFrame(rows)
    df["period_index"] = df["year"].astype(int) * 12 + df["month_no"].astype(int)
    df = df.sort_values(["period_index", "depot", "scch_no"]).reset_index(drop=True)

    # Compute strictly backward-looking lags per (depot, scch_no) to prevent any future leakage
    grp = df.groupby(["depot", "scch_no"], sort=False)["total"]
    df["lag_1_total"] = grp.shift(1)
    df["lag_2_total"] = grp.shift(2)
    df["rolling_3_mean"] = df.groupby(["depot", "scch_no"], sort=False)["lag_1_total"].transform(
        lambda s: s.rolling(window=3, min_periods=1).mean()
    )

    # For initial rows without prior route history, fall back only to earliest available training median later
    df["has_festival"] = df["festivals_events"].astype(str).str.strip().ne("").astype(int)
    df["sin_month"] = np.sin(2.0 * np.pi * df["month_no"].astype(int) / 12.0)
    df["cos_month"] = np.cos(2.0 * np.pi * df["month_no"].astype(int) / 12.0)
    df["festival_intensity"] = df["month_no"].map(
        lambda m: FESTIVAL_INTENSITY_BY_MONTH.get(int(m), 1.0)
    )
    df["year_offset"] = df["year"].astype(int) - 2025
    return df


FEATURE_CAT_COLS = ["depot", "scch_no", "service_type", "inter_intra", "route_group"]
FEATURE_NUM_COLS = [
    "month_no",
    "year_offset",
    "sin_month",
    "cos_month",
    "has_festival",
    "festival_intensity",
    "lag_1_total",
    "lag_2_total",
    "rolling_3_mean",
]


def _impute_lags_without_leakage(
    train_df: pd.DataFrame,
    test_df: pd.DataFrame,
) -> tuple[pd.DataFrame, pd.DataFrame, float]:
    """Fill initial NaN lag values using ONLY training-set statistics (strictly zero test leakage)."""
    train_copy = train_df.copy()
    test_copy = test_df.copy()

    train_global_median = float(train_copy["total"].median()) if not train_copy.empty else 12000.0
    train_depot_medians = train_copy.groupby("depot")["total"].median().to_dict()

    for frame in (train_copy, test_copy):
        fallback = frame["depot"].map(lambda d: train_depot_medians.get(d, train_global_median))
        for col in ("lag_1_total", "lag_2_total", "rolling_3_mean"):
            frame[col] = frame[col].fillna(fallback).astype(float)

    return train_copy, test_copy, train_global_median


def train_and_evaluate_demand_models(trained_by: User | None = None) -> dict[str, Any]:
    """Benchmark Ridge, Random Forest, and XGBoost on a chronological holdout split and persist best model."""
    df = _load_chronological_dataframe()
    if df.empty or len(df) < 20:
        raise ValueError("Insufficient historical passenger records to train demand prediction models.")

    unique_periods = sorted(df["period_index"].unique())
    if len(unique_periods) >= 5:
        split_idx = max(1, int(round(len(unique_periods) * 0.78)))
        split_idx = min(split_idx, len(unique_periods) - 2)
        cutoff_period = unique_periods[split_idx]
        train_raw = df[df["period_index"] < cutoff_period].copy()
        test_raw = df[df["period_index"] >= cutoff_period].copy()
    else:
        cutoff_row = max(1, int(len(df) * 0.8))
        train_raw = df.iloc[:cutoff_row].copy()
        test_raw = df.iloc[cutoff_row:].copy()

    # Guaranteestrict chronological invariant: max(train period) < min(test period) when multi-period
    if len(unique_periods) >= 2:
        assert int(train_raw["period_index"].max()) < int(test_raw["period_index"].min())

    train_df, test_df, train_median = _impute_lags_without_leakage(train_raw, test_raw)

    X_train = train_df[FEATURE_CAT_COLS + FEATURE_NUM_COLS]
    y_train = train_df["total"].astype(float).values
    X_test = test_df[FEATURE_CAT_COLS + FEATURE_NUM_COLS]
    y_test = test_df["total"].astype(float).values

    train_start = f"{MONTH_ABBR[int(train_df.iloc[0]['month_no'])]}-{int(train_df.iloc[0]['year'])}"
    train_end = f"{MONTH_ABBR[int(train_df.iloc[-1]['month_no'])]}-{int(train_df.iloc[-1]['year'])}"
    test_start = f"{MONTH_ABBR[int(test_df.iloc[0]['month_no'])]}-{int(test_df.iloc[0]['year'])}"
    test_end = f"{MONTH_ABBR[int(test_df.iloc[-1]['month_no'])]}-{int(test_df.iloc[-1]['year'])}"
    train_period_label = f"{train_start} to {train_end}"
    test_period_label = f"{test_start} to {test_end}"

    candidates: list[tuple[str, str, Any, dict[str, Any]]] = [
        (
            "Ridge Regression Baseline",
            "Ridge",
            Ridge(alpha=2.0),
            {"alpha": 2.0},
        ),
        (
            "Random Forest Regressor",
            "RandomForestRegressor",
            RandomForestRegressor(
                n_estimators=140,
                max_depth=18,
                min_samples_leaf=2,
                random_state=42,
                n_jobs=1,
            ),
            {"n_estimators": 140, "max_depth": 18, "min_samples_leaf": 2},
        ),
        (
            "XGBoost Gradient Boosting",
            "XGBRegressor",
            XGBRegressor(
                n_estimators=180,
                max_depth=6,
                learning_rate=0.06,
                subsample=0.85,
                colsample_bytree=0.85,
                random_state=42,
                n_jobs=1,
                verbosity=0,
            ),
            {"n_estimators": 180, "max_depth": 6, "learning_rate": 0.06},
        ),
    ]

    run_id = f"MLRUN-{datetime.now():%Y%m%d%H%M%S}-{uuid.uuid4().hex[:6].upper()}"
    evaluated: list[dict[str, Any]] = []
    fitted_pipelines: dict[str, Pipeline] = {}

    for display_name, algo_key, estimator, hyperparams in candidates:
        prep = ColumnTransformer(
            transformers=[
                ("cat", OneHotEncoder(handle_unknown="ignore"), FEATURE_CAT_COLS),
                ("num", StandardScaler(), FEATURE_NUM_COLS),
            ]
        )
        pipe = Pipeline([("preprocessor", prep), ("estimator", estimator)])
        pipe.fit(X_train, y_train)
        preds = np.maximum(0.0, pipe.predict(X_test))

        mae = float(mean_absolute_error(y_test, preds))
        rmse = float(math.sqrt(mean_squared_error(y_test, preds)))
        r2 = float(r2_score(y_test, preds))

        fitted_pipelines[display_name] = pipe
        evaluated.append(
            {
                "model_name": display_name,
                "algorithm": algo_key,
                "mae": round(mae, 2),
                "rmse": round(rmse, 2),
                "r2_score": round(r2, 4),
                "hyperparameters": hyperparams,
            }
        )

    # Select best model by lowest holdout RMSE (tie-break by highest R²)
    evaluated.sort(key=lambda item: (item["rmse"], -item["r2_score"]))
    best_entry = evaluated[0]
    best_name = best_entry["model_name"]

    # Refit winning architecture on full chronological history for future-month deployment while preserving holdout metrics
    full_imputed, _, _ = _impute_lags_without_leakage(df, df.iloc[:0])
    X_full = full_imputed[FEATURE_CAT_COLS + FEATURE_NUM_COLS]
    y_full = full_imputed["total"].astype(float).values
    best_pipeline = fitted_pipelines[best_name]
    best_pipeline.fit(X_full, y_full)

    # Snapshot per-(depot, scch_no) latest lag state for fast future inference
    latest_route_lags: dict[str, dict[str, float]] = {}
    for (dep_name, scch), sub in full_imputed.groupby(["depot", "scch_no"], sort=False):
        tail_vals = list(sub["total"].astype(float).values[-3:])
        latest_route_lags[f"{dep_name}::{scch}"] = {
            "lag_1_total": tail_vals[-1],
            "lag_2_total": tail_vals[-2] if len(tail_vals) >= 2 else tail_vals[-1],
            "rolling_3_mean": float(np.mean(tail_vals)),
            "shakthi_ratio": float(sub["shakthi"].sum() / max(1.0, sub["total"].sum())),
        }

    artifact_file = _artifact_path()
    bundle = {
        "run_id": run_id,
        "best_model_name": best_name,
        "best_algorithm": best_entry["algorithm"],
        "metrics": best_entry,
        "all_models": evaluated,
        "train_period": train_period_label,
        "test_period": test_period_label,
        "train_rows": len(train_df),
        "test_rows": len(test_df),
        "train_median": train_median,
        "feature_columns": FEATURE_CAT_COLS + FEATURE_NUM_COLS,
        "latest_route_lags": latest_route_lags,
        "pipeline": best_pipeline,
        "trained_at": datetime.now().isoformat(),
    }
    from tempfile import TemporaryDirectory
    with TemporaryDirectory(dir=artifact_file.parent) as folder:
        pending = Path(folder) / "model.joblib"
        joblib.dump(bundle, pending)
        joblib.load(pending)
        pending.replace(artifact_file)

    provenance_note = (
        "Trained on depot route sheets (Ramanagara Oct-2026 & Harohalli Aug-2026 actual route-wise sheets + "
        "official monthly-reconciled synthetic sheets). Event-attendance & sub-daily crowd multipliers are "
        "rule-based adjustments clearly separated from monthly ML metrics."
    )

    # Clear prior best flags and log all 3 models into ModelTrainingHistory
    ModelTrainingHistory.objects.filter(is_selected_best=True).update(is_selected_best=False)
    for item in evaluated:
        is_best = item["model_name"] == best_name
        item["is_selected_best"] = is_best
        ModelTrainingHistory.objects.create(
            run_id=run_id,
            model_name=item["model_name"],
            algorithm=item["algorithm"],
            is_selected_best=is_best,
            split_strategy="Chronological Holdout Split (train_period < test_period, zero leakage)",
            train_rows=len(train_df),
            test_rows=len(test_df),
            train_period_label=train_period_label,
            test_period_label=test_period_label,
            mae=item["mae"],
            rmse=item["rmse"],
            r2_score=item["r2_score"],
            feature_columns_json=FEATURE_CAT_COLS + FEATURE_NUM_COLS,
            hyperparameters_json=item["hyperparameters"],
            artifact_path=str(artifact_file) if is_best else "",
            data_provenance_note=provenance_note,
            trained_by=trained_by,
        )

    return {
        "run_id": run_id,
        "split_strategy": "Chronological Holdout Split (No Future Leakage)",
        "train_period": train_period_label,
        "test_period": test_period_label,
        "train_rows": len(train_df),
        "test_rows": len(test_df),
        "selected_best_model": best_entry,
        "compared_models": evaluated,
        "artifact_path": str(artifact_file),
        "data_provenance_note": provenance_note,
    }


def load_or_train_best_bundle() -> dict[str, Any]:
    path = _artifact_path()
    if path.exists():
        try:
            return joblib.load(path)
        except Exception:
            pass
    return {"best_model_name": "Untrained", "latest_route_lags": {}}


def classify_route_demand_level(daily_passengers: int) -> str:
    if daily_passengers >= 650:
        return DemandLevelChoices.VERY_HIGH
    if daily_passengers >= 450:
        return DemandLevelChoices.HIGH
    if daily_passengers >= 280:
        return DemandLevelChoices.MEDIUM
    return DemandLevelChoices.LOW


def predict_route_interval_demand(
    route: Route,
    *,
    target_date: date | None = None,
    time_slot: str = "FULL_DAY",
    weather: str = "Normal",
    traffic: str = "Normal",
    is_holiday: bool = False,
    festival_active: bool = False,
    event: Event | None = None,
    manual_crowd_override: int | None = None,
    persist: bool = False,
    is_simulation: bool = False,
    bundle: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Predict passenger demand and required/shortage/surplus buses for a route & future time interval."""
    t_date = target_date or date.today()
    slot_key = time_slot if time_slot in TIME_SLOT_SHARES else "FULL_DAY"
    slot_share, slot_label = TIME_SLOT_SHARES[slot_key]
    weather_key = normalize_weather(weather)
    w_profile = WEATHER_PROFILES[weather_key]
    t_profile = TRAFFIC_FACTORS.get(traffic, TRAFFIC_FACTORS["Normal"])

    if bundle is None and PassengerRecord.objects.exists():
        bundle = load_or_train_best_bundle()

    days_in_month = calendar.monthrange(t_date.year, t_date.month)[1]
    lag_key = f"{route.depot.name}::{route.code}"

    if bundle and lag_key in bundle["latest_route_lags"]:
        lags = bundle["latest_route_lags"][lag_key]
        X_one = pd.DataFrame(
            [
                {
                    "depot": route.depot.name,
                    "scch_no": route.code,
                    "service_type": route.service_type,
                    "inter_intra": route.inter_intra,
                    "route_group": route.route_group,
                    "month_no": t_date.month,
                    "year_offset": t_date.year - 2025,
                    "sin_month": math.sin(2.0 * math.pi * t_date.month / 12.0),
                    "cos_month": math.cos(2.0 * math.pi * t_date.month / 12.0),
                    "has_festival": 1 if (festival_active or is_holiday or event) else 0,
                    "festival_intensity": FESTIVAL_INTENSITY_BY_MONTH.get(t_date.month, 1.0),
                    "lag_1_total": lags["lag_1_total"],
                    "lag_2_total": lags["lag_2_total"],
                    "rolling_3_mean": lags["rolling_3_mean"],
                }
            ]
        )
        monthly_ml_pred = float(max(0.0, bundle["pipeline"].predict(X_one)[0]))
        model_used = bundle["best_model_name"]
    else:
        # Route outside the 2 historical Excel workbooks (e.g., Kanakapura / Mysuru / Stadium Metro routes):
        # Estimate baseline from scheduled buses * capacity * trips * 0.72 standard load factor
        daily_sched_cap = (
            route.scheduled_buses * route.bus_capacity * max(1, route.trips_per_bus_per_day) * 0.72
        )
        monthly_ml_pred = daily_sched_cap * days_in_month
        model_used = (
            f"{bundle['best_model_name']} + Scheduled Capacity Baseline"
            if bundle
            else "Scheduled Capacity Baseline"
        )

    baseline_daily = monthly_ml_pred / max(1, days_in_month)
    baseline_interval = int(round(baseline_daily * slot_share))

    # Contextual adjustments (clearly labeled when event/holiday/weather/traffic rules apply)
    dow_factor = DAY_OF_WEEK_FACTORS.get(t_date.weekday(), 1.0)
    holiday_factor = 1.12 if is_holiday else 1.0
    festival_factor = 1.18 if festival_active else 1.0
    weather_factor = float(w_profile["demand_multiplier"])
    traffic_factor = float(t_profile["demand_factor"])

    event_extra_passengers = 0
    if event is not None:
        split_map = event.destination_split_json or {}
        matched_share = 0.0
        for corridor_label, share in split_map.items():
            if (
                corridor_label.lower() in route.name.lower()
                or route.destination.lower() in corridor_label.lower()
            ):
                matched_share = float(share)
                break
        active_crowd = event.current_crowd_estimate or int(event.expected_attendance * 0.25)
        if matched_share > 0:
            event_extra_passengers = int(round(active_crowd * matched_share))
        else:
            baseline_interval = int(round(baseline_interval * max(1.0, event.surge_multiplier)))

    combined_multiplier = round(
        dow_factor * holiday_factor * festival_factor * weather_factor * traffic_factor,
        4,
    )

    if manual_crowd_override is not None and manual_crowd_override >= 0:
        predicted_passengers = int(manual_crowd_override)
        method = "SIMULATION" if is_simulation else "ML_PLUS_RULE_EVENT"
    else:
        predicted_passengers = int(round(baseline_interval * combined_multiplier)) + event_extra_passengers
        method = (
            "ML_PLUS_RULE_EVENT"
            if (event is not None or festival_active or is_holiday or weather_key != "Normal" or traffic != "Normal")
            else "ML_MODEL"
        )

    # Required buses calculation considering bus capacity, available trips in window, and turnaround penalty
    trips_in_window = (
        max(1, int(round(route.trips_per_bus_per_day * slot_share)))
        if slot_key != "EVENING_PEAK" or event is None
        else 1
    )
    effective_capacity_per_bus = max(
        20.0,
        (route.bus_capacity * trips_in_window) / (w_profile["turnaround_penalty"] * t_profile["turnaround_penalty"]),
    )
    raw_required = math.ceil(predicted_passengers / effective_capacity_per_bus) if predicted_passengers > 0 else 0
    required_buses = max(route.min_buses_required, raw_required)
    existing_buses = route.scheduled_buses
    shortage_buses = max(0, required_buses - existing_buses)
    # Surplus never violates route.min_buses_required
    max_releasable = max(0, existing_buses - route.min_buses_required)
    surplus_buses = min(max_releasable, max(0, existing_buses - required_buses))

    equivalent_daily = int(round(predicted_passengers / max(0.15, slot_share)))
    demand_level = classify_route_demand_level(equivalent_daily)

    disclosure = (
        "ML baseline evaluated with chronological train/test split; event/crowd/weather/traffic surge "
        "components are clearly labeled rule-based adjustments (no unverified event ML accuracy claimed)."
        if method != "ML_MODEL"
        else "Chronologically validated ML route demand prediction."
    )

    if persist:
        DemandPrediction.objects.create(
            depot=route.depot,
            route=route,
            event=event,
            target_date=t_date,
            time_slot=slot_key,
            year=t_date.year,
            month_no=t_date.month,
            baseline_ml_passengers=baseline_interval,
            predicted_passengers=predicted_passengers,
            adjustment_factor=combined_multiplier,
            prediction_method=method,
            model_used=model_used,
            weather_condition=weather_key,
            traffic_condition=traffic,
            demand_level=demand_level,
            required_buses=required_buses,
            existing_buses=existing_buses,
            shortage_buses=shortage_buses,
            surplus_buses=surplus_buses,
            confidence_note=disclosure,
            is_simulation=is_simulation,
        )

    return {
        "route_id": route.id,
        "route_code": route.code,
        "route_name": route.name,
        "depot_id": route.depot_id,
        "depot_name": route.depot.name,
        "service_type": route.service_type,
        "origin": route.origin,
        "destination": route.destination,
        "origin_lat": route.origin_lat,
        "origin_lng": route.origin_lng,
        "destination_lat": route.destination_lat,
        "destination_lng": route.destination_lng,
        "target_date": t_date.isoformat(),
        "day_of_week": calendar.day_name[t_date.weekday()],
        "time_slot": slot_key,
        "time_slot_label": slot_label,
        "weather": weather_key,
        "traffic": traffic,
        "baseline_ml_passengers": baseline_interval,
        "event_extra_passengers": event_extra_passengers,
        "predicted_passengers": predicted_passengers,
        "adjustment_factor": combined_multiplier,
        "prediction_method": method,
        "model_used": model_used,
        "demand_level": demand_level,
        "bus_capacity": route.bus_capacity,
        "min_buses_required": route.min_buses_required,
        "existing_buses": existing_buses,
        "required_buses": required_buses,
        "shortage_buses": shortage_buses,
        "surplus_buses": surplus_buses,
        "methodology_disclosure": disclosure,
    }
