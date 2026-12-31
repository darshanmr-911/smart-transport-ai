"""Synthetic schedule pack analysis. Keep monthly and daily grains independent."""
from datetime import datetime, timezone
from hashlib import sha256
from io import BytesIO
from math import ceil
from time import monotonic
from zipfile import ZipFile

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestRegressor
from sklearn.linear_model import Ridge
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import OneHotEncoder
from sklearn.metrics import mean_squared_error, mean_absolute_error, r2_score

DEPOTS = {"HRH": "Harohalli", "RMN": "Ramanagara"}
KEY = ["depot", "schedule"]


def parse(raw):
    with ZipFile(BytesIO(raw)) as archive:
        if sum(i.file_size for i in archive.infolist()) > 120_000_000:
            raise ValueError("Expanded workbook exceeds 120 MB")
    book = pd.ExcelFile(BytesIO(raw), engine="openpyxl")
    daily, events = "1_Daily_Schedule_Data", "2_Event_Master"
    df = book.parse(daily, header=4, dtype={"Schedule No": str})
    ev = book.parse(events, header=4)
    columns = ["Date", "Depot", "Schedule No", "From", "To", "Service Type",
               "Scheduled Trips", "Seats per bus", "Passengers - Shakthi (free women)",
               "Passengers - Paid (Non-Shakthi)", "Passengers - Total"]
    data = df[columns].copy()
    data.columns = ["date", *KEY, "origin", "destination", "service", "trips",
                    "seats", "free", "paid", "total"]
    events = ev[["Event ID", "Event Name", "Event Type", "Event Location (town/village)",
                 "Start Date", "End Date", "Depots Affected"]].copy()
    events.columns = ["id", "name", "category", "location", "start", "end", "depots"]
    for frame, dates in [(data, ["date"]), (events, ["start", "end"])]:
        if frame.empty or frame.isna().any().any():
            raise ValueError("Missing required daily or event values")
        for col in dates:
            frame[col] = pd.to_datetime(frame[col], errors="raise").dt.normalize()
        for col in frame.select_dtypes(include=["object", "string"]):
            frame[col] = frame[col].astype(str).str.strip()
            if frame[col].eq("").any():
                raise ValueError(f"Blank {col}")
    if events.id.duplicated().any() or (events.start > events.end).any():
        raise ValueError("Invalid event interval or repeated ID")
    events["depots"] = events.depots.str.replace(" ", "").str.split(",")
    if not events.depots.explode().isin(DEPOTS).all() or not data.depot.isin(DEPOTS).all():
        raise ValueError("Unknown depot")
    for col in ["trips", "seats", "free", "paid", "total"]:
        values = pd.to_numeric(data[col])
        if not (values.between(int(col in ("seats", "trips")), 10**7) & (values % 1 == 0)).all():
            raise ValueError(f"Invalid {col}")
        data[col] = values.astype(int)
    if (data.free + data.paid != data.total).any():
        raise ValueError("Passenger totals disagree")
    data = data.drop_duplicates().sort_values(["date", *KEY]).reset_index(drop=True)
    if data.duplicated(["date", *KEY]).any():
        raise ValueError("Conflicting schedule day. Resolve before importing")
    if data.groupby(KEY)[["origin", "destination", "service"]].nunique().gt(1).any().any():
        raise ValueError("Schedule changed route or service")
    info = dict(dataset=sha256(raw).hexdigest(), rows=len(data), duplicates=len(df)-len(data),
                source=daily, provenance="Synthetic", sheets=book.sheet_names,
                start=str(data.date.min().date()), end=str(data.date.max().date()),
                depots=data.groupby("depot").total.agg(["size", "sum"]).to_dict("index"),
                preview=data.head().astype(str).to_dict("records"))
    return data, events, info


def compare(normal, observed):
    delta = observed - normal
    return dict(normal=normal, observed=observed, additional=delta,
                percent=100 * delta / normal if normal else None)


