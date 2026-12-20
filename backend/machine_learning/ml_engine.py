"""AI/ML Demand Prediction, Weather Adjustment, Festival Surge & Bus Allocation Engine."""

from __future__ import annotations

import calendar
import math
from typing import Any

import numpy as np
import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import RandomForestRegressor
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder

from transport.models import DepotChoices, DepotFleet, LiveBusOccupancy, PassengerRecord

MONTH_ABBR = [
    "",
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec",
]

MONTH_FULL = [
    "",
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
]

DAILY_CAPACITY_PER_BUS = 460  # ~9.2 single trips/day * 50 seats average capacity

WEATHER_PROFILES: dict[str, dict[str, Any]] = {
    "Normal": {
        "condition": "Normal",
        "demand_multiplier": 1.00,
        "turnaround_penalty": 1.00,
        "expected_delay_mins": 0,
        "severity": "Low",
        "advisory": "Clear weather conditions. Normal schedule turnaround and headway across all corridors.",
    },
    "Heavy Rain": {
        "condition": "Heavy Rain",
        "demand_multiplier": 1.14,
        "turnaround_penalty": 1.08,
        "expected_delay_mins": 20,
        "severity": "High",
        "advisory": "Heavy Rain Alert: +14% public bus ridership shift from two-wheelers; expect 15-25 min delays on Bengaluru-Mysuru & Kanakapura corridors.",
    },
    "Extreme Heat": {
        "condition": "Extreme Heat",
        "demand_multiplier": 1.07,
        "turnaround_penalty": 1.03,
        "expected_delay_mins": 8,
        "severity": "Medium",
        "advisory": "Extreme Heat Advisory: +7% daytime transit demand surge; prioritize shaded bay dispatch and Express services.",
    },
    "Bad Weather": {
        "condition": "Bad Weather",
        "demand_multiplier": 1.18,
        "turnaround_penalty": 1.12,
        "expected_delay_mins": 30,
        "severity": "Critical",
        "advisory": "Severe Bad Weather Warning: +18% emergency transit surge and slower speeds (25-35 min delays); deploy reserve fleet immediately.",
    },
}

FESTIVAL_INTENSITY_BY_MONTH: dict[int, float] = {
    1: 1.12,  # New Year & Makara Sankranti
    2: 0.98,  # Maha Shivaratri
    3: 1.08,  # Ugadi
    4: 1.14,  # Bengaluru Karaga / Rama Navami / Hanuman Jayanthi
    5: 1.11,  # Summer Vacation & Madduramma / Local Maramma Jathres
    6: 1.09,  # Harohalli & Kanakapura Maramma Jathre / Bakrid
    7: 1.07,  # Ramanagara Chamundeshwari Karaga / Ashada Shukravara
    8: 1.13,  # Varamahalakshmi / Independence Day / Ganesha Chaturthi / College Reopening
    9: 1.12,  # Sharada Navaratri & Inter-College Sports
    10: 1.24,  # Mysuru Dasara / Ayudha Pooja / Bombe Habba / Deepavali
    11: 1.15,  # Deepavali Return / Kannada Rajyotsava / Kadalekai Parishe
    12: 1.11,  # Christmas / Vaikuntha Ekadashi / Year-End Rush
}

MONTH_PEAK_FESTIVAL_DAYS: dict[int, list[tuple[int, str]]] = {
    1: [(1, "New Year Transit Rush"), (14, "Makara Sankranti"), (15, "Kengal Anjaneya Rathotsava"), (26, "Republic Day")],
    2: [(15, "Maha Shivaratri Pilgrimage"), (22, "Weekend Corridor Peak")],
    3: [(19, "Ugadi Eve Homebound Rush"), (20, "Ugadi Festival"), (28, "Sri Rama Navami")],
    4: [(2, "Bengaluru Karaga Peak"), (12, "Hanuman Jayanthi & Maralavadi Jathre"), (19, "Weekend Surge")],
    5: [(10, "Madduramma Jathre"), (12, "Buddha Poornima"), (24, "Summer Vacation Peak")],
    6: [(7, "Bakrid"), (14, "Harohalli & Kanakapura Maramma Jathre"), (21, "Jagannath Rath Yatra")],
    7: [(15, "Ramanagara Chamundeshwari Karaga"), (17, "Ashada Shukravara Gowdagere"), (26, "Monsoon Jathre")],
    8: [(15, "Independence Day Long Weekend"), (21, "Varamahalakshmi Vrata"), (27, "Ganesha Chaturthi")],
    9: [(5, "Inter-University Sports & College Fest"), (22, "Sharada Navaratri Start"), (28, "Gowdagere Navaratri")],
    10: [(18, "Channapatna Bombe Habba"), (20, "Ayudha Pooja & Mysuru Dasara"), (21, "Vijayadashami & Deepavali Eve"), (29, "Deepavali Return Rush")],
    11: [(1, "Kannada Rajyotsava"), (8, "Deepavali Post-Holiday Peak"), (18, "Kadalekai Parishe Bengaluru")],
    12: [(24, "Christmas Eve Rush"), (25, "Christmas Holiday"), (29, "Vaikuntha Ekadashi"), (31, "New Year's Eve Surge")],
}

