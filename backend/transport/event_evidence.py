"""Source-preserving joins for daily packs. Auxiliary tables never add passengers."""
from collections import defaultdict
from datetime import date, datetime
from hashlib import sha256
from io import BytesIO
import re

from django.conf import settings
from django.core.exceptions import ValidationError
from django.core.validators import URLValidator
from django.db import transaction
from django.db.models import Max
from openpyxl import load_workbook
import pandas as pd

from machine_learning.daily import DEPOTS, analyze
from .models import AuditLog, EventReview, WorkbookEvent

VALID_VERIFICATIONS = ("Confirmed", "Tentative", "Unconfirmed", "Cancelled")
_URL_VALIDATOR = URLValidator(schemes=["http", "https"])


def value(v):
    return v.date().isoformat() if isinstance(v, datetime) else v


def monthly_trends():
    result = {}
    for path in sorted(settings.DATA_DIR.glob("*.xlsx")):
        depot = next((code for code, name in DEPOTS.items() if path.name.startswith(name)), None)
        if not depot:
            continue
        raw = path.read_bytes()
        book = load_workbook(BytesIO(raw), read_only=True, data_only=True)
        try:
            if "Summary" not in book.sheetnames:
                continue
            rows = []
            for row in book["Summary"].iter_rows(min_row=5, values_only=True):
                if not row or not re.fullmatch(r"[A-Za-z]{3}-\d{4}", str(row[0])):
                    continue
                rows.append(dict(
                    month=row[0],
                    reported=row[3] if len(row) > 3 else None,
                    route_sum=row[6] if len(row) > 6 else None,
                    route_source=row[8] if len(row) > 8 else None,
                ))
            result[depot] = dict(file=path.name, sha256=sha256(raw).hexdigest(), months=rows)
        finally:
            book.close()
    return result