def analyze(data, events, schedule=None):
    if schedule is not None:
        data = data[data.schedule == schedule]
    results = []
    for depot, rows in data.groupby("depot"):
        relevant = events[events.depots.map(lambda ds: depot in ds)]
        totals = rows.pivot(index="date", columns="schedule", values="total")
        dates = totals.index
        busy = np.zeros(len(dates), dtype=bool)
        for e in relevant.itertuples():
            busy |= (dates >= e.start) & (dates <= e.end)
        for e in relevant.itertuples():
            item = dict(id=e.id, name=e.name, category=e.category, location=e.location,
                        depot=depot, start=str(e.start.date()), end=str(e.end.date()))
            results.append(item)
            window = totals.loc[e.start:e.end]
            if len(window) != (e.end-e.start).days+1 or window.isna().any().any():
                continue
            item["event_daily"] = float(window.sum(axis=1).mean())
            for label, boundary, sign in [("before", e.start, -1), ("after", e.end, 1)]:
                side = totals.reindex([boundary + pd.Timedelta(days=i*sign) for i in range(1, 8)])
                if not side.isna().any().any():
                    item[label] = float(side.sum(axis=1).mean())
            controls = []
            for day in window.index:
                mask = (~busy & (dates.day_of_week == day.day_of_week)
                        & (abs(dates-day).days <= 42))
                sample = totals.loc[mask].dropna()
                if sample.empty:
                    break
                controls.append(sample.mean().sum())
            if len(controls) == len(window):
                item.update(compare(float(np.mean(controls)), float(window.sum(axis=1).mean())))
    return results


def features(frame):
    return np.column_stack([frame.code, frame.date.dt.dayofweek, frame.date.dt.month])


def scores(actual, pred):
    mse = float(mean_squared_error(actual, pred))
    nz = actual != 0
    return dict(mae=float(mean_absolute_error(actual, pred)), mse=mse, rmse=mse**0.5,
                r2=float(r2_score(actual, pred)) if actual.nunique() > 1 else None,
                mape=float(100*((actual[nz]-pred[nz])/actual[nz]).abs().mean()) if nz.any() else None)


def fit(frame, name):
    if name == "Ridge":
        return make_pipeline(OneHotEncoder(handle_unknown="ignore"),
                             Ridge(alpha=1.0, solver="lsqr")).fit(features(frame), frame.total)
    if name == "Forest":
        return RandomForestRegressor(n_estimators=24, min_samples_leaf=5,
                                     random_state=27).fit(features(frame), frame.total)
    keys = [frame.code]
    if name == "Weekday":
        keys.append(frame.date.dt.dayofweek)
    return frame.groupby(keys).total.mean()


def predict(model, frame, name):
    if name in ("Forest", "Ridge"):
        return model.predict(features(frame)).clip(min=0)
    index = frame.code if name == "Mean" else pd.MultiIndex.from_arrays(
        [frame.code, frame.date.dt.dayofweek])
    return model.reindex(index).to_numpy()