CATALOG_EVENTS: list[dict[str, Any]] = [
    {
        "id": "evt-dasara",
        "name": "Mysuru Dasara, Ayudha Pooja & Bombe Habba",
        "category": "Major State Festival",
        "month_no": 10,
        "date_window": "Oct 18 - Oct 22, 2026",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 28.5,
        "route_keywords": ["MYSURU", "CHANNAPATNA", "BENGALURU", "MANDYA", "KBS"],
        "description": "Massive corridor surge across Bengaluru-Ramanagara-Channapatna-Mysuru highway for Dasara & Bombe Habba.",
    },
    {
        "id": "evt-deepavali",
        "name": "Deepavali (Diwali) Homebound & Return Surge",
        "category": "Major Festival",
        "month_no": 11,
        "date_window": "Oct 29 - Nov 04, 2026",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 25.0,
        "route_keywords": ["BENGALURU", "KANAKAPURA", "KR MARKET", "BANASHANKARI", "MAGADI"],
        "description": "Multi-day family travel surge connecting Bengaluru terminals (KBS, KR Market, Banashankari) with taluk headquarters.",
    },
    {
        "id": "evt-maramma",
        "name": "Harohalli & Kanakapura Maramma Jathre",
        "category": "Regional Temple Jathre",
        "month_no": 6,
        "date_window": "Jun 12 - Jun 16, 2026",
        "depots": [DepotChoices.HAROHALLI, DepotChoices.RAMANAGARA],
        "base_surge_pct": 23.5,
        "route_keywords": ["HAROHALLI", "KANAKAPURA", "MARALAVADI", "KODIHALLI", "SATHNUR"],
        "description": "High rural & Shakthi pilgrimage demand across Harohalli, Kanakapura, and Maralavadi feeder routes.",
    },
    {
        "id": "evt-karaga",
        "name": "Bengaluru & Ramanagara Chamundeshwari Karaga",
        "category": "Cultural & Heritage Festival",
        "month_no": 7,
        "date_window": "Jul 14 - Jul 17, 2026",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 21.0,
        "route_keywords": ["RAMANAGARA", "KR MARKET", "BIDADI", "CHANNAPATNA", "GOWDAGERE"],
        "description": "Evening and early-morning crowd surge into Ramanagara town and KR Market corridors during Karaga processions.",
    },
    {
        "id": "evt-sankranti",
        "name": "Makara Sankranti & Kengal Anjaneya Rathotsava",
        "category": "Harvest & Temple Festival",
        "month_no": 1,
        "date_window": "Jan 14 - Jan 17, 2026",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 19.5,
        "route_keywords": ["CHANNAPATNA", "MANDYA", "BENGALURU", "KANAKAPURA", "HAROHALLI"],
        "description": "Harvest festival travel combined with Kengal Anjaneya Swamy car festival devotees along NH-275.",
    },
    {
        "id": "evt-ugadi",
        "name": "Ugadi New Year & Sri Rama Navami",
        "category": "State Festival",
        "month_no": 3,
        "date_window": "Mar 19 - Mar 28, 2026",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 18.0,
        "route_keywords": ["RAMANAGARA", "HAROHALLI", "KANAKAPURA", "MAGADI", "BENGALURU"],
        "description": "Pre-festival shopping and hometown travel wave across both intra-district and Bengaluru routes.",
    },
    {
        "id": "evt-college-sports",
        "name": "University Admissions & Inter-College Sports Meet",
        "category": "College & Sports Event",
        "month_no": 9,
        "date_window": "Sep 04 - Sep 09, 2026",
        "depots": [DepotChoices.HAROHALLI, DepotChoices.RAMANAGARA],
        "base_surge_pct": 16.5,
        "route_keywords": ["HAROHALLI", "BANASHANKARI", "BIDADI", "RAMANAGARA", "KENGERI"],
        "description": "Peak student & spectator commute serving DSU Harohalli Campus, Govt Engineering College Ramanagara, and Bidadi industrial belt.",
    },
    {
        "id": "evt-christmas",
        "name": "Christmas & Year-End Holiday Travel",
        "category": "National Holiday",
        "month_no": 12,
        "date_window": "Dec 24 - Dec 27, 2026",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 15.5,
        "route_keywords": ["BENGALURU", "MYSURU", "BANASHANKARI", "KBS", "INFANTRY"],
        "description": "Long-weekend tourist and family leisure transit spike along Mysuru Road and Kanakapura Road.",
    },
    {
        "id": "evt-newyear",
        "name": "New Year's Eve & Jan 1 Commuter Surge",
        "category": "New Year Event",
        "month_no": 12,
        "date_window": "Dec 31, 2026 - Jan 02, 2027",
        "depots": [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI],
        "base_surge_pct": 17.5,
        "route_keywords": ["BENGALURU", "BIDADI", "HAROHALLI", "RAMANAGARA", "BANASHANKARI"],
        "description": "Late-evening and next-day holiday travel surge connecting Bengaluru metro stations with Ramanagara & Harohalli.",
    },
]


def normalize_depot(depot: str | None) -> str:
    if not depot:
        return "All"
    cleaned = depot.strip()
    if cleaned.lower() in ("all", "all depots", "both"):
        return "All"
    if cleaned.lower() == "ramanagara":
        return DepotChoices.RAMANAGARA
    if cleaned.lower() == "harohalli":
        return DepotChoices.HAROHALLI
    return "All"


