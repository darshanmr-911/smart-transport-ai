"""Read-only daily scenarios. No transfer or recommendation writes."""
from collections import Counter
from math import ceil

import numpy as np
import pandas as pd

from machine_learning.daily import DEPOTS, capacity, predict
from machine_learning.optimization_engine import (
    DemandNode, build_live_depot_supply_node, solve_fleet_allocation_ortools,
)
from .models import Bus, Depot, DepotDistance, EventReview, Route, WorkbookEvent


def schedule_days(bundle, start, end, *, model=None):
    if start > end or (end-start).days > 365 or start.isoformat() <= bundle["info"]["end"]:
        raise ValueError("Select 1–366 days after the last training date")
    dates = pd.DataFrame({"date": pd.date_range(start, end)})
    routes = bundle["routes"].drop(columns=["date"])
    frame = dates.merge(routes, how="cross")
    active_model = model if model is not None else bundle["model"]
    frame["predicted"] = predict(active_model, frame, bundle["info"]["selected"]).round().astype(int)
    frame["capacity"] = frame.trips * frame.seats
    frame["unserved"] = (frame.predicted-frame.capacity).clip(lower=0)
    frame["extra"] = (frame.unserved+frame.seats-1)//frame.seats
    return frame


def _two_depot_preview(bundle, day, minutes, duration, turnaround, lead, *,
                       model=None, multiplier_depot=None, multiplier=1.0):
    if min(duration, minutes) <= 0 or min(lead, turnaround) < 0:
        raise ValueError("Invalid time budget")
    cycles = (minutes+turnaround)//(duration+turnaround)
    if cycles < 1:
        raise ValueError("No trip fits the operating window")
    days = schedule_days(bundle, day, day, model=model)
    if multiplier_depot and multiplier != 1.0:
        mask = days.depot == multiplier_depot
        days.loc[mask, "predicted"] = (days.loc[mask, "predicted"] * multiplier).round().astype(int)
        days["unserved"] = (days.predicted - days.capacity).clip(lower=0)
        days["extra"] = (days.unserved + days.seats - 1) // days.seats
    days["required"] = (days.trips+days.extra+cycles-1)//cycles
    supplies, demands, summary = [], [], []
    for code, name in DEPOTS.items():
        depot = Depot.objects.filter(name__iexact=name, is_active=True).first()
        rows = days[days.depot == code]
        if depot is None or rows.empty:
            raise ValueError("Both active depots and schedule sets are required")
        fleet = Counter(Bus.objects.filter(current_depot=depot, is_simulation=False)
                        .values_list("status", flat=True))
        node = build_live_depot_supply_node(depot)
        target = max(int(rows.required.sum()), fleet["OPERATING"], node.required_buses,
                     sum(Route.objects.filter(depot=depot, is_active=True).values_list("min_buses_required", flat=True)))
        node.required_buses = target
        supplies.append(node)
        local = min(node.total_serviceable_buses, fleet["OPERATING"]+node.available_drivers)
        demands.append(DemandNode(code, depot.pk, name, node.operator_code, node.allow_inter_operator,
                                  depot.latitude, depot.longitude, int(rows.predicted.sum()), 1, 1,
                                  local, explicit_required_buses=target))
        summary.append(dict(depot=code, predicted=int(rows.predicted.sum()), required=target,
                            operating=fleet["OPERATING"], available=fleet["AVAILABLE"],
                            maintenance=fleet["MAINTENANCE"], reserved=fleet["RESERVED"],
                            releasable=node.releasable_buses, shortage=max(0, target-local)))
    # Do not allow the solver's distance fallback on an unverified corridor.
    for source in supplies:
        for dest in demands:
            if source.depot_id == dest.depot_id or not dest.shortage_buses:
                continue
            if not DepotDistance.objects.filter(source_depot_id=source.depot_id,
                    destination_depot_id=dest.depot_id, is_authorized_corridor=True,
                    estimated_travel_mins__lte=lead).exists():
                source.available_drivers = 0
    plan = solve_fleet_allocation_ortools(supplies, demands, max_transfer_time_mins=lead)
    return dict(depots=summary, allocations=plan["allocations"],
                shortage=plan["total_remaining_shortage"], date=day.isoformat(),
                approval_required=True,
                note="Synthetic one-day preview using last scheduled trips and current fleet snapshot. "
                     "Confirm crew, departure times, return and manager approval before dispatch.")