def train(data, events, info, progress=lambda state: None):
    started = monotonic()
    progress("Analyzing events")
    info["events"] = analyze(data, events)
    progress("Feature engineering")
    data["code"] = data.groupby(KEY).ngroup()
    dates = data.date.unique()
    if len(dates) < 60 or len(data) != len(dates)*data.code.nunique():
        raise ValueError("Need 60 or more dates with complete schedule coverage")
    first, second = dates[int(.7*len(dates))], dates[int(.85*len(dates))]
    base = data[data.date < first]
    valid = data[(data.date >= first) & (data.date < second)]
    test = data[data.date >= second]
    info["periods"] = {key: [str(d.date.min().date()), str(d.date.max().date()), len(d)]
                       for key, d in zip(["train", "validation", "test"], [base, valid, test])}
    progress("Training")
    models = {name: fit(base, name) for name in ["Mean", "Weekday", "Ridge", "Forest"]}
    progress("Evaluating")
    validation = {n: scores(valid.total, predict(m, valid, n)) for n, m in models.items()}
    best = min(validation, key=lambda n: validation[n]["rmse"])
    # Freeze selection before scoring candidates on the unseen final block.
    held_out = {n: predict(fit(data[data.date < second], n), test, n) for n in models}
    info["test_candidates"] = {n: scores(test.total, p) for n, p in held_out.items()}
    error = held_out[best] - test.total
    metrics = scores(test.total, test.total + error)
    backtest = test.assign(predicted=test.total + error).groupby(["date", "depot"])[
        ["total", "predicted"]].sum().reset_index()
    backtest["date"] = backtest.date.dt.strftime("%Y-%m-%d")
    backtest["predicted"] = backtest.predicted.round().astype(int)
    info["backtest"] = backtest.to_dict("records")
    if not np.isfinite(metrics["rmse"]):
        raise ValueError("Invalid test metrics")
    final = fit(data, best)
    routes = data.groupby("code").last().reset_index()
    totals = data.groupby("code")[["free", "total"]].sum()
    routes["share"] = totals.free / totals.total.replace(0, np.nan)
    routes["error90"] = error.abs().groupby(test.code).quantile(.9)
    by_route = data.groupby([*KEY, "origin", "destination", "service"])[
        ["free", "paid", "total"]].sum().reset_index()
    info["route_totals"] = by_route.to_dict("records")
    info.update(validation=validation, selected=best, test=metrics,
                seconds=monotonic()-started, trained=datetime.now(timezone.utc).isoformat())
    # Event planning needs a normal-day counterfactual. Exclude all event
    # intervals from that fit, without using special operations or remarks.
    normal = np.ones(len(data), dtype=bool)
    for event in events.itertuples():
        normal &= ~(data.date.between(event.start, event.end) &
                    data.depot.isin(event.depots)).to_numpy()
    clean = data.loc[normal]
    coverage = clean.groupby("code").date.agg(lambda dates: dates.dt.dayofweek.nunique())
    usable = len(coverage) == len(routes) and coverage.eq(7).all()
    info["normal_rows"] = len(clean) if usable else 0
    return dict(info=info, model=final, routes=routes,
                normal_model=fit(clean, best) if usable else None)


def forecast(bundle, day, depot, schedule):
    info = bundle["info"]
    date = pd.Timestamp(day)
    if date <= pd.Timestamp(info["end"]):
        raise ValueError("Choose a date after training coverage")
    routes = bundle["routes"]
    frame = routes[(routes.depot == depot) & (routes.schedule == schedule)].copy()
    if len(frame) != 1:
        raise ValueError("Unknown schedule")
    frame["date"] = date
    total = round(float(predict(bundle["model"], frame, info["selected"])[0]))
    row = frame.iloc[0]
    free = round(total*row.share) if pd.notna(row.share) else None
    return dict(passengers=total, shakthi=free, paid=total-free if free is not None else None,
                absolute_error_p90=float(row.error90), event_adjusted=None,
                reason="One synthetic year cannot validate recurring event effects")


def capacity(demand, trips, seats, available, minutes, duration, turnaround):
    if min(demand, trips, available, turnaround) < 0 or min(seats, duration, minutes) <= 0:
        raise ValueError("Invalid fleet inputs")
    cycles = (minutes + turnaround) // (duration + turnaround)
    if not cycles:
        raise ValueError("No trip fits the operating window")
    deficit = max(0, demand-trips*seats)
    extra = ceil(deficit/seats)
    needed = ceil((trips+extra)/cycles)
    additional = needed-ceil(trips/cycles)
    return dict(capacity=trips*seats, unserved=deficit, additional_trips=extra,
                required_trips=ceil(demand/seats), required_buses=needed,
                additional_buses=additional, deployable=min(additional, available),
                shortage=max(0, additional-available))