def normalize_weather(weather: str | None) -> str:
    if not weather:
        return "Normal"
    for key in WEATHER_PROFILES:
        if key.lower() == weather.strip().lower():
            return key
    return "Normal"


def classify_demand_badge(monthly_total: int, thresholds: tuple[int, int, int] = (10500, 14500, 19500)) -> str:
    low_t, med_t, high_t = thresholds
    if monthly_total >= high_t:
        return "Very High"
    if monthly_total >= med_t:
        return "High"
    if monthly_total >= low_t:
        return "Medium"
    return "Low"


class DemandPredictionEngine:
    """Scikit-Learn Random Forest demand predictor with caching over SQLite data."""

    _cached_record_count: int = -1
    _shakthi_pipeline: Pipeline | None = None
    _non_shakthi_pipeline: Pipeline | None = None
    _route_catalog_df: pd.DataFrame | None = None
    _full_df: pd.DataFrame | None = None

    @classmethod
    def _build_features(cls, df: pd.DataFrame) -> pd.DataFrame:
        feats = pd.DataFrame()
        feats["depot"] = df["depot"].astype(str)
        feats["scch_no"] = df["scch_no"].astype(str)
        feats["route"] = df["route"].astype(str)
        feats["service_type"] = df["service_type"].astype(str)
        feats["inter_intra"] = df["inter_intra"].astype(str)
        feats["route_group"] = df["route_group"].astype(str)
        feats["month_no"] = df["month_no"].astype(int)
        feats["year_offset"] = df["year"].astype(int) - 2025
        feats["sin_month"] = np.sin(2 * np.pi * feats["month_no"] / 12.0)
        feats["cos_month"] = np.cos(2 * np.pi * feats["month_no"] / 12.0)
        feats["festival_intensity"] = feats["month_no"].map(
            lambda m: FESTIVAL_INTENSITY_BY_MONTH.get(int(m), 1.0)
        )
        return feats

    @classmethod
    def ensure_trained(cls) -> None:
        current_count = PassengerRecord.objects.count()
        if (
            current_count > 0
            and cls._cached_record_count == current_count
            and cls._shakthi_pipeline is not None
            and cls._non_shakthi_pipeline is not None
            and cls._route_catalog_df is not None
        ):
            return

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
            cls._cached_record_count = 0
            cls._full_df = pd.DataFrame()
            cls._route_catalog_df = pd.DataFrame()
            return

        df = pd.DataFrame(rows)
        cls._full_df = df

        # Latest unique route catalog per (depot, si_no, scch_no)
        sorted_df = df.sort_values(["year", "month_no"])
        cls._route_catalog_df = (
            sorted_df.groupby(["depot", "si_no", "scch_no"], as_index=False)
            .last()[
                [
                    "depot",
                    "si_no",
                    "scch_no",
                    "origin",
                    "destination",
                    "route",
                    "service_type",
                    "inter_intra",
                    "route_group",
                ]
            ]
            .sort_values(["depot", "si_no"])
            .reset_index(drop=True)
        )

        X = cls._build_features(df)
        cat_cols = ["depot", "scch_no", "route", "service_type", "inter_intra", "route_group"]
        num_cols = ["month_no", "year_offset", "sin_month", "cos_month", "festival_intensity"]

        def make_pipeline() -> Pipeline:
            preprocessor = ColumnTransformer(
                transformers=[
                    ("cat", OneHotEncoder(handle_unknown="ignore"), cat_cols),
                    ("num", "passthrough", num_cols),
                ]
            )
            model = RandomForestRegressor(
                n_estimators=75,
                max_depth=18,
                random_state=42,
                n_jobs=-1,
            )
            return Pipeline([("prep", preprocessor), ("rf", model)])

        shakthi_pipe = make_pipeline()
        non_shakthi_pipe = make_pipeline()

        shakthi_pipe.fit(X, df["shakthi"].values)
        non_shakthi_pipe.fit(X, df["non_shakthi"].values)

        cls._shakthi_pipeline = shakthi_pipe
        cls._non_shakthi_pipeline = non_shakthi_pipe
        cls._cached_record_count = current_count

    @classmethod
    def predict_routes_for_month(
        cls,
        year: int = 2026,
        month_no: int = 10,
        depot: str = "All",
        service_type: str = "All",
        weather: str = "Normal",
    ) -> pd.DataFrame:
        """Predict or retrieve route-level ridership for a given month, depot, service_type, and weather."""
        cls.ensure_trained()
        if cls._route_catalog_df is None or cls._route_catalog_df.empty:
            return pd.DataFrame()

        depot_norm = normalize_depot(depot)
        weather_norm = normalize_weather(weather)
        w_mult = WEATHER_PROFILES[weather_norm]["demand_multiplier"]

        catalog = cls._route_catalog_df.copy()
        if depot_norm != "All":
            catalog = catalog[catalog["depot"] == depot_norm].copy()
        if service_type and service_type.lower() != "all":
            catalog = catalog[
                catalog["service_type"].str.lower() == service_type.strip().lower()
            ].copy()

        if catalog.empty:
            return pd.DataFrame()

        catalog["year"] = int(year)
        catalog["month_no"] = int(month_no)
        X_pred = cls._build_features(catalog)

        pred_shakthi = np.maximum(
            0, np.round(cls._shakthi_pipeline.predict(X_pred)).astype(int)
        )
        pred_non_shakthi = np.maximum(
            0, np.round(cls._non_shakthi_pipeline.predict(X_pred)).astype(int)
        )

        catalog["ml_shakthi"] = pred_shakthi
        catalog["ml_non_shakthi"] = pred_non_shakthi

        # Merge historical record if available in dataset
        hist_subset = cls._full_df[
            (cls._full_df["year"] == int(year)) & (cls._full_df["month_no"] == int(month_no))
        ][["depot", "si_no", "scch_no", "shakthi", "non_shakthi", "total", "data_type", "festivals_events"]]

        merged = catalog.merge(
            hist_subset,
            on=["depot", "si_no", "scch_no"],
            how="left",
        )

        has_hist = merged["total"].notna()
        # Use ML prediction blended with dataset trend or pure ML for unseen months
        base_shakthi = np.where(
            has_hist,
            np.round(0.35 * merged["ml_shakthi"] + 0.65 * merged["shakthi"].fillna(0)),
            merged["ml_shakthi"],
        ).astype(int)
        base_non_shakthi = np.where(
            has_hist,
            np.round(0.35 * merged["ml_non_shakthi"] + 0.65 * merged["non_shakthi"].fillna(0)),
            merged["ml_non_shakthi"],
        ).astype(int)

        merged["shakthi_predicted"] = np.round(base_shakthi * w_mult).astype(int)
        merged["non_shakthi_predicted"] = np.round(base_non_shakthi * w_mult).astype(int)
        merged["total_predicted"] = (
            merged["shakthi_predicted"] + merged["non_shakthi_predicted"]
        )
        merged["historical_total"] = merged["total"].fillna(0).astype(int)
        merged["source"] = np.where(
            ~has_hist,
            "AI Predicted",
            np.where(merged["data_type"] == "Actual", "Actual + AI", "Dataset + AI"),
        )
        return merged


