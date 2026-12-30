"""Reusable, fault-tolerant Excel (.xlsx) and CSV (.csv) dataset import pipeline.

Features:
- Read-only ingestion (never modifies or deletes original dataset files).
- Flexible column-alias resolution for inconsistent headers.
- Multi-format date/month parsing (e.g., 'Oct-2026', '2026-10-15', '15/08/2026', 'August 2026').
- Missing-value derivation & imputation with exact audit counts.
- Intra-file and database duplicate detection & skipping.
- Invalid/corrupt value rejection (negative counts, unparseable dates, missing route identifiers).
- Explicit Actual vs Synthetic data provenance tracking and Summary sheet reconciliation.
"""

from __future__ import annotations

import calendar
import re
from datetime import date, datetime
from io import BytesIO
from pathlib import Path
from typing import Any

import openpyxl
import pandas as pd
from django.conf import settings
from django.contrib.auth.models import User
from django.db import transaction

from .models import (
    AnnualCalendarImport,
    AuditLog,
    DataProvenanceChoices,
    DatasetImportLog,
    Depot,
    PassengerDemand,
    PassengerRecord,
    Route,
    TransportOperator,
)

MONTH_LOOKUP: dict[str, int] = {
    "jan": 1,
    "january": 1,
    "feb": 2,
    "february": 2,
    "mar": 3,
    "march": 3,
    "apr": 4,
    "april": 4,
    "may": 5,
    "jun": 6,
    "june": 6,
    "jul": 7,
    "july": 7,
    "aug": 8,
    "august": 8,
    "sep": 9,
    "sept": 9,
    "september": 9,
    "oct": 10,
    "october": 10,
    "nov": 11,
    "november": 11,
    "dec": 12,
    "december": 12,
}

MONTH_ABBR = {i: calendar.month_abbr[i] for i in range(1, 13)}

COLUMN_ALIASES: dict[str, list[str]] = {
    "depot": ["depot", "depot_name", "division", "unit", "depot_code"],
    "date": ["date", "period_date", "travel_date", "record_date", "period"],
    "month": ["month", "month_label", "month_name", "mon_year"],
    "year": ["year", "yr", "calendar_year"],
    "month_no": ["month_no", "month_num", "month_number", "mon_no"],
    "si_no": ["si_no", "sl_no", "s_no", "serial_no", "index"],
    "scch_no": ["scch_no", "schedule_no", "schedule", "route_code", "code", "scch"],
    "origin": ["from", "origin", "source", "start_point", "from_place"],
    "destination": ["to", "destination", "dest", "end_point", "to_place"],
    "route": ["route", "route_name", "corridor", "service_route"],
    "service_type": ["service_type", "service", "bus_type", "class"],
    "inter_intra": ["inter_intra", "jurisdiction", "operation_scope", "state_scope"],
    "shakthi": [
        "shakthi",
        "women",
        "female",
        "shakthi_passengers",
        "official_women",
        "sheet_shakthi",
    ],
    "non_shakthi": [
        "non_shakthi",
        "non-shakthi",
        "men",
        "male",
        "paid",
        "non_shakthi_passengers",
        "sheet_non_shakthi",
    ],
    "total": [
        "total",
        "total_passengers",
        "passengers",
        "ridership",
        "sheet_total",
        "official_total",
    ],
    "route_group": ["route_group", "event_group", "corridor_group", "belt", "group"],
    "festivals_events": [
        "festivals_events",
        "festivals_/_events",
        "festival",
        "events",
        "event_name",
    ],
    "data_type": ["data_type", "provenance", "record_type", "source_type"],
}


def _normalize_header(col: Any) -> str:
    s = str(col).strip().lower()
    s = re.sub(r"[^a-z0-9]+", "_", s).strip("_")
    return s