def extract(raw, data, events, info):
    book = load_workbook(BytesIO(raw), read_only=True, data_only=True)
    try:
        def table(name, offset=5):
            if name not in book.sheetnames:
                return []
            return [[value(v) for v in row] for row in
                    book[name].iter_rows(min_row=offset+1, values_only=True) if row and any(row)]

        master = table("2_Event_Master", 4)
        if not master:
            info["source_audit"] = []
            info["monthly_trends"] = monthly_trends()
            info["coverage"] = dict(schedules=0, buses=0, fleet_days=0,
                                    distance_links=0, context_days=0, operations=0,
                                    matched_operations=0)
            return []
        headers = master.pop(0)
        originals = {
            str(r[0]).strip(): (i, dict(zip(headers, r)))
            for i, r in enumerate(master, 6)
            if len(r) >= 1 and r[0] is not None
        }
        ops = table("3_Special_Ops_Log")
        schedules = {
            (r[1], str(r[0])): r
            for r in table("4_Schedule_Master")
            if len(r) >= 6
        }
        fleet = [r for r in table("5_Fleet_Master") if len(r) >= 2]
        positions = {
            (r[1], r[0]): r
            for r in table("6_Depot_Daily_Fleet")
            if len(r) >= 7
        }
        links = {
            (r[0], r[1]): r
            for r in table("7_Depot_Distance")
            if len(r) >= 5
        }
        context = {
            r[0]: r
            for r in table("8_Daily_Context")
            if len(r) >= 3
        }
        audit = table("9_Data_Audit", 3)
    finally:
        book.close()

    info["source_audit"] = [r[:4] for r in audit]
    info["monthly_trends"] = monthly_trends()
    info["coverage"] = dict(
        schedules=len(schedules),
        buses=len(fleet),
        fleet_days=len(positions),
        distance_links=len(links),
        context_days=len(context),
        operations=len(ops),
    )
    codes = defaultdict(list)
    for row in data.drop_duplicates(["depot", "schedule"]).itertuples():
        detail = schedules.get((row.depot, row.schedule))
        if detail and (detail[2], detail[3], detail[5]) == (row.origin, row.destination, row.service):
            codes[row.depot, f"{row.origin} - {row.destination} ({row.service})"].append(row.schedule)
    comparisons = {(a["id"], a["depot"]): a for a in analyze(data, events)}
    records = []
    for event in events.itertuples():
        eid = str(event.id)
        if eid not in originals:
            continue
        number, original = originals[eid]
        fields = list(original.values())

        def field(index):
            return fields[index] if len(fields) >= 19 else None

        key = " ".join(str(event.name).casefold().split())
        series = sha256(key.encode()).hexdigest()
        start, end = event.start.date().isoformat(), event.end.date().isoformat()
        evidence = dict(
            id=event.id,
            name=event.name,
            category=event.category,
            location=event.location,
            start=start,
            end=end,
            depots=event.depots,
            source=f"2_Event_Master!A{number}:S{number}",
            district=field(4),
            peak_days=field(7),
            lunar=field(8),
            attendance=field(9),
            duration=(event.end - event.start).days + 1,
            raw=original,
            grouped=bool(
                re.search(r" & | / | — |, | and ", key)
                or re.search(r" / | & |, ", str(event.location))
            ),
            details=[],
        )
        for depot in event.depots:
            matches = [
                r for r in ops
                if len(r) >= 9 and r[1] == event.id and r[2] == depot and start <= str(r[0]) <= end
            ]
            days = [str(d.date()) for d in pd.date_range(event.start, event.end)]
            fleet_days = [positions[depot, d] for d in days if (depot, d) in positions]
            weather = [context[d] for d in days if d in context]
            other = next(name for code, name in DEPOTS.items() if code != depot)
            link = links.get((DEPOTS[depot], other))
            history = comparisons[event.id, depot]
            window = data.loc[(data.depot == depot) & data.date.between(event.start, event.end)]
            totals = window.groupby("date").total.sum()
            overlaps = [
                e.id for e in events.itertuples()
                if e.id != event.id and depot in e.depots and e.start <= event.end and e.end >= event.start
            ]
            history.update(
                overlaps=overlaps,
                peak_date=str(totals.idxmax().date()) if len(totals) else None,
                peak_total=int(totals.max()) if len(totals) else None,
                operations=[
                    dict(
                        date=r[0],
                        route=r[3],
                        action=r[4],
                        trips=r[5],
                        buses=r[6],
                        borrowed=r[7],
                        lent=r[8],
                        matching_schedules=codes[depot, r[3]],
                    )
                    for r in matches
                ],
                fleet_register=sum(r[1] == depot for r in fleet) if fleet else None,
                fleet_days=len(fleet_days),
                min_spares=min((r[6] for r in fleet_days if r[6] is not None), default=None),
                transfer_minutes=link[4] if link else None,
                context_days=len(weather),
                holiday_days=sum(r[2] == "Y" for r in weather) if weather else None,
            )
            evidence["details"].append(history)
        records.append(WorkbookEvent(
            dataset=info["dataset"],
            source_id=event.id,
            series=series,
            evidence=evidence,
        ))
    info["coverage"]["matched_operations"] = sum(
        len(d["operations"]) for r in records for d in r.evidence["details"]
    )
    with transaction.atomic():
        WorkbookEvent.objects.bulk_create(records, ignore_conflicts=True)
    return records


def _serialize_review(review: EventReview) -> dict:
    return dict(
        id=review.id,
        series=review.series,
        year=review.year,
        revision=review.revision,
        verification=review.verification,
        start=review.start.isoformat() if review.start else None,
        end=review.end.isoformat() if review.end else None,
        source=review.source,
        url=review.url,
        reviewer=review.reviewer,
        checked=review.checked.isoformat() if review.checked else None,
        dataset=review.dataset,
    )