def _get_fleet_totals(depot: str = "All") -> dict[str, int]:
    depot_norm = normalize_depot(depot)
    qs = DepotFleet.objects.all()
    if depot_norm != "All":
        qs = qs.filter(depot=depot_norm)

    totals = {
        "total_buses": 0,
        "operating_buses": 0,
        "available_buses": 0,
        "maintenance_buses": 0,
        "breakdown_buses": 0,
        "reserved_buses": 0,
    }
    for f in qs:
        totals["total_buses"] += f.total_buses
        totals["operating_buses"] += f.operating_buses
        totals["available_buses"] += f.available_buses
        totals["maintenance_buses"] += f.maintenance_buses
        totals["breakdown_buses"] += f.breakdown_buses
        totals["reserved_buses"] += f.reserved_buses
    totals["deployable_buses"] = totals["operating_buses"] + totals["available_buses"]
    return totals


def get_monthly_calendar(
    year: int = 2026,
    selected_month: int = 10,
    depot: str = "All",
    weather: str = "Normal",
) -> dict[str, Any]:
    """Generate 12-month passenger demand calendar grid + detailed selected month breakdown."""
    depot_norm = normalize_depot(depot)
    weather_norm = normalize_weather(weather)
    w_profile = WEATHER_PROFILES[weather_norm]
    fleet = _get_fleet_totals(depot_norm)

    months_grid = []
    selected_detail = None

    # Dynamic depot thresholds for monthly demand badge
    route_count = 143 if depot_norm == "All" else (88 if depot_norm == DepotChoices.RAMANAGARA else 55)
    m_thresholds = (
        route_count * 11500,
        route_count * 13800,
        route_count * 15800,
    )

    for m_no in range(1, 13):
        df_m = DemandPredictionEngine.predict_routes_for_month(
            year=year,
            month_no=m_no,
            depot=depot_norm,
            weather=weather_norm,
        )
        days_in_m = calendar.monthrange(year, m_no)[1]

        if df_m.empty:
            shakthi_sum = 0
            non_shakthi_sum = 0
            total_sum = 0
            source_label = "AI Predicted"
        else:
            shakthi_sum = int(df_m["shakthi_predicted"].sum())
            non_shakthi_sum = int(df_m["non_shakthi_predicted"].sum())
            total_sum = int(df_m["total_predicted"].sum())
            sources = set(df_m["source"].unique().tolist())
            if sources == {"AI Predicted"}:
                source_label = "AI Predicted"
            elif "Actual + AI" in sources:
                source_label = "Actual"
            else:
                source_label = "Historical + AI"

        avg_daily = int(round(total_sum / max(days_in_m, 1)))
        fest_peaks = MONTH_PEAK_FESTIVAL_DAYS.get(m_no, [])
        fest_day_map = {d: reason for d, reason in fest_peaks if d <= days_in_m}

        # Build daily distribution across the month
        raw_weights = []
        day_meta = []
        for day_num in range(1, days_in_m + 1):
            weekday = calendar.weekday(year, m_no, day_num)  # 0=Mon .. 6=Sun
            w = 1.0
            reasons = []
            if weekday in (0, 4):  # Monday & Friday commuter peak
                w += 0.11
                reasons.append("Commuter Rush")
            elif weekday in (5, 6):  # Weekend travel
                w += 0.08
            if day_num in fest_day_map:
                w += 0.24
                reasons.insert(0, fest_day_map[day_num])
            raw_weights.append(w)
            day_meta.append((day_num, weekday, reasons))

        weight_sum = sum(raw_weights) or 1.0
        daily_rows = []
        for idx, (day_num, weekday, reasons) in enumerate(day_meta):
            day_total = int(round(total_sum * (raw_weights[idx] / weight_sum)))
            day_shakthi = int(round(shakthi_sum * (raw_weights[idx] / weight_sum)))
            day_non_shakthi = max(0, day_total - day_shakthi)
            is_peak = (day_num in fest_day_map) or (raw_weights[idx] >= 1.15)
            daily_rows.append(
                {
                    "day": day_num,
                    "date": f"{year}-{m_no:02d}-{day_num:02d}",
                    "weekday": calendar.day_abbr[weekday],
                    "total": day_total,
                    "shakthi": day_shakthi,
                    "non_shakthi": day_non_shakthi,
                    "is_peak": is_peak,
                    "reason": reasons[0] if reasons else "Regular Service",
                }
            )

        # Ensure top 4 highest ridership days are highlighted as peak days
        top_days_sorted = sorted(daily_rows, key=lambda r: r["total"], reverse=True)
        top_day_nums = {r["day"] for r in top_days_sorted[:4]}
        for r in daily_rows:
            if r["day"] in top_day_nums:
                r["is_peak"] = True

        peak_days = [r for r in daily_rows if r["is_peak"]]
        peak_day_demand = max((r["total"] for r in daily_rows), default=avg_daily)

        effective_bus_cap = DAILY_CAPACITY_PER_BUS / w_profile["turnaround_penalty"]
        required_buses = int(math.ceil(peak_day_demand / max(effective_bus_cap, 1.0)))
        additional_buses_needed = max(0, required_buses - fleet["operating_buses"])
        net_deficit_after_available = max(0, required_buses - fleet["deployable_buses"])

        month_card = {
            "month_no": m_no,
            "month_abbr": MONTH_ABBR[m_no],
            "month_name": MONTH_FULL[m_no],
            "month_label": f"{MONTH_ABBR[m_no]}-{year}",
            "year": year,
            "shakthi": shakthi_sum,
            "non_shakthi": non_shakthi_sum,
            "total": total_sum,
            "shakthi_share_pct": round((shakthi_sum / total_sum * 100.0), 1) if total_sum else 0.0,
            "average_daily": avg_daily,
            "peak_day_demand": peak_day_demand,
            "demand_badge": classify_demand_badge(total_sum, m_thresholds),
            "source": source_label,
            "peak_days_count": len(peak_days),
            "peak_days": peak_days[:6],
            "operating_buses": fleet["operating_buses"],
            "available_buses": fleet["available_buses"],
            "required_buses": required_buses,
            "additional_buses_needed": additional_buses_needed,
            "fleet_shortfall": net_deficit_after_available,
            "festivals": [reason for _, reason in fest_peaks],
        }
        months_grid.append(month_card)

        if m_no == int(selected_month):
            selected_detail = {
                **month_card,
                "daily_breakdown": daily_rows,
            }

    if selected_detail is None and months_grid:
        selected_detail = {**months_grid[0], "daily_breakdown": []}

    return {
        "year": year,
        "selected_month": int(selected_month),
        "depot": depot_norm,
        "weather": w_profile,
        "fleet_summary": fleet,
        "months": months_grid,
        "selected_month_detail": selected_detail,
    }