def resolve_column_mapping(columns: list[Any]) -> dict[str, str]:
    """Map raw dataframe column headers to canonical field names."""
    norm_to_raw = {_normalize_header(c): str(c) for c in columns}
    mapping: dict[str, str] = {}
    for canonical, aliases in COLUMN_ALIASES.items():
        for alias in aliases:
            norm_alias = _normalize_header(alias)
            if norm_alias in norm_to_raw:
                mapping[canonical] = norm_to_raw[norm_alias]
                break
    return mapping


def parse_flexible_period(
    raw_date: Any = None,
    raw_month: Any = None,
    raw_year: Any = None,
    raw_month_no: Any = None,
) -> tuple[int, int, date, str] | None:
    """Parse varied date/month representations into (year, month_no, period_date, month_label)."""
    year_val: int | None = None
    month_val: int | None = None

    if raw_year is not None and str(raw_year).strip() not in ("", "nan", "None"):
        try:
            y = int(float(str(raw_year).strip()))
            if 20 <= y < 100:
                y += 2000
            if 2000 <= y <= 2100:
                year_val = y
        except ValueError:
            pass

    if raw_month_no is not None and str(raw_month_no).strip() not in ("", "nan", "None"):
        try:
            m = int(float(str(raw_month_no).strip()))
            if 1 <= m <= 12:
                month_val = m
        except ValueError:
            pass

    for candidate in (raw_date, raw_month):
        if candidate is None or (isinstance(candidate, float) and pd.isna(candidate)):
            continue
        if isinstance(candidate, (datetime, pd.Timestamp)):
            return (
                candidate.year,
                candidate.month,
                candidate.date(),
                f"{MONTH_ABBR[candidate.month]}-{candidate.year}",
            )
        if isinstance(candidate, date):
            return (
                candidate.year,
                candidate.month,
                candidate,
                f"{MONTH_ABBR[candidate.month]}-{candidate.year}",
            )

        text = str(candidate).strip()
        if not text or text.lower() in ("nan", "none", "nat"):
            continue

        # Pattern: 'Apr-2025', 'Oct 2026', 'August/2026', 'Apr-25'
        m_match = re.match(r"^([A-Za-z]+)[-\s/_]+(\d{2,4})$", text)
        if m_match:
            m_key = m_match.group(1).lower()
            y_raw = int(m_match.group(2))
            if y_raw < 100:
                y_raw += 2000
            if m_key in MONTH_LOOKUP and 2000 <= y_raw <= 2100:
                m_num = MONTH_LOOKUP[m_key]
                return y_raw, m_num, date(y_raw, m_num, 1), f"{MONTH_ABBR[m_num]}-{y_raw}"

        # Pattern: '2026-10', '2026/08'
        ym_match = re.match(r"^(\d{4})[-/](\d{1,2})$", text)
        if ym_match:
            y_raw, m_num = int(ym_match.group(1)), int(ym_match.group(2))
            if 2000 <= y_raw <= 2100 and 1 <= m_num <= 12:
                return y_raw, m_num, date(y_raw, m_num, 1), f"{MONTH_ABBR[m_num]}-{y_raw}"

        if text.lower() in MONTH_LOOKUP and month_val is None:
            month_val = MONTH_LOOKUP[text.lower()]
            continue

        for fmt in (
            "%Y-%m-%d",
            "%d/%m/%Y",
            "%d-%m-%Y",
            "%m/%d/%Y",
            "%Y/%m/%d",
            "%d %b %Y",
            "%b %d, %Y",
        ):
            try:
                dt = datetime.strptime(text, fmt)
                return dt.year, dt.month, dt.date(), f"{MONTH_ABBR[dt.month]}-{dt.year}"
            except ValueError:
                continue

    if year_val is not None and month_val is not None:
        return (
            year_val,
            month_val,
            date(year_val, month_val, 1),
            f"{MONTH_ABBR[month_val]}-{year_val}",
        )
    return None


def _parse_clean_int(val: Any) -> int | None:
    if val is None or (isinstance(val, float) and pd.isna(val)):
        return None
    s = str(val).strip().replace(",", "")
    if s == "" or s.lower() in ("nan", "none", "null", "-"):
        return None
    try:
        number = float(s)
        return int(number) if number.is_integer() and abs(number) <= 2147483647 else None
    except ValueError:
        return None