def network(bundle, day, minutes, duration, turnaround, lead):
    return _two_depot_preview(bundle, day, minutes, duration, turnaround, lead)


def event_plan(bundle, *, series, depot, start, end, minutes=840, duration=90,
               turnaround=10, lead=60):
    """Read-only explainable surge plan combining counterfactual baseline and workbook evidence."""
    depot = str(depot or "").strip().upper()
    if depot not in DEPOTS:
        raise ValueError("depot must be HRH or RMN")
    if start > end or (end - start).days > 31:
        raise ValueError("Select 1–32 days with start on or before end")
    if start.isoformat() <= bundle["info"]["end"]:
        raise ValueError("Choose dates after the last training date")
    if min(minutes, duration) <= 0 or min(turnaround, lead) < 0:
        raise ValueError("Invalid fleet timing parameters")
    cycles = (minutes + turnaround) // (duration + turnaround)
    if cycles < 1:
        raise ValueError("No trip fits the operating window")

    dataset_id = bundle["info"]["dataset"]
    series_clean = str(series or "").strip()
    wb_rows = list(WorkbookEvent.objects.filter(dataset=dataset_id, series=series_clean))
    if not wb_rows:
        raise ValueError("Unknown event series for active dataset")

    event_name = wb_rows[0].evidence.get("name", series_clean[:12])
    grouped_flag = any(bool(r.evidence.get("grouped")) for r in wb_rows)
    evidence_entries = []
    overlap_ids = set()
    for r in wb_rows:
        src = r.evidence.get("source")
        for det in r.evidence.get("details") or []:
            if det.get("depot") == depot:
                item = dict(det, source=src, grouped=bool(r.evidence.get("grouped")))
                evidence_entries.append(item)
                overlap_ids.update(det.get("overlaps") or [])

    normal_model = bundle.get("normal_model")
    if normal_model is not None:
        counterfactual_model = "Non-event planning model (event intervals excluded)"
        planning_model = normal_model
    else:
        counterfactual_model = "Full schedule model fallback (normal-day coverage incomplete)"
        planning_model = bundle["model"]
    normal_rows = int(bundle["info"].get("normal_rows", 0))

    baseline_days = schedule_days(bundle, start, end, model=planning_model)
    depot_days = baseline_days[baseline_days.depot == depot].copy()
    if depot_days.empty:
        raise ValueError("No schedules found for depot")

    daily_totals = depot_days.groupby("date").predicted.sum()
    baseline_daily = float(daily_totals.mean())
    baseline_total = int(daily_totals.sum())

    percents = [
        float(e["percent"])
        for e in evidence_entries
        if e.get("percent") is not None
    ]
    if percents:
        historical_change_pct = float(np.mean(percents))
        multiplier = max(0.0, 1.0 + historical_change_pct / 100.0)
        scenario_daily = round(baseline_daily * multiplier)
        scenario_total = round(baseline_total * multiplier)
        additional_daily = scenario_daily - round(baseline_daily)
        surge_explanation = (
            f"Average matched non-event weekday change across {len(percents)} historical "
            f"synthetic interval(s) for {depot}: {historical_change_pct:+.2f}%."
        )
    else:
        historical_change_pct = None
        multiplier = 1.0
        scenario_daily = None
        scenario_total = None
        additional_daily = None
        surge_explanation = (
            f"No comparable historical daily event interval found for {depot}; "
            "showing normal-day counterfactual baseline without a surge multiplier."
        )

    # Per-schedule smart bus recommendation on peak scenario day (start date)
    peak_day_rows = depot_days[depot_days.date == pd.Timestamp(start)].copy()
    peak_day_rows["adjusted_demand"] = (
        (peak_day_rows.predicted * multiplier).round().astype(int)
        if scenario_daily is not None
        else peak_day_rows.predicted
    )
    schedule_recs = []
    tot_unserved = 0
    tot_extra_trips = 0
    tot_extra_buses = 0
    for row in peak_day_rows.sort_values("adjusted_demand", ascending=False).itertuples():
        calc = capacity(
            int(row.adjusted_demand),
            int(row.trips),
            int(row.seats),
            0,
            minutes,
            duration,
            turnaround,
        )
        tot_unserved += calc["unserved"]
        tot_extra_trips += calc["additional_trips"]
        tot_extra_buses += calc["additional_buses"]
        schedule_recs.append(dict(
            schedule=row.schedule,
            origin=row.origin,
            destination=row.destination,
            service=row.service,
            baseline_demand=int(row.predicted),
            scenario_demand=int(row.adjusted_demand),
            capacity=calc["capacity"],
            unserved=calc["unserved"],
            additional_trips=calc["additional_trips"],
            required_buses=calc["required_buses"],
            additional_buses=calc["additional_buses"],
        ))
    schedule_recs.sort(key=lambda r: (r["unserved"], r["scenario_demand"]), reverse=True)

    transfer_preview = None
    transfer_error = None
    try:
        transfer_preview = _two_depot_preview(
            bundle,
            start,
            minutes,
            duration,
            turnaround,
            lead,
            model=planning_model,
            multiplier_depot=depot,
            multiplier=multiplier,
        )
    except ValueError as exc:
        transfer_error = str(exc)

    latest_rev = (
        EventReview.objects.filter(series=series_clean, year=start.year)
        .order_by("-revision")
        .first()
    )
    latest_review_dict = (
        dict(
            year=latest_rev.year,
            revision=latest_rev.revision,
            verification=latest_rev.verification,
            start=latest_rev.start.isoformat() if latest_rev.start else None,
            end=latest_rev.end.isoformat() if latest_rev.end else None,
            source=latest_rev.source,
            url=latest_rev.url,
            reviewer=latest_rev.reviewer,
            checked=latest_rev.checked.isoformat() if latest_rev.checked else None,
        )
        if latest_rev
        else None
    )

    disclosures = [
        "Based on one year of synthetic daily schedule data; historical percentage change is an association, not causal proof.",
        "Read-only planning scenario: no BusTransfer or AllocationRecommendation records are created.",
        "Verify actual fleet, crew (conductor/driver), timetable, and return timing before manager-approved dispatch.",
    ]
    if overlap_ids:
        disclosures.append(
            f"Overlapping historical event ID(s) detected for {depot}: {', '.join(sorted(overlap_ids))}. "
            "Observed changes may be confounded."
        )
    if grouped_flag:
        disclosures.append(
            "This workbook entry combines multiple festivals or locations; verify local peak dates separately."
        )
    if latest_review_dict is None or latest_review_dict["verification"] not in ("Confirmed", "Tentative"):
        disclosures.append(
            f"No confirmed/tentative calendar review recorded for {start.year}; treat dates as unconfirmed planning inputs."
        )

    return dict(
        series=series_clean,
        event_name=event_name,
        depot=depot,
        depot_name=DEPOTS[depot],
        start=start.isoformat(),
        end=end.isoformat(),
        days=(end - start).days + 1,
        version=bundle["info"]["version"],
        dataset=dataset_id,
        counterfactual_model=counterfactual_model,
        normal_rows=normal_rows,
        baseline_daily_passengers=round(baseline_daily),
        baseline_total_passengers=baseline_total,
        historical_change_pct=round(historical_change_pct, 2) if historical_change_pct is not None else None,
        scenario_daily_passengers=scenario_daily,
        scenario_total_passengers=scenario_total,
        additional_daily_passengers=additional_daily,
        surge_explanation=surge_explanation,
        evidence=evidence_entries,
        capacity_summary=dict(
            minutes=minutes,
            duration=duration,
            turnaround=turnaround,
            cycles_per_bus=cycles,
            lead=lead,
            unserved=tot_unserved,
            additional_trips=tot_extra_trips,
            additional_buses=tot_extra_buses,
            total_required_buses=sum(r["required_buses"] for r in schedule_recs),
        ),
        schedule_recommendations=schedule_recs,
        transfer_preview=transfer_preview,
        transfer_preview_note=transfer_error,
        latest_review=latest_review_dict,
        disclosures=disclosures,
        read_only=True,
    )