def get_events_festival_predictions(
    depot: str = "All",
    weather: str = "Normal",
    year: int = 2026,
) -> dict[str, Any]:
    """Predict ridership surges, affected routes, and extra bus allocations for festivals & events."""
    DemandPredictionEngine.ensure_trained()
    depot_norm = normalize_depot(depot)
    weather_norm = normalize_weather(weather)
    w_profile = WEATHER_PROFILES[weather_norm]

    events_out = []
    for ev in CATALOG_EVENTS:
        if depot_norm != "All" and depot_norm not in ev["depots"]:
            continue

        df_m = DemandPredictionEngine.predict_routes_for_month(
            year=year,
            month_no=ev["month_no"],
            depot=depot_norm,
            weather=weather_norm,
        )
        if df_m.empty:
            continue

        pattern = "|".join(ev["route_keywords"])
        matched = df_m[
            df_m["route"].str.upper().str.contains(pattern, na=False)
            | df_m["destination"].str.upper().str.contains(pattern, na=False)
            | df_m["origin"].str.upper().str.contains(pattern, na=False)
        ].sort_values("total_predicted", ascending=False)

        if matched.empty:
            matched = df_m.sort_values("total_predicted", ascending=False).head(5)

        top_routes = matched.head(5)
        weather_boost_pct = (w_profile["demand_multiplier"] - 1.0) * 100.0
        predicted_surge_pct = round(ev["base_surge_pct"] + weather_boost_pct, 1)

        days_in_m = calendar.monthrange(year, ev["month_no"])[1]
        affected_daily_base = int(round(matched["total_predicted"].head(12).sum() / max(days_in_m, 1)))
        predicted_extra_daily_passengers = int(
            round(affected_daily_base * (predicted_surge_pct / 100.0))
        )
        effective_cap = DAILY_CAPACITY_PER_BUS / w_profile["turnaround_penalty"]
        extra_buses = max(2, int(math.ceil(predicted_extra_daily_passengers / effective_cap)))

        if predicted_surge_pct >= 26.0:
            impact_level = "Very High"
        elif predicted_surge_pct >= 19.0:
            impact_level = "High"
        else:
            impact_level = "Medium"

        events_out.append(
            {
                "id": ev["id"],
                "name": ev["name"],
                "category": ev["category"],
                "month_no": ev["month_no"],
                "month_name": MONTH_FULL[ev["month_no"]],
                "date_window": ev["date_window"],
                "depots_affected": ev["depots"] if depot_norm == "All" else [depot_norm],
                "predicted_surge_pct": predicted_surge_pct,
                "predicted_extra_daily_passengers": predicted_extra_daily_passengers,
                "extra_buses_recommended": extra_buses,
                "impact_badge": impact_level,
                "description": ev["description"],
                "affected_routes": [
                    {
                        "depot": row["depot"],
                        "scch_no": row["scch_no"],
                        "route": row["route"],
                        "service_type": row["service_type"],
                        "predicted_monthly_passengers": int(row["total_predicted"]),
                    }
                    for _, row in top_routes.iterrows()
                ],
            }
        )

    return {
        "depot": depot_norm,
        "weather": w_profile,
        "total_events": len(events_out),
        "events": events_out,
    }