def _clean_text(val: Any) -> str:
    if val is None or (isinstance(val, float) and pd.isna(val)):
        return ""
    s = str(val).strip()
    return "" if s.lower() in ("nan", "none", "null") else s


def classify_provenance(raw_data_type: str) -> tuple[str, str]:
    """Return (clean_v1_label, DataProvenanceChoices_value) distinguishing Actual vs Synthetic."""
    low = (raw_data_type or "").strip().lower()
    if "sim" in low:
        return "Simulation", DataProvenanceChoices.SIMULATION
    if "synth" in low or "virtual" in low:
        return "Synthetic", DataProvenanceChoices.SYNTHETIC_DATASET
    return "Actual", DataProvenanceChoices.ACTUAL_HISTORICAL


def _infer_depot_from_filename(file_name: str) -> str:
    low = file_name.lower()
    if "ramanagara" in low:
        return "Ramanagara"
    if "harohalli" in low:
        return "Harohalli"
    if "kanakapura" in low:
        return "Kanakapura"
    if "mysuru" in low or "mysore" in low:
        return "Mysuru"
    return "Ramanagara"


def inspect_builtin_workbooks_provenance() -> dict[str, Any]:
    """Read-only inspection of the original Excel workbooks in `data/` without modifying them."""
    data_dir = Path(settings.DATA_DIR)
    workbooks_report = []

    for xlsx_path in sorted(data_dir.glob("*.xlsx")):
        wb = openpyxl.load_workbook(xlsx_path, read_only=True, data_only=True)
        sheet_names = list(wb.sheetnames)
        notes_items = []
        if "Notes" in wb.sheetnames:
            ws_notes = wb["Notes"]
            for row in ws_notes.iter_rows(values_only=True):
                if row and (row[0] or (len(row) > 1 and row[1])):
                    k = str(row[0] or "").strip()
                    v = str(row[1] or "").strip() if len(row) > 1 else ""
                    if k and v:
                        notes_items.append({"topic": k, "detail": v})

        summary_rows = []
        if "Summary" in wb.sheetnames:
            ws_sum = wb["Summary"]
            for r_idx, row in enumerate(ws_sum.iter_rows(values_only=True), start=1):
                if r_idx >= 5 and row and row[0]:
                    label = str(row[0]).strip()
                    if label.upper().startswith(("TOTAL", "PRINTED", "CHECK")):
                        continue
                    summary_rows.append(
                        {
                            "month": label,
                            "official_women": _parse_clean_int(row[1]) or 0,
                            "official_men": _parse_clean_int(row[2]) or 0,
                            "official_total": _parse_clean_int(row[3]) or 0,
                            "sheet_shakthi": _parse_clean_int(row[4]) or 0,
                            "sheet_non_shakthi": _parse_clean_int(row[5]) or 0,
                            "sheet_total": _parse_clean_int(row[6]) or 0,
                            "diff": _parse_clean_int(row[7]) or 0,
                            "data_type": _clean_text(row[8] if len(row) > 8 else ""),
                            "festivals": _clean_text(row[9] if len(row) > 9 else ""),
                        }
                    )
        wb.close()
        workbooks_report.append(
            {
                "file_name": xlsx_path.name,
                "depot": _infer_depot_from_filename(xlsx_path.name),
                "sheet_count": len(sheet_names),
                "sheets": sheet_names,
                "summary_months": len(summary_rows),
                "actual_months": [
                    r["month"] for r in summary_rows if "actual" in r["data_type"].lower()
                ],
                "synthetic_months": [
                    r["month"] for r in summary_rows if "synth" in r["data_type"].lower()
                ],
                "summary_rows": summary_rows,
                "notes": notes_items,
            }
        )

    db_actual = PassengerDemand.objects.filter(
        is_simulation=False, provenance=DataProvenanceChoices.ACTUAL_HISTORICAL
    ).count()
    db_synthetic = PassengerDemand.objects.filter(
        is_simulation=False, provenance=DataProvenanceChoices.SYNTHETIC_DATASET
    ).count()
    db_simulation = PassengerDemand.objects.filter(is_simulation=True).count()

    annual_calendar_imports = [
        {
            "id": imp.id,
            "file_name": imp.file_name,
            "file_sha256": imp.file_sha256[:16],
            "worksheets": imp.worksheets_json or [],
            "monthly_entries_count": imp.monthly_entries_count,
            "extracted_events_count": imp.extracted_events_count,
            "unique_events_count": imp.unique_events_count,
            "duplicates_resolved_count": imp.duplicates_resolved_count,
            "discrepancies": imp.discrepancies_json or [],
            "imported_by": imp.imported_by,
            "imported_at": imp.imported_at.isoformat(),
        }
        for imp in AnnualCalendarImport.objects.all()[:10]
    ]

    return {
        "database_provenance_counts": {
            "actual_historical_rows": db_actual,
            "synthetic_dataset_rows": db_synthetic,
            "simulation_rows": db_simulation,
            "total_operational_rows": db_actual + db_synthetic,
        },
        "workbooks": workbooks_report,
        "annual_calendar_imports": annual_calendar_imports,
    }