def record_review(
    *,
    dataset: str,
    series: str,
    year: int,
    verification: str,
    start: str | None,
    end: str | None,
    source: str,
    url: str,
    reviewer: str,
) -> dict:
    """Append an immutable EventReview revision for a workbook event series."""
    verification_clean = str(verification or "").strip()
    if verification_clean not in VALID_VERIFICATIONS:
        raise ValidationError(
            f"verification must be one of: {', '.join(VALID_VERIFICATIONS)}"
        )

    try:
        year_int = int(year)
    except (TypeError, ValueError) as exc:
        raise ValidationError("year must be an integer") from exc
    if not (2025 <= year_int <= 2035):
        raise ValidationError("year must be between 2025 and 2035")

    series_clean = str(series or "").strip()
    if not WorkbookEvent.objects.filter(dataset=dataset, series=series_clean).exists():
        raise ValidationError("Unknown event series for active dataset")

    start_date = None
    end_date = None
    if verification_clean in ("Confirmed", "Tentative"):
        if not start or not end:
            raise ValidationError(
                f"start and end ISO dates are required when verification is {verification_clean}"
            )
        try:
            start_date = date.fromisoformat(str(start).strip())
            end_date = date.fromisoformat(str(end).strip())
        except ValueError as exc:
            raise ValidationError("Dates must use ISO format YYYY-MM-DD") from exc
        if start_date > end_date:
            raise ValidationError("start date must be on or before end date")
        if start_date.year != year_int:
            raise ValidationError("start date year must match review year")
    else:
        if start:
            try:
                start_date = date.fromisoformat(str(start).strip())
            except ValueError as exc:
                raise ValidationError("start date must use ISO format YYYY-MM-DD") from exc
        if end:
            try:
                end_date = date.fromisoformat(str(end).strip())
            except ValueError as exc:
                raise ValidationError("end date must use ISO format YYYY-MM-DD") from exc
        if start_date and end_date and start_date > end_date:
            raise ValidationError("start date must be on or before end date")

    source_clean = str(source or "").strip()
    if not source_clean or len(source_clean) > 300:
        raise ValidationError("source citation is required (1–300 characters)")

    url_clean = str(url or "").strip()
    try:
        _URL_VALIDATOR(url_clean)
    except ValidationError as exc:
        raise ValidationError("url must be a valid http or https URL") from exc
    if len(url_clean) > 1000:
        raise ValidationError("url must be at most 1000 characters")

    reviewer_clean = (str(reviewer or "").strip() or "admin")[:150]

    with transaction.atomic():
        max_rev = (
            EventReview.objects.select_for_update()
            .filter(series=series_clean, year=year_int)
            .aggregate(m=Max("revision"))["m"]
            or 0
        )
        next_rev = max_rev + 1
        review = EventReview.objects.create(
            series=series_clean,
            year=year_int,
            revision=next_rev,
            verification=verification_clean,
            start=start_date,
            end=end_date,
            source=source_clean,
            url=url_clean,
            reviewer=reviewer_clean,
            dataset=dataset,
        )
        AuditLog.objects.create(
            actor_username=reviewer_clean,
            actor_role="SUPER_ADMIN",
            action="EVENT_CALENDAR_REVIEWED",
            entity_type="EventReview",
            entity_id=f"{series_clean[:12]}:{year_int}:r{next_rev}",
            after_state_json=_serialize_review(review),
            description=(
                f"Recorded {verification_clean} revision {next_rev} for series "
                f"{series_clean[:12]} ({year_int}) from {source_clean}."
            ),
        )
    return _serialize_review(review)


def evidence_snapshot(dataset: str) -> list[dict]:
    """Return WorkbookEvent entries grouped by series with latest review per year & full revision history."""
    rows = list(WorkbookEvent.objects.filter(dataset=dataset).order_by("id"))
    if not rows:
        return []
    series_ids = {r.series for r in rows}
    reviews_by_series: dict[str, dict[int, list[dict]]] = defaultdict(lambda: defaultdict(list))
    for rev in EventReview.objects.filter(series__in=series_ids).order_by("year", "revision"):
        reviews_by_series[rev.series][rev.year].append(_serialize_review(rev))

    grouped: dict[str, dict] = {}
    for row in rows:
        ev = row.evidence or {}
        if row.series not in grouped:
            per_year = reviews_by_series.get(row.series, {})
            latest_reviews = {
                str(yr): revs[-1]
                for yr, revs in per_year.items()
                if revs
            }
            all_revisions = [
                r for yr in sorted(per_year) for r in per_year[yr]
            ]
            grouped[row.series] = dict(
                series=row.series,
                name=ev.get("name"),
                category=ev.get("category"),
                location=ev.get("location"),
                district=ev.get("district"),
                lunar=ev.get("lunar"),
                grouped=bool(ev.get("grouped")),
                depots=sorted(set(ev.get("depots") or [])),
                occurrences=[],
                latest_reviews=latest_reviews,
                revisions=all_revisions,
            )
        entry = grouped[row.series]
        entry["depots"] = sorted(set(entry["depots"]) | set(ev.get("depots") or []))
        if ev.get("grouped"):
            entry["grouped"] = True
        entry["occurrences"].append(dict(
            source_id=row.source_id,
            source=ev.get("source"),
            start=ev.get("start"),
            end=ev.get("end"),
            duration=ev.get("duration"),
            attendance=ev.get("attendance"),
            peak_days=ev.get("peak_days"),
            depots=ev.get("depots") or [],
            details=ev.get("details") or [],
        ))

    return sorted(grouped.values(), key=lambda item: (item.get("name") or "").lower())