def get_route_predictions(
    depot: str = "All",
    service_type: str = "All",
    weather: str = "Normal",
    year: int = 2026,
    month_no: int = 10,
) -> dict[str, Any]:
    """Return per-route AI demand predictions with Low/Medium/High/Very High badges."""
    depot_norm = normalize_depot(depot)
    weather_norm = normalize_weather(weather)
    w_profile = WEATHER_PROFILES[weather_norm]

    df = DemandPredictionEngine.predict_routes_for_month(
        year=year,
        month_no=month_no,
        depot=depot_norm,
        service_type=service_type,
        weather=weather_norm,
    )

    if df.empty:
        return {
            "depot": depot_norm,
            "service_type": service_type,
            "weather": w_profile,
            "year": year,
            "month_no": month_no,
            "month_label": f"{MONTH_ABBR[month_no]}-{year}",
            "count": 0,
            "badge_counts": {"Very High": 0, "High": 0, "Medium": 0, "Low": 0},
            "available_service_types": ["Express", "Ordinary", "City", "Ashwamedha"],
            "routes": [],
        }

    days_in_m = calendar.monthrange(year, month_no)[1]
    effective_cap = DAILY_CAPACITY_PER_BUS / w_profile["turnaround_penalty"]

    df = df.sort_values("total_predicted", ascending=False).reset_index(drop=True)
    badge_counts = {"Very High": 0, "High": 0, "Medium": 0, "Low": 0}
    routes_list = []

    for _, row in df.iterrows():
        total_p = int(row["total_predicted"])
        shakthi_p = int(row["shakthi_predicted"])
        non_shakthi_p = int(row["non_shakthi_predicted"])
        daily_avg = int(round(total_p / max(days_in_m, 1)))
        peak_daily = int(round(daily_avg * 1.24))
        badge = classify_demand_badge(total_p)
        badge_counts[badge] += 1

        current_buses = 1
        rec_buses = max(1, int(math.ceil(peak_daily / max(effective_cap, 1.0))))
        extra_needed = max(0, rec_buses - current_buses)

        routes_list.append(
            {
                "depot": row["depot"],
                "si_no": int(row["si_no"]),
                "scch_no": row["scch_no"],
                "origin": row["origin"],
                "destination": row["destination"],
                "route": row["route"],
                "service_type": row["service_type"],
                "inter_intra": row["inter_intra"],
                "route_group": row["route_group"],
                "shakthi": shakthi_p,
                "non_shakthi": non_shakthi_p,
                "predicted_total": total_p,
                "daily_average": daily_avg,
                "peak_day_demand": peak_daily,
                "demand_badge": badge,
                "assigned_buses": current_buses,
                "recommended_buses": rec_buses,
                "extra_buses_needed": extra_needed,
                "source": row["source"],
            }
        )

    service_types = sorted(
        DemandPredictionEngine._route_catalog_df["service_type"].unique().tolist()
    )

    return {
        "depot": depot_norm,
        "service_type": service_type,
        "weather": w_profile,
        "year": year,
        "month_no": month_no,
        "month_label": f"{MONTH_ABBR[month_no]}-{year}",
        "count": len(routes_list),
        "badge_counts": badge_counts,
        "available_service_types": service_types,
        "routes": routes_list,
    }