def import_transport_dataset(
    file_source: Path | str | bytes | BytesIO,
    *,
    file_name: str | None = None,
    default_depot: str | None = None,
    sheet_name: str | None = None,
    skip_existing_duplicates: bool = True,
    dry_run: bool = False,
    imported_by: User | None = None,
) -> dict[str, Any]:
    """Import passenger ridership records from an Excel (.xlsx/.xls) or CSV (.csv) dataset."""
    if isinstance(file_source, (str, Path)):
        path = Path(file_source)
        resolved_name = file_name or path.name
        ext = path.suffix.lower().lstrip(".")
        raw_bytes = path.read_bytes()
    elif isinstance(file_source, bytes):
        resolved_name = file_name or "uploaded_dataset.csv"
        ext = Path(resolved_name).suffix.lower().lstrip(".")
        raw_bytes = file_source
    else:
        resolved_name = file_name or getattr(file_source, "name", "uploaded_dataset.csv")
        ext = Path(resolved_name).suffix.lower().lstrip(".")
        raw_bytes = file_source.read()

    if ext not in ("xlsx", "xls", "csv"):
        raise ValueError(f"Unsupported file format '.{ext}'. Expected .xlsx, .xls, or .csv.")

    selected_sheet = ""
    if ext in ("xlsx", "xls"):
        if ext == "xlsx":
            from zipfile import ZipFile, BadZipFile
            try:
                with ZipFile(BytesIO(raw_bytes)) as archive:
                    if sum(i.file_size for i in archive.infolist()) > 120_000_000:
                        raise ValueError("Expanded workbook exceeds 120 MB")
            except BadZipFile as exc:
                raise ValueError("Malformed workbook") from exc
        xls = pd.ExcelFile(BytesIO(raw_bytes))
        if sheet_name and sheet_name not in xls.sheet_names:
            raise ValueError("Worksheet not found")
        if sheet_name and sheet_name in xls.sheet_names:
            selected_sheet = sheet_name
        elif "Master_Data" in xls.sheet_names:
            selected_sheet = "Master_Data"
        else:
            selected_sheet = xls.sheet_names[0]
        df = pd.read_excel(xls, sheet_name=selected_sheet)
    else:
        df = pd.read_csv(BytesIO(raw_bytes))
        selected_sheet = "CSV"

    total_rows_read = len(df)
    col_map = resolve_column_mapping(list(df.columns))
    inferred_depot = default_depot or _infer_depot_from_filename(resolved_name)

    warnings: list[str] = []
    missing_cleaned = 0
    duplicates_skipped = 0
    invalid_rejected = 0
    actual_count = 0
    synthetic_count = 0

    known = {}
    if skip_existing_duplicates:
        for depot, year, month, code, free, paid, total in PassengerRecord.objects.values_list(
            "depot", "year", "month_no", "scch_no", "shakthi", "non_shakthi", "total"
        ):
            known[depot.casefold(), year, month, code.casefold()] = (free, paid, total)

    parsed_rows: list[dict[str, Any]] = []

    for idx, row in enumerate(df.to_dict(orient="records"), start=1):
        depot_val = _clean_text(row.get(col_map["depot"])) if "depot" in col_map else ""
        if not depot_val:
            depot_val = inferred_depot

        period = parse_flexible_period(
            raw_date=row.get(col_map["date"]) if "date" in col_map else None,
            raw_month=row.get(col_map["month"]) if "month" in col_map else None,
            raw_year=row.get(col_map["year"]) if "year" in col_map else None,
            raw_month_no=row.get(col_map["month_no"]) if "month_no" in col_map else None,
        )
        if period is None:
            invalid_rejected += 1
            if len(warnings) < 50:
                warnings.append(f"Row {idx}: Could not parse valid date/month/year.")
            continue
        year_val, month_no_val, period_date_val, month_label = period

        origin = _clean_text(row.get(col_map["origin"])) if "origin" in col_map else ""
        destination = (
            _clean_text(row.get(col_map["destination"])) if "destination" in col_map else ""
        )
        route_str = _clean_text(row.get(col_map["route"])) if "route" in col_map else ""

        if not route_str and origin and destination:
            route_str = f"{origin} -> {destination}"
            missing_cleaned += 1
        elif route_str and (not origin or not destination):
            parts = re.split(r"\s*(?:->|→| to |-)\s*", route_str, maxsplit=1)
            if len(parts) == 2:
                origin = origin or parts[0].strip()
                destination = destination or parts[1].strip()
                missing_cleaned += 1
            else:
                origin = origin or depot_val
                destination = destination or route_str
                missing_cleaned += 1

        if not route_str:
            invalid_rejected += 1
            if len(warnings) < 50:
                warnings.append(f"Row {idx}: Missing route, origin, and destination.")
            continue

        si_no = _parse_clean_int(row.get(col_map["si_no"])) if "si_no" in col_map else None
        if si_no is None or si_no <= 0:
            si_no = idx
            if "si_no" in col_map:
                missing_cleaned += 1

        scch_no = _clean_text(row.get(col_map["scch_no"])) if "scch_no" in col_map else ""
        if not scch_no:
            scch_no = f"AUTO-{origin[:3].upper()}-{destination[:3].upper()}-{si_no:02d}"
            missing_cleaned += 1

        # Passenger counts validation & missing derivation
        raw_sh = row.get(col_map["shakthi"]) if "shakthi" in col_map else None
        raw_nsh = row.get(col_map["non_shakthi"]) if "non_shakthi" in col_map else None
        raw_tot = row.get(col_map["total"]) if "total" in col_map else None

        shakthi = _parse_clean_int(raw_sh)
        non_shakthi = _parse_clean_int(raw_nsh)
        total = _parse_clean_int(raw_tot)

        counts = (shakthi, non_shakthi, total)
        malformed = any(value is None and _clean_text(raw).lower() not in ("", "-", "none", "null", "nan")
                        for value, raw in zip(counts, (raw_sh, raw_nsh, raw_tot)))
        if malformed or counts.count(None) > 1:
            invalid_rejected += 1
            warnings.append(f"Row {idx}: Provide at least two valid passenger counts.")
            continue
        if total is None:
            total = shakthi + non_shakthi
        elif shakthi is None:
            shakthi = total - non_shakthi
        elif non_shakthi is None:
            non_shakthi = total - shakthi
        if min(total, shakthi, non_shakthi) < 0 or total != shakthi + non_shakthi or total > 2147483647:
            invalid_rejected += 1
            warnings.append(f"Row {idx}: Negative or inconsistent passenger counts.")
            continue
        missing_cleaned += counts.count(None)

        service_type = (
            _clean_text(row.get(col_map["service_type"])) if "service_type" in col_map else ""
        )
        if not service_type:
            service_type = "Ordinary"
            missing_cleaned += 1

        inter_intra = (
            _clean_text(row.get(col_map["inter_intra"])) if "inter_intra" in col_map else ""
        )
        if not inter_intra:
            inter_intra = "Intra-State"

        route_group = (
            _clean_text(row.get(col_map["route_group"])) if "route_group" in col_map else ""
        )
        festivals_events = (
            _clean_text(row.get(col_map["festivals_events"]))
            if "festivals_events" in col_map
            else ""
        )
        raw_dtype = (
            _clean_text(row.get(col_map["data_type"])) if "data_type" in col_map else "Actual"
        )
        v1_dtype, prov_choice = classify_provenance(raw_dtype)

        key = (depot_val.casefold(), year_val, month_no_val, scch_no.casefold())
        values = (shakthi, non_shakthi, total)
        if key in known:
            if known[key] == values:
                duplicates_skipped += 1
            else:
                invalid_rejected += 1
                warnings.append(f"Row {idx}: Conflicting schedule month. Confirm correction before replacement.")
            continue
        known[key] = values
        if prov_choice == DataProvenanceChoices.ACTUAL_HISTORICAL:
            # Keep the source label for legacy readers, without certifying it as official.
            prov_choice = DataProvenanceChoices.MANUAL_REPORT
            if "data_type" not in col_map or not raw_dtype:
                v1_dtype = "Unverified"

        if prov_choice == DataProvenanceChoices.SYNTHETIC_DATASET:
            synthetic_count += 1
        else:
            actual_count += 1

        parsed_rows.append(
            {
                "depot": depot_val,
                "month": month_label,
                "year": year_val,
                "month_no": month_no_val,
                "period_date": period_date_val,
                "si_no": si_no,
                "scch_no": scch_no,
                "origin": origin,
                "destination": destination,
                "route": route_str,
                "service_type": service_type,
                "inter_intra": inter_intra,
                "shakthi": shakthi,
                "non_shakthi": non_shakthi,
                "total": total,
                "route_group": route_group,
                "festivals_events": festivals_events,
                "v1_dtype": v1_dtype,
                "provenance": prov_choice,
            }
        )

    rows_imported = 0
    log_id = None

    if not dry_run:
        with transaction.atomic():
            default_op, _ = TransportOperator.objects.get_or_create(
                code="KSRTC",
                defaults={"name": "Karnataka State Road Transport Corporation"},
            )
            depot_cache: dict[str, Depot] = {d.name: d for d in Depot.objects.all()}
            route_cache: dict[tuple[int, str], Route] = {
                (r.depot_id, r.code): r for r in Route.objects.all()
            }

            pr_batch: list[PassengerRecord] = []
            pd_batch: list[PassengerDemand] = []

            for item in parsed_rows:
                d_name = item["depot"]
                if d_name not in depot_cache:
                    code_base = re.sub(r"[^A-Z]", "", d_name.upper())[:4] or "DEP"
                    code_candidate = code_base
                    suffix = 1
                    while Depot.objects.filter(code=code_candidate).exists():
                        code_candidate = f"{code_base}{suffix}"
                        suffix += 1
                    depot_cache[d_name] = Depot.objects.create(
                        code=code_candidate,
                        name=d_name,
                        operator=default_op,
                        city=d_name,
                        latitude=12.7150,
                        longitude=77.2813,
                    )
                dep_obj = depot_cache[d_name]

                r_key = (dep_obj.id, item["scch_no"])
                if r_key not in route_cache:
                    route_cache[r_key] = Route.objects.create(
                        depot=dep_obj,
                        code=item["scch_no"],
                        name=item["route"],
                        operator=dep_obj.operator,
                        origin=item["origin"],
                        destination=item["destination"],
                        service_type=item["service_type"],
                        inter_intra=item["inter_intra"],
                        route_group=item["route_group"],
                    )
                rt_obj = route_cache[r_key]

                pr_batch.append(
                    PassengerRecord(
                        depot=d_name,
                        month=item["month"],
                        year=item["year"],
                        month_no=item["month_no"],
                        si_no=item["si_no"],
                        scch_no=item["scch_no"],
                        origin=item["origin"],
                        destination=item["destination"],
                        route=item["route"],
                        service_type=item["service_type"],
                        inter_intra=item["inter_intra"],
                        shakthi=item["shakthi"],
                        non_shakthi=item["non_shakthi"],
                        total=item["total"],
                        route_group=item["route_group"],
                        festivals_events=item["festivals_events"],
                        data_type=item["v1_dtype"],
                    )
                )

                pd_batch.append(
                    PassengerDemand(
                        depot=dep_obj,
                        route=rt_obj,
                        period_date=item["period_date"],
                        time_slot="IMPORTED_PERIOD",
                        year=item["year"],
                        month_no=item["month_no"],
                        day_of_week=item["period_date"].weekday(),
                        granularity="MONTHLY",
                        shakthi_passengers=item["shakthi"],
                        non_shakthi_passengers=item["non_shakthi"],
                        total_passengers=item["total"],
                        is_holiday=bool(item["festivals_events"]),
                        festival_or_event_name=item["festivals_events"][:250],
                        provenance=item["provenance"],
                        is_simulation=(item["provenance"] == DataProvenanceChoices.SIMULATION),
                    )
                )

            if pr_batch:
                PassengerRecord.objects.bulk_create(pr_batch, batch_size=1000)
                PassengerDemand.objects.bulk_create(pd_batch, batch_size=1000)
            rows_imported = len(pr_batch)

            import_log = DatasetImportLog.objects.create(
                file_name=resolved_name,
                file_format=ext.upper(),
                depot_label=inferred_depot,
                sheet_name=selected_sheet,
                total_rows_read=total_rows_read,
                rows_imported=rows_imported,
                actual_rows_count=actual_count,
                synthetic_rows_count=synthetic_count,
                duplicate_rows_skipped=duplicates_skipped,
                invalid_rows_rejected=invalid_rejected,
                missing_values_cleaned=missing_cleaned,
                columns_mapped_json=col_map,
                validation_warnings_json=warnings,
                status="SUCCESS" if rows_imported > 0 or duplicates_skipped > 0 else "NO_VALID_ROWS",
                imported_by=imported_by,
            )
            log_id = import_log.id

            AuditLog.objects.create(
                actor=imported_by,
                actor_username=imported_by.username if imported_by else "system",
                actor_role="ADMIN_OR_CLI",
                action="DATASET_IMPORTED",
                entity_type="DatasetImportLog",
                entity_id=str(import_log.id),
                after_state_json={
                    "file_name": resolved_name,
                    "rows_imported": rows_imported,
                    "actual_rows": actual_count,
                    "synthetic_rows": synthetic_count,
                },
                description=(
                    f"Imported {rows_imported} rows from {resolved_name} "
                    f"(Actual={actual_count}, Synthetic={synthetic_count}, "
                    f"DuplicatesSkipped={duplicates_skipped}, InvalidRejected={invalid_rejected})."
                ),
            )
    else:
        rows_imported = len(parsed_rows)

    return {
        "import_log_id": log_id,
        "file_name": resolved_name,
        "file_format": ext.upper(),
        "sheet_name": selected_sheet,
        "depot_default": inferred_depot,
        "dry_run": dry_run,
        "total_rows_read": total_rows_read,
        "rows_imported": rows_imported,
        "actual_rows_count": actual_count,
        "synthetic_rows_count": synthetic_count,
        "duplicate_rows_skipped": duplicates_skipped,
        "invalid_rows_rejected": invalid_rejected,
        "missing_values_cleaned": missing_cleaned,
        "columns_mapped": col_map,
        "validation_warnings": warnings,
    }