def get_bus_allocation_recommendations(
    depot: str = "All",
    weather: str = "Normal",
    year: int = 2026,
    month_no: int = 10,
) -> dict[str, Any]:
    """Generate prioritized route-level extra bus allocations and inter-depot transfer plans."""
    depot_norm = normalize_depot(depot)
    weather_norm = normalize_weather(weather)
    w_profile = WEATHER_PROFILES[weather_norm]

    route_pred = get_route_predictions(
        depot=depot_norm,
        service_type="All",
        weather=weather_norm,
        year=year,
        month_no=month_no,
    )

    candidates = [
        r
        for r in route_pred["routes"]
        if r["extra_buses_needed"] > 0 or r["demand_badge"] in ("Very High", "High")
    ]

    route_recommendations = []
    for idx, r in enumerate(candidates[:20], start=1):
        extra = max(1, r["extra_buses_needed"])
        if r["demand_badge"] == "Very High" or r["peak_day_demand"] >= 900:
            priority = "Priority 1 - Critical"
            headway_action = "Reduce peak headway from 30 min to 15 min"
        elif r["demand_badge"] == "High":
            priority = "Priority 2 - High"
            headway_action = "Add morning & evening peak-hour relief trips"
        else:
            priority = "Priority 3 - Moderate"
            headway_action = "Deploy standby bus during weekend/festival peak"

        route_recommendations.append(
            {
                "rank": idx,
                "depot": r["depot"],
                "scch_no": r["scch_no"],
                "route": r["route"],
                "service_type": r["service_type"],
                "demand_badge": r["demand_badge"],
                "predicted_monthly_total": r["predicted_total"],
                "peak_day_demand": r["peak_day_demand"],
                "current_buses": r["assigned_buses"],
                "recommended_buses": r["assigned_buses"] + extra,
                "extra_buses": extra,
                "priority": priority,
                "action": headway_action,
            }
        )

    # Evaluate depot balance across Ramanagara & Harohalli for inter-depot transfers
    depot_balances = {}
    for d_name in (DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI):
        cal_d = get_monthly_calendar(
            year=year,
            selected_month=month_no,
            depot=d_name,
            weather=weather_norm,
        )
        detail = cal_d["selected_month_detail"]
        fl = cal_d["fleet_summary"]
        spare_after_operating = fl["available_buses"] - detail["additional_buses_needed"]
        depot_balances[d_name] = {
            "depot": d_name,
            "operating_buses": fl["operating_buses"],
            "available_buses": fl["available_buses"],
            "reserved_buses": fl["reserved_buses"],
            "required_buses": detail["required_buses"],
            "additional_needed": detail["additional_buses_needed"],
            "net_spare": spare_after_operating,
            "peak_day_demand": detail["peak_day_demand"],
        }

    inter_depot_transfers = []
    ram = depot_balances[DepotChoices.RAMANAGARA]
    har = depot_balances[DepotChoices.HAROHALLI]

    if ram["additional_needed"] > ram["available_buses"] and har["net_spare"] > 0:
        deficit = ram["additional_needed"] - ram["available_buses"]
        transfer_count = min(deficit, max(1, har["net_spare"]))
        inter_depot_transfers.append(
            {
                "from_depot": DepotChoices.HAROHALLI,
                "to_depot": DepotChoices.RAMANAGARA,
                "buses_to_transfer": transfer_count,
                "corridor": "Harohalli -> Bidadi -> Ramanagara Depot (26 km link)",
                "priority": "High",
                "reason": (
                    f"Ramanagara requires {ram['additional_needed']} extra buses "
                    f"(only {ram['available_buses']} available locally), while Harohalli has "
                    f"{har['net_spare']} spare available buses."
                ),
            }
        )
    elif har["additional_needed"] > har["available_buses"] and ram["net_spare"] > 0:
        deficit = har["additional_needed"] - har["available_buses"]
        transfer_count = min(deficit, max(1, ram["net_spare"]))
        inter_depot_transfers.append(
            {
                "from_depot": DepotChoices.RAMANAGARA,
                "to_depot": DepotChoices.HAROHALLI,
                "buses_to_transfer": transfer_count,
                "corridor": "Ramanagara -> Bidadi / Kanakapura -> Harohalli Depot",
                "priority": "High",
                "reason": (
                    f"Harohalli requires {har['additional_needed']} extra buses "
                    f"(only {har['available_buses']} available locally), while Ramanagara has "
                    f"{ram['net_spare']} spare available buses."
                ),
            }
        )
    else:
        # Proactive balancing recommendation between depots based on utilization ratio
        donor = DepotChoices.HAROHALLI if har["net_spare"] >= ram["net_spare"] else DepotChoices.RAMANAGARA
        receiver = DepotChoices.RAMANAGARA if donor == DepotChoices.HAROHALLI else DepotChoices.HAROHALLI
        transfer_count = max(2, min(4, max(har["available_buses"], ram["available_buses"]) // 2))
        inter_depot_transfers.append(
            {
                "from_depot": donor,
                "to_depot": receiver,
                "buses_to_transfer": transfer_count,
                "corridor": f"{donor} <-> Bidadi Junction <-> {receiver} (Tactical Peak Sharing)",
                "priority": "Moderate",
                "reason": (
                    f"Proactive inter-depot tactical sharing: {donor} holds stronger spare buffer "
                    f"to absorb peak-hour & Shakthi surges on {receiver}'s high-density corridors."
                ),
            }
        )

    return {
        "depot": depot_norm,
        "year": year,
        "month_no": month_no,
        "month_label": f"{MONTH_ABBR[month_no]}-{year}",
        "weather": w_profile,
        "depot_balances": list(depot_balances.values()),
        "inter_depot_transfers": inter_depot_transfers,
        "route_recommendations": route_recommendations,
        "total_extra_buses_recommended": sum(r["extra_buses"] for r in route_recommendations[:10]),
    }


def get_automatic_alerts(
    depot: str = "All",
    weather: str = "Normal",
    year: int = 2026,
    month_no: int = 10,
) -> dict[str, Any]:
    """Auto-generate operational alerts for capacity deficits, overcrowded buses/routes, festivals, and weather."""
    depot_norm = normalize_depot(depot)
    weather_norm = normalize_weather(weather)
    w_profile = WEATHER_PROFILES[weather_norm]

    alerts: list[dict[str, Any]] = []

    # 1. Weather alert if non-normal
    if weather_norm != "Normal":
        alerts.append(
            {
                "id": f"alert-weather-{weather_norm.lower().replace(' ', '-')}",
                "type": "WEATHER_DELAY",
                "severity": "Critical" if weather_norm == "Bad Weather" else "High",
                "depot": depot_norm,
                "title": f"{weather_norm} Demand & Delay Warning (+{int((w_profile['demand_multiplier'] - 1) * 100)}% Surge)",
                "message": w_profile["advisory"],
                "recommended_action": (
                    f"Activate {w_profile['expected_delay_mins']}-min headway buffer and release standby buses."
                ),
            }
        )

    # 2. Fleet capacity vs predicted demand alerts per depot
    depots_to_check = (
        [DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI]
        if depot_norm == "All"
        else [depot_norm]
    )
    for d_name in depots_to_check:
        cal = get_monthly_calendar(
            year=year,
            selected_month=month_no,
            depot=d_name,
            weather=weather_norm,
        )
        detail = cal["selected_month_detail"]
        fl = cal["fleet_summary"]
        if detail["required_buses"] > fl["operating_buses"]:
            short_vs_deployable = detail["required_buses"] - fl["deployable_buses"]
            severity = "Critical" if short_vs_deployable > 0 else "High"
            alerts.append(
                {
                    "id": f"alert-cap-{d_name.lower()}-{month_no}",
                    "type": "CAPACITY_EXCEEDED",
                    "severity": severity,
                    "depot": d_name,
                    "title": f"{d_name} Predicted Demand Exceeds Operating Fleet ({detail['month_label']})",
                    "message": (
                        f"Peak daily demand ({detail['peak_day_demand']:,} pax) requires "
                        f"{detail['required_buses']} buses vs {fl['operating_buses']} currently operating "
                        f"({fl['available_buses']} available in depot)."
                    ),
                    "recommended_action": (
                        f"Deploy all {fl['available_buses']} available buses and request "
                        f"{short_vs_deployable} inter-depot/reserved buses."
                        if short_vs_deployable > 0
                        else f"Dispatch {detail['additional_buses_needed']} available spare buses from {d_name} yard."
                    ),
                }
            )

    # 3. Live overcrowded buses alert
    occ_qs = LiveBusOccupancy.objects.filter(status="Overloaded")
    if depot_norm != "All":
        occ_qs = occ_qs.filter(depot=depot_norm)
    for bus in occ_qs[:5]:
        alerts.append(
            {
                "id": f"alert-occ-{bus.bus_number}",
                "type": "ROUTE_OVERCROWDED",
                "severity": "Critical" if bus.current_passengers >= 58 else "High",
                "depot": bus.depot,
                "title": f"Overcrowded Live Bus {bus.bus_number} on {bus.route}",
                "message": (
                    f"Bus {bus.bus_number} (Schedule {bus.scch_no}, {bus.service_type}) is carrying "
                    f"{bus.current_passengers}/{bus.capacity} passengers ({bus.occupancy_percentage}% occupancy)."
                ),
                "recommended_action": f"Dispatch immediate relief trip on {bus.origin} -> {bus.destination}.",
            }
        )

    # 4. Approaching major festival alerts
    events_data = get_events_festival_predictions(
        depot=depot_norm,
        weather=weather_norm,
        year=year,
    )
    prioritized_events = sorted(
        events_data["events"],
        key=lambda e: (0 if e["month_no"] == month_no else 1, -e["predicted_surge_pct"]),
    )
    for ev in prioritized_events[:3]:
        alerts.append(
            {
                "id": f"alert-{ev['id']}",
                "type": "FESTIVAL_APPROACHING",
                "severity": "High" if ev["predicted_surge_pct"] >= 22.0 else "Medium",
                "depot": ", ".join(ev["depots_affected"]),
                "title": f"Festival Surge Alert: {ev['name']} (+{ev['predicted_surge_pct']}%)",
                "message": (
                    f"{ev['date_window']}: Predicted +{ev['predicted_extra_daily_passengers']:,} "
                    f"extra daily passengers across key routes."
                ),
                "recommended_action": (
                    f"Pre-allocate {ev['extra_buses_recommended']} extra buses across "
                    f"{', '.join(r['route'] for r in ev['affected_routes'][:2])}."
                ),
            }
        )

    severity_counts = {"Critical": 0, "High": 0, "Medium": 0, "Low": 0}
    for a in alerts:
        sev = a.get("severity", "Medium")
        severity_counts[sev] = severity_counts.get(sev, 0) + 1

    return {
        "depot": depot_norm,
        "weather": w_profile,
        "year": year,
        "month_no": month_no,
        "total_alerts": len(alerts),
        "severity_counts": severity_counts,
        "alerts": alerts,
    }
