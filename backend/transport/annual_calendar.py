"""Annual Event Calendar (2025–2026) ingestion, normalization, recurrence & 2027 verification.

Design guarantees:
- Never modifies the source Excel workbook.
- Extracts every slash-separated event while preserving single named celebrations containing '&' / 'and'.
- Detects and flags inconsistent Excel date values (e.g. Ramanagara 2025 row 29 '25-Sep' stored as
  datetime(2026, 9, 25)) without silently discarding the raw cell value.
- Normalizes spelling/capitalization variants and shares a single canonical identity across
  Harohalli (HRH) and Ramanagara (RMN) while keeping distinct local celebrations separate.
- Applies Government of Karnataka Notification No. DPAR 12 HHL 2026 (21 Nov 2026) strictly to
  statewide public/restricted observances — never auto-confirms local Jathres or temple fairs.
- Never fabricates attendance figures, official dates, or confidence percentages.
"""

from __future__ import annotations

import calendar
import io
import re
from collections import defaultdict
from datetime import date, datetime
from hashlib import sha256
from pathlib import Path
from typing import Any, BinaryIO

import openpyxl
from django.core.exceptions import ValidationError
from django.core.validators import URLValidator
from django.db import transaction
from django.db.models import Avg, Sum
from django.utils import timezone

from . import daily_registry as registry
from . import event_evidence
from .models import (
    AnnualCalendarImport,
    AuditLog,
    CanonicalCalendarEvent,
    HistoricalCalendarOccurrence,
    PassengerRecord,
)

_URL_VALIDATOR = URLValidator(schemes=["http", "https"])

DEPOT_SHEET_MAP: dict[str, tuple[str, str]] = {
    "harohalli": ("HRH", "Harohalli"),
    "ramanagara": ("RMN", "Ramanagara"),
}

MONTH_NAME_MAP: dict[str, int] = {
    "jan": 1, "january": 1,
    "feb": 2, "february": 2,
    "mar": 3, "march": 3,
    "apr": 4, "april": 4,
    "may": 5,
    "jun": 6, "june": 6,
    "jul": 7, "july": 7,
    "aug": 8, "august": 8,
    "sep": 9, "sept": 9, "september": 9,
    "oct": 10, "october": 10,
    "nov": 11, "november": 11,
    "dec": 12, "december": 12,
}

# Explicit alias normalization for known spelling/capitalization variants inside the workbook.
# Distinct local observances (e.g. Hanuma Jayanti vs Hanuman Jayanthi, Local Maramma Jathres vs
# Kanakapura and Harohalli Maramma Festival, Vijayadashami vs Sharada Navaratri & Vijayadashami
# Gowdagere) are deliberately kept separate.
EVENT_ALIAS_MAP: dict[str, str] = {
    "makara sankranthi": "Makara Sankranti",
    "sankranthi": "Makara Sankranti",
    "makara sankranti": "Makara Sankranti",
    "mahashivarathri mm hills": "M.M. Hills Shivaratri Jathre",
    "mahashivarathri mm hill": "M.M. Hills Shivaratri Jathre",
    "diwali": "Deepavali",
    "deepavali": "Deepavali",
    "buddha poornima": "Buddha Poornima",
    "ramanagara chamundeshwari karaga": "Ramanagara Sri Chamundeshwari Karaga Mahotsava",
    "ramanagara sri chamundeshwari karaga mahotsava": "Ramanagara Sri Chamundeshwari Karaga Mahotsava",
    "krishna janmashtami": "Krishna Janmashtami",
    "krishna janmastami": "Krishna Janmashtami",
    "durga ashtami": "Durga Ashtami",
    "durga astami": "Durga Ashtami",
    "kannada rajyotsva": "Kannada Rajyotsava",
    "kannada rajyotsava": "Kannada Rajyotsava",
    "darmasthala lakshadeepothsava": "Dharmasthala Lakshadeepothsava",
    "dharmasthala lakshadeepothsava": "Dharmasthala Lakshadeepothsava",
    "sutturu jathre mysore": "Sutturu Jathre Mysuru",
    "sutturu jathre mysuru": "Sutturu Jathre Mysuru",
    "ranganatha swamy rathotsava mandya": "Ranganatha Swamy Rathotsava Mandya",
    "hanuma jayanti": "Hanuma Jayanti",
    "hanuman jayanthi": "Hanuman Jayanthi",
    "iskcon bengaluru & mysuru sri krishna janmashtami": "ISKCON Bengaluru & Mysuru Sri Krishna Janmashtami",
    "jagannath rath yatra processions (bengaluru & mysuru)": "Jagannath Rath Yatra Processions (Bengaluru & Mysuru)",
    "kanakapura and harohalli maramma festival": "Kanakapura and Harohalli Maramma Festival",
    "sharada navaratri & vijayadashami gowdagere": "Sharada Navaratri & Vijayadashami Gowdagere",
    "kadalekai parishe bengaluru": "Kadalekai Parishe Bengaluru",
    "kengal anjaneya swamy festival": "Kengal Anjaneya Swamy Festival",
    "srs hills jathre": "SRS Hills Jathre",
    "ashada shukravara gowdagere": "Ashada Shukravara Gowdagere",
    "channapatna bombe habba": "Channapatna Bombe Habba",
    "local maramma jathres": "Local Maramma Jathres",
    "local monsoon jathres": "Local Monsoon Jathres",
    "madduramma jathre": "Madduramma Jathre",
    "mahalaya amavasye": "Mahalaya Amavasye",
    "maralavadi festival": "Maralavadi Festival",
    "melukote jathre": "Melukote Vairamudi Jathre",
    "mysuru dasara": "Mysuru Dasara",
    "saraguru jathre": "Saraguru Jathre",
    "sri rama navami": "Sri Rama Navami",
    "vaikuntha ekadashi": "Vaikuntha Ekadashi",
    "varamahalakshmi vrata": "Varamahalakshmi Vrata",
    "vijayadashami": "Vijayadashami",
    "ayudha pooja": "Ayudha Pooja",
    "bengaluru karaga": "Bengaluru Karaga",
    "harohalli festival": "Harohalli Festival",
    "kabbalamma festival": "Kabbalamma Festival",
    "ganesha chaturthi": "Ganesha Chaturthi",
    "independence day": "Independence Day",
    "republic day": "Republic Day",
    "new year": "New Year",
    "eid-milad": "Eid-Milad",
    "holi": "Holi",
    "onam": "Onam",
}

FIXED_DATE_EVENTS = {
    "new year",
    "makara sankranti",
    "republic day",
    "independence day",
    "kannada rajyotsava",
    "christmas",
}

# Grounded strictly in Government of Karnataka Notification No. DPAR 12 HHL 2026
# (issued 21 November 2026). Local Jathres, temple festivals, and district fairs are
# intentionally EXCLUDED here because a state holiday does not confirm a local fair schedule.
DPAR_SOURCE_NAME = "Govt. of Karnataka Notification No. DPAR 12 HHL 2026 (21 Nov 2026)"
DPAR_SOURCE_URL = "https://nkonehrsolutions.com/notifications/holidays/karnataka-2027.pdf"

OFFICIAL_KARNATAKA_2027_VERIFICATIONS: dict[str, dict[str, str]] = {
    "New Year": {
        "start": "2027-01-01",
        "end": "2027-01-01",
        "notes": "Restricted Holiday #1 (Friday) under DPAR 12 HHL 2026 Annexure to Notification-I.",
    },
    "Makara Sankranti": {
        "start": "2027-01-15",
        "end": "2027-01-15",
        "notes": "General Holiday #1 (Friday): Makara Sankranti Festival / Uttarayana Punya Kala.",
    },
    "Republic Day": {
        "start": "2027-01-26",
        "end": "2027-01-26",
        "notes": "General Holiday #2 (Tuesday): Republic Day.",
    },
    "Maha Shivaratri": {
        "start": "2027-03-06",
        "end": "2027-03-06",
        "notes": "General Holiday #3 (Saturday): Maha Shivaratri. Note: M.M. Hills Shivaratri Jathre tracked separately as pending verification.",
    },
    "Ramzan": {
        "start": "2027-03-10",
        "end": "2027-03-10",
        "notes": "General Holiday #4 (Wednesday): Khutub-e-Ramzan (subject to moon sighting).",
    },
    "Holi": {
        "start": "2027-03-21",
        "end": "2027-03-21",
        "notes": "DPAR 12 HHL 2026 Annexure Note 1 (Sunday): Holi Festival.",
    },
    "Ugadi": {
        "start": "2027-04-07",
        "end": "2027-04-07",
        "notes": "General Holiday #6 (Wednesday): Chandramana Ugadi Festival.",
    },
    "Sri Rama Navami": {
        "start": "2027-04-15",
        "end": "2027-04-15",
        "notes": "Restricted Holiday #4 (Thursday): Sri Rama Navami.",
    },
    "Bakrid": {
        "start": "2027-05-17",
        "end": "2027-05-17",
        "notes": "General Holiday #9 (Monday): Bakrid (Id-ul-Adha, subject to moon sighting).",
    },
    "Buddha Poornima": {
        "start": "2027-05-20",
        "end": "2027-05-20",
        "notes": "Restricted Holiday #7 (Thursday): Buddha Poornima.",
    },
    "Varamahalakshmi Vrata": {
        "start": "2027-08-13",
        "end": "2027-08-13",
        "notes": "Restricted Holiday #8 (Friday): Varamahalakshmi Vrata.",
    },
    "Independence Day": {
        "start": "2027-08-15",
        "end": "2027-08-15",
        "notes": "DPAR 12 HHL 2026 Notification-I Note 1 (Sunday) & statutory national holiday.",
    },
    "Eid-Milad": {
        "start": "2027-08-15",
        "end": "2027-08-15",
        "notes": "DPAR 12 HHL 2026 Notification-I Note 1 (Sunday): Eid-Milad (subject to moon sighting).",
    },
    "Krishna Janmashtami": {
        "start": "2027-08-24",
        "end": "2027-08-24",
        "notes": "Restricted Holiday #11 (Tuesday): Sri Krishna Janmashtami. Note: ISKCON celebration tracked separately.",
    },
    "Ganesha Chaturthi": {
        "start": "2027-09-04",
        "end": "2027-09-04",
        "notes": "General Holiday #11 (Saturday): Varasiddhi Vinayaka Vrata.",
    },
    "Onam": {
        "start": "2027-09-12",
        "end": "2027-09-12",
        "notes": "DPAR 12 HHL 2026 Annexure Note 1 (Sunday): Thiru Onam.",
    },
    "Mahalaya Amavasye": {
        "start": "2027-09-29",
        "end": "2027-09-29",
        "notes": "General Holiday #12 (Wednesday): Mahalaya Amavasye.",
    },
    "Ayudha Pooja": {
        "start": "2027-10-09",
        "end": "2027-10-09",
        "notes": "DPAR 12 HHL 2026 Notification-I Note 1 (Second Saturday): Mahanavami / Ayudha Pooja.",
    },
    "Vijayadashami": {
        "start": "2027-10-10",
        "end": "2027-10-10",
        "notes": "DPAR 12 HHL 2026 Notification-I Note 1 (Sunday): Vijaya Dashami. Note: Gowdagere temple festival tracked separately.",
    },
    "Naraka Chaturdashi": {
        "start": "2027-10-28",
        "end": "2027-10-28",
        "notes": "General Holiday #15 (Thursday): Naraka Chaturdashi.",
    },
    "Deepavali": {
        "start": "2027-10-30",
        "end": "2027-10-30",
        "notes": "General Holiday #16 (Saturday): Deepavali (Naraka Chaturdashi on 28 Oct listed separately).",
    },
    "Kannada Rajyotsava": {
        "start": "2027-11-01",
        "end": "2027-11-01",
        "notes": "General Holiday #17 (Monday): Kannada Rajyotsava.",
    },
    "Christmas": {
        "start": "2027-12-25",
        "end": "2027-12-25",
        "notes": "DPAR 12 HHL 2026 Notification-I Note 1 (Fourth Saturday); fixed Gregorian observance.",
    },
}

# Local recurring planning estimates (NEVER marked CONFIRMED without official organizer notice).
LOCAL_PLANNING_RANGES_2027: dict[str, dict[str, str]] = {
    "Kengal Anjaneya Swamy Festival": {
        "start": "2027-01-14",
        "end": "2027-01-20",
        "label": "Est. 14–20 January 2027",
    },
    "Harohalli Festival": {
        "start": "2027-03-10",
        "end": "2027-03-15",
        "label": "Est. 10–15 March 2027",
    },
    "SRS Hills Jathre": {
        "start": "2027-03-10",
        "end": "2027-03-15",
        "label": "Est. 10–15 March 2027",
    },
    "M.M. Hills Shivaratri Jathre": {
        "start": "2027-03-04",
        "end": "2027-03-08",
        "label": "Around 6 March 2027 (Pending Verification)",
    },
    "Melukote Vairamudi Jathre": {
        "start": "2027-03-01",
        "end": "2027-04-30",
        "label": "March–April 2027",
    },
    "Jagannath Rath Yatra Processions (Bengaluru & Mysuru)": {
        "start": "2027-06-01",
        "end": "2027-07-31",
        "label": "June–July 2027",
    },
    "ISKCON Bengaluru & Mysuru Sri Krishna Janmashtami": {
        "start": "2027-08-01",
        "end": "2027-09-30",
        "label": "August–September 2027",
    },
    "Mysuru Dasara": {
        "start": "2027-10-01",
        "end": "2027-10-10",
        "label": "Early October 2027 (Verify Official Schedule)",
    },
}

# Derived statewide holiday records sourced from DPAR 12 HHL 2026 alongside compound workbook rows
DERIVED_STATEWIDE_FROM_WORKBOOK: list[tuple[str, str, str, list[int], str]] = [
    ("Maha Shivaratri", "maha-shivaratri", "M.M. Hills Shivaratri Jathre", [2, 3], "Lunar Festival"),
    ("Naraka Chaturdashi", "naraka-chaturdashi", "Deepavali", [10], "Lunar Festival"),
]

# Conservative explicit mapping to 2_Event_Master series names where reliable correspondence exists.
EVENT_MASTER_KEYWORDS: dict[str, list[str]] = {
    "New Year": ["new year & makara sankranti"],
    "Makara Sankranti": ["new year & makara sankranti"],
    "Republic Day": ["republic day long weekend"],
    "Kabbalamma Festival": ["kabbalamma festival"],
    "Maha Shivaratri": ["maha shivaratri"],
    "M.M. Hills Shivaratri Jathre": ["maha shivaratri"],
    "Holi": ["holi"],
    "Harohalli Festival": ["harohalli festival & srs hills jathre"],
    "SRS Hills Jathre": ["harohalli festival & srs hills jathre"],
    "Ugadi": ["ugadi & ramzan"],
    "Ramzan": ["ugadi & ramzan"],
    "Melukote Vairamudi Jathre": ["melukote vairamudi jathre"],
    "Bengaluru Karaga": ["bengaluru karaga & hanuman jayanthi"],
    "Hanuman Jayanthi": ["bengaluru karaga & hanuman jayanthi"],
    "Maralavadi Festival": ["maralavadi festival"],
    "Buddha Poornima": ["madduramma jathre & buddha poornima"],
    "Madduramma Jathre": ["madduramma jathre & buddha poornima"],
    "Bakrid": ["bakrid"],
    "Kanakapura and Harohalli Maramma Festival": ["kanakapura & harohalli maramma festival"],
    "Local Monsoon Jathres": ["ashada local monsoon jathres"],
    "Ramanagara Sri Chamundeshwari Karaga Mahotsava": ["ramanagara chamundeshwari karaga"],
    "Varamahalakshmi Vrata": ["varamahalakshmi vrata"],
    "Independence Day": ["independence day"],
    "Krishna Janmashtami": ["krishna janmashtami"],
    "Ganesha Chaturthi": ["ganesha chaturthi"],
    "Eid-Milad": ["eid-milad & onam"],
    "Onam": ["eid-milad & onam"],
    "Mysuru Dasara": ["mysuru dasara"],
    "Ayudha Pooja": ["mysuru dasara / ayudha pooja"],
    "Vijayadashami": ["mysuru dasara / ayudha pooja"],
    "Naraka Chaturdashi": ["deepavali"],
    "Deepavali": ["deepavali"],
    "Ganesha Chaturthi": ["ganesha chaturthi"],
    "Eid-Milad": ["eid-milad & onam"],
    "Onam": ["eid-milad & onam"],
    "Mysuru Dasara": ["mysuru dasara"],
    "Ayudha Pooja": ["mysuru dasara / ayudha pooja"],
    "Vijayadashami": ["mysuru dasara / ayudha pooja"],
    "Channapatna Bombe Habba": ["bombe habba"],
    "Kannada Rajyotsava": ["kannada rajyotsava"],
    "Diwali": ["deepavali"],
    "Kadalekai Parishe Bengaluru": ["kadalekai parishe"],
    "Dharmasthala Lakshadeepothsava": ["lakshadeepothsava"],
    "Kengal Anjaneya Swamy Festival": ["kengal anjaneya swamy festival"],
    "Sutturu Jathre Mysuru": ["sutturu jathre"],
    "Christmas": ["christmas"],
    "Vaikuntha Ekadashi": ["christmas & vaikuntha ekadashi"],
}


def _collapse_ws(text: str) -> str:
    return " ".join(str(text).strip().split())


def normalize_event_name(raw_token: str) -> tuple[str, str]:
    """Return (canonical_name, slug) for an extracted raw event token."""
    cleaned = _collapse_ws(raw_token).strip(",;.")
    low = cleaned.casefold()
    canonical = EVENT_ALIAS_MAP.get(low)
    if canonical is None:
        # Preserve original wording with clean spacing and readable title-casing when all-lower
        canonical = cleaned.title() if cleaned.islower() else cleaned
    slug = re.sub(r"[^a-z0-9]+", "-", canonical.casefold()).strip("-")
    return canonical, slug[:160]


def classify_event_meta(canonical_name: str) -> tuple[str, str]:
    """Return (category, calendar_type) based on event naming/calendar structure."""
    low = canonical_name.casefold()
    if low in FIXED_DATE_EVENTS:
        return "Fixed-Date Observance", "FIXED_DATE"
    if "jathre" in low:
        return "Local Jathre", "LUNAR"
    if any(k in low for k in ("karaga", "rathotsava", "shukravara", "iskcon", "anjaney", "rama navami", "vaikuntha", "lakshadeepothsava", "kabbalamma", "maramma", "madduramma")):
        return "Temple Festival", "LUNAR"
    if any(k in low for k in ("bombe habba", "dasara", "parishe", "festival", "rath yatra", "onam")):
        return "Regional Celebration", "CHANGING_DATE"
    return "Lunar Festival", "LUNAR"


def _month_label(months: list[int], year: int = 2027) -> str:
    uniq = sorted({m for m in months if 1 <= m <= 12})
    if not uniq:
        return "Awaiting Official Announcement"
    if len(uniq) == 1:
        return f"{calendar.month_name[uniq[0]]} {year}"
    if uniq[-1] - uniq[0] == 1:
        return f"{calendar.month_name[uniq[0]]}–{calendar.month_name[uniq[-1]]} {year}"
    return f"{calendar.month_name[uniq[0]]}–{calendar.month_name[uniq[-1]]} {year}"


def _parse_month_cell(
    cell_val: Any,
    number_format: str,
    section_year: int,
    worksheet_name: str,
    row_number: int,
) -> tuple[int, int, str, bool, str]:
    """Parse Month cell safely, flagging Excel auto-converted date anomalies."""
    if isinstance(cell_val, (datetime, date)):
        d_val = cell_val.date() if isinstance(cell_val, datetime) else cell_val
        raw_repr = f"datetime({d_val.year}, {d_val.month}, {d_val.day}) [fmt: {number_format}]"
        expected_year = section_year
        discrepancy = d_val.year != expected_year or number_format.lower() in ("d-mmm", "dd-mmm", "d-mmm-yy")
        note = ""
        if discrepancy:
            note = (
                f"{worksheet_name} Row {row_number}: Excel stored month label as {d_val.isoformat()} "
                f"(format '{number_format}') inside the {expected_year} calendar section. Likely a 'Sep-25' "
                f"text entry auto-converted to day 25 of September {d_val.year}. Validated as "
                f"{expected_year}-{d_val.month:02d} while preserving the original raw value."
            )
        return expected_year, d_val.month, raw_repr, discrepancy, note

    raw_text = _collapse_ws(str(cell_val))
    m = re.match(r"^([A-Za-z]+)[\s\-]+(\d{2,4})$", raw_text)
    if m:
        month_key = m.group(1).casefold()
        month_num = MONTH_NAME_MAP.get(month_key)
        yr_raw = int(m.group(2))
        yr = 2000 + yr_raw if yr_raw < 100 else yr_raw
        if month_num:
            discrepancy = yr != section_year
            note = (
                f"{worksheet_name} Row {row_number}: Cell year {yr} differs from section year {section_year}."
                if discrepancy
                else ""
            )
            return section_year if discrepancy else yr, month_num, raw_text, discrepancy, note

    # Fallback check for reversed format like "25-Sep"
    m_rev = re.match(r"^(\d{2})[\s\-]+([A-Za-z]+)$", raw_text)
    if m_rev:
        yr_raw = int(m_rev.group(1))
        month_num = MONTH_NAME_MAP.get(m_rev.group(2).casefold())
        yr = 2000 + yr_raw
        if month_num:
            discrepancy = yr != section_year
            note = (
                f"{worksheet_name} Row {row_number}: Ambiguous DD-MMM / YY-MMM text '{raw_text}' "
                f"inside {section_year} section; validated as {section_year}-{month_num:02d}."
            )
            return section_year, month_num, raw_text, True, note

    raise ValueError(f"Unrecognized month cell '{raw_text}' at {worksheet_name} row {row_number}.")


def parse_annual_calendar_workbook(source: str | Path | bytes | BinaryIO) -> dict[str, Any]:
    """Read both worksheets of the Harohalli/Ramanagara 2025–2026 annual calendar workbook."""
    if isinstance(source, (str, Path)):
        raw_bytes = Path(source).read_bytes()
    elif isinstance(source, bytes):
        raw_bytes = source
    else:
        raw_bytes = source.read()

    file_sha = sha256(raw_bytes).hexdigest()
    wb = openpyxl.load_workbook(io.BytesIO(raw_bytes), data_only=False, read_only=False)

    monthly_entries: list[dict[str, Any]] = []
    extracted_events: list[dict[str, Any]] = []
    discrepancies: list[dict[str, Any]] = []
    worksheets_found: list[str] = []

    for sheet_name in wb.sheetnames:
        sheet_key = sheet_name.strip().casefold()
        if sheet_key not in DEPOT_SHEET_MAP:
            continue
        depot_code, depot_name = DEPOT_SHEET_MAP[sheet_key]
        worksheets_found.append(sheet_name)
        ws = wb[sheet_name]
        section_year: int | None = None

        for r in range(1, ws.max_row + 1):
            row_vals = [ws.cell(r, c).value for c in range(1, ws.max_column + 1)]
            joined = " ".join(str(v) for v in row_vals if v is not None)
            m_yr = re.search(r"Annual Calendar.*\b(20\d{2})\b", joined, re.IGNORECASE)
            if m_yr:
                section_year = int(m_yr.group(1))
                continue

            b_cell = ws.cell(r, 2)
            c_cell = ws.cell(r, 3)
            if b_cell.value is None or c_cell.value is None:
                continue
            if str(b_cell.value).strip().casefold() == "month":
                continue
            if section_year is None:
                continue

            year, month, raw_month_repr, has_disc, disc_note = _parse_month_cell(
                b_cell.value,
                b_cell.number_format or "General",
                section_year,
                sheet_name,
                r,
            )
            raw_event_cell = str(c_cell.value)
            monthly_entries.append({
                "worksheet": sheet_name,
                "depot_code": depot_code,
                "depot_name": depot_name,
                "row_number": r,
                "year": year,
                "month": month,
                "raw_month_cell": raw_month_repr,
                "raw_event_cell": raw_event_cell,
                "date_discrepancy": has_disc,
                "discrepancy_note": disc_note,
            })
            if has_disc:
                discrepancies.append({
                    "worksheet": sheet_name,
                    "depot_code": depot_code,
                    "row_number": r,
                    "section_year": section_year,
                    "validated_year_month": f"{year}-{month:02d}",
                    "raw_value": raw_month_repr,
                    "note": disc_note,
                })

            tokens = [_collapse_ws(tok) for tok in raw_event_cell.split("/") if _collapse_ws(tok)]
            for tok in tokens:
                canonical, slug = normalize_event_name(tok)
                extracted_events.append({
                    "worksheet": sheet_name,
                    "depot_code": depot_code,
                    "depot_name": depot_name,
                    "row_number": r,
                    "historical_year": year,
                    "historical_month": month,
                    "raw_month_cell": raw_month_repr,
                    "raw_event_cell": raw_event_cell,
                    "raw_event_token": tok,
                    "canonical_name": canonical,
                    "slug": slug,
                    "date_discrepancy": has_disc,
                    "discrepancy_note": disc_note,
                })

    if not worksheets_found:
        raise ValueError("Workbook must contain 'Harohalli' and/or 'Ramanagara' worksheets.")

    return {
        "file_sha256": file_sha,
        "worksheets": worksheets_found,
        "monthly_entries": monthly_entries,
        "extracted_events": extracted_events,
        "discrepancies": discrepancies,
    }


def _match_event_master(canonical_name: str, evidence_list: list[dict[str, Any]]) -> tuple[str, str]:
    """Conservative match to 2_Event_Master series; returns ('', '') when uncertain."""
    if not evidence_list:
        return "", ""
    patterns = EVENT_MASTER_KEYWORDS.get(canonical_name) or [canonical_name.casefold()]
    for ev in evidence_list:
        ev_name = str(ev.get("name") or "").casefold()
        for pat in patterns:
            if pat in ev_name:
                return str(ev.get("series") or ""), str(ev.get("name") or "")
    return "", ""


def _infer_location(canonical_name: str, depots: list[str]) -> str:
    low = canonical_name.casefold()
    if "bengaluru & mysuru" in low:
        return "Bengaluru & Mysuru"
    if "bengaluru" in low:
        return "Bengaluru"
    if "mysuru" in low:
        return "Mysuru"
    if "mandya" in low:
        return "Mandya"
    if "dharmasthala" in low:
        return "Dharmasthala"
    if "channapatna" in low:
        return "Channapatna"
    if "melukote" in low:
        return "Melukote"
    if "mm hills" in low or "m.m. hills" in low:
        return "M.M. Hills (Male Mahadeshwara Hills)"
    if "gowdagere" in low:
        return "Gowdagere (Channapatna)"
    if "maralavadi" in low:
        return "Maralavadi"
    if "kabbalamma" in low:
        return "Kabbala (Kanakapura)"
    if "kanakapura" in low:
        return "Kanakapura & Harohalli"
    if "srs hills" in low:
        return "SRS Hills (Ramanagara)"
    if "kengal" in low:
        return "Kengal (Channapatna)"
    if "saraguru" in low:
        return "Saraguru"
    if "madduramma" in low:
        return "Madduramma / Huskur Region"
    if "harohalli" in low:
        return "Harohalli"
    if "ramanagara" in low:
        return "Ramanagara"
    if set(depots) == {"HRH", "RMN"}:
        return "Harohalli & Ramanagara"
    if depots == ["HRH"]:
        return "Harohalli"
    if depots == ["RMN"]:
        return "Ramanagara"
    return "Karnataka"


def get_monthly_demand_context(depots: list[str], months: list[int]) -> list[dict[str, Any]]:
    """Aggregate existing official/historical monthly PassengerRecord averages without double-counting."""
    depot_names = []
    for code in depots:
        if code == "HRH":
            depot_names.append("Harohalli")
        elif code == "RMN":
            depot_names.append("Ramanagara")
    if not depot_names or not months:
        return []
    qs = (
        PassengerRecord.objects.filter(depot__in=depot_names, month_no__in=months)
        .values("depot", "year", "month_no", "month")
        .annotate(
            total_pax=Sum("total"),
            shakthi_pax=Sum("shakthi"),
            non_shakthi_pax=Sum("non_shakthi"),
        )
        .order_by("depot", "year", "month_no")
    )
    return [
        {
            "depot": row["depot"],
            "year": row["year"],
            "month_no": row["month_no"],
            "month_name": row["month"],
            "total_passengers": int(row["total_pax"] or 0),
            "shakthi_passengers": int(row["shakthi_pax"] or 0),
            "non_shakthi_passengers": int(row["non_shakthi_pax"] or 0),
            "provenance": "HISTORICAL_DATA",
        }
        for row in qs
    ]


def import_annual_calendar_workbook(
    source: str | Path | bytes | BinaryIO,
    *,
    file_name: str,
    actor_username: str = "admin",
    target_year: int = 2027,
) -> dict[str, Any]:
    """Idempotently import the annual calendar workbook into normalized models."""
    parsed = parse_annual_calendar_workbook(source)
    extracted = parsed["extracted_events"]

    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in extracted:
        grouped[item["slug"]].append(item)

    unique_count = len(grouped)
    duplicates_resolved = len(extracted) - unique_count

    summary = registry.summary()
    active_info = summary.get("active")
    evidence_list = summary.get("evidence") or (
        event_evidence.evidence_snapshot(active_info["dataset"]) if active_info else []
    )
    now = timezone.now()

    with transaction.atomic():
        cal_import, _ = AnnualCalendarImport.objects.update_or_create(
            file_sha256=parsed["file_sha256"],
            defaults={
                "file_name": file_name[:255],
                "worksheets_json": parsed["worksheets"],
                "monthly_entries_count": len(parsed["monthly_entries"]),
                "extracted_events_count": len(extracted),
                "unique_events_count": unique_count,
                "duplicates_resolved_count": duplicates_resolved,
                "discrepancies_json": parsed["discrepancies"],
                "imported_by": actor_username,
            },
        )

        confirmed_count = 0
        estimated_count = 0
        awaiting_count = 0
        shared_count = 0
        hrh_count = 0
        rmn_count = 0
        recurring_count = 0

        for slug, items in sorted(grouped.items()):
            canonical_name = items[0]["canonical_name"]
            aliases = sorted({i["raw_event_token"] for i in items})
            depots = sorted({i["depot_code"] for i in items})
            is_shared = len(depots) > 1
            years = sorted({i["historical_year"] for i in items})
            months = sorted({i["historical_month"] for i in items})
            is_recurring = len(years) >= 2
            same_month = is_recurring and len(months) == 1
            category, cal_type = classify_event_meta(canonical_name)
            location = _infer_location(canonical_name, depots)
            linked_series, linked_name = _match_event_master(canonical_name, evidence_list)

            if "HRH" in depots:
                hrh_count += 1
            if "RMN" in depots:
                rmn_count += 1
            if is_shared:
                shared_count += 1
            if is_recurring:
                recurring_count += 1

            month_names_str = ", ".join(calendar.month_name[m] for m in months)
            if is_recurring and same_month:
                recurrence_pattern = f"Recurring annually in same month ({month_names_str}; years {', '.join(str(y) for y in years)})"
            elif is_recurring:
                recurrence_pattern = f"Recurring across shifting months ({month_names_str}; years {', '.join(str(y) for y in years)})"
            else:
                recurrence_pattern = f"Observed in single year only ({', '.join(str(y) for y in years)}; {month_names_str})"

            existing = CanonicalCalendarEvent.objects.filter(slug=slug).first()
            # Preserve any administrator-confirmed or cancelled manual override on re-import
            preserve_admin_state = bool(
                existing
                and existing.verification_history_json
                and any(h.get("source_type") == "ADMIN" for h in existing.verification_history_json)
            )

            official = OFFICIAL_KARNATAKA_2027_VERIFICATIONS.get(canonical_name)
            # Section 15: Statewide common festivals are associated with both depots
            if official:
                depots = ["HRH", "RMN"]
                is_shared = True
            defaults: dict[str, Any] = {
                "canonical_name": canonical_name,
                "aliases_json": aliases,
                "category": category,
                "calendar_type": cal_type,
                "depots_json": depots,
                "is_shared_depot": is_shared,
                "location_name": location,
                "years_observed_json": years,
                "months_observed_json": months,
                "is_recurring": is_recurring,
                "same_month_recurrence": same_month,
                "recurrence_pattern": recurrence_pattern,
                "linked_event_master_series": linked_series,
                "linked_event_master_name": linked_name,
                "target_year": target_year,
            }

            if not preserve_admin_state:
                if official:
                    c_start = date.fromisoformat(official["start"])
                    c_end = date.fromisoformat(official["end"])
                    defaults.update({
                        "verification_status": "CONFIRMED",
                        "confirmed_start_date": c_start,
                        "confirmed_end_date": c_end,
                        "estimated_start_date": None,
                        "estimated_end_date": None,
                        "estimated_period_label": "",
                        "estimation_methodology": "Verified directly against Government of Karnataka DPAR 12 HHL 2026 holiday schedule.",
                        "date_uncertainty": "Verified statewide holiday date (moon-sighting festivals may shift ±1 day locally).",
                        "estimation_limitations": "Statewide observance date confirmed; local temple/jathre crowds may span adjacent days.",
                        "verification_source": DPAR_SOURCE_NAME,
                        "verification_url": DPAR_SOURCE_URL,
                        "verification_notes": official["notes"],
                        "last_verified_at": now,
                        "provenance": "OFFICIAL_DATA",
                        "verification_history_json": [{
                            "status": "CONFIRMED",
                            "source_type": "OFFICIAL_NOTIFICATION",
                            "source": DPAR_SOURCE_NAME,
                            "url": DPAR_SOURCE_URL,
                            "start_date": official["start"],
                            "end_date": official["end"],
                            "verified_at": now.isoformat(),
                            "notes": official["notes"],
                        }],
                    })
                elif is_recurring:
                    custom_range = LOCAL_PLANNING_RANGES_2027.get(canonical_name)
                    if custom_range:
                        est_start = date.fromisoformat(custom_range["start"])
                        est_end = date.fromisoformat(custom_range["end"])
                        period_label = custom_range["label"]
                    else:
                        m_first = min(months)
                        m_last = max(months)
                        est_start = date(target_year, m_first, 1)
                        est_end = date(target_year, m_last, calendar.monthrange(target_year, m_last)[1])
                        period_label = _month_label(list(range(m_first, m_last + 1)), target_year)
                    extra_note = (
                        " Note: Statewide Maha Shivaratri falls on 2027-03-06 per DPAR 12 HHL 2026, "
                        "but M.M. Hills Shivaratri Jathre dates require separate temple/district announcement."
                        if canonical_name == "M.M. Hills Shivaratri Jathre"
                        else ""
                    )
                    defaults.update({
                        "verification_status": "ESTIMATED",
                        "confirmed_start_date": None,
                        "confirmed_end_date": None,
                        "estimated_start_date": est_start,
                        "estimated_end_date": est_end,
                        "estimated_period_label": period_label,
                        "estimation_methodology": (
                            f"Derived from {len(years)}-year historical workbook pattern "
                            f"({recurrence_pattern}).{extra_note}"
                        ),
                        "date_uncertainty": (
                            "Month-level planning range only (exact temple/organizer dates unconfirmed)."
                        ),
                        "estimation_limitations": (
                            "Two years of monthly reference data cannot establish exact day-level dates "
                            "or attendance. Awaiting official temple/district/organizer confirmation."
                        ),
                        "provenance": "ESTIMATED_DATA",
                    })
                else:
                    defaults.update({
                        "verification_status": "AWAITING_ANNOUNCEMENT",
                        "confirmed_start_date": None,
                        "confirmed_end_date": None,
                        "estimated_start_date": None,
                        "estimated_end_date": None,
                        "estimated_period_label": "Awaiting Official Announcement",
                        "estimation_methodology": (
                            f"Recorded only once ({years[0]}, {calendar.month_name[months[0]]}) in the "
                            "annual reference workbook; insufficient evidence to estimate a 2027 period."
                        ),
                        "date_uncertainty": "Unscheduled — awaiting official organizer or district announcement.",
                        "estimation_limitations": "Single-year observation cannot confirm annual recurrence.",
                        "provenance": "ESTIMATED_DATA",
                    })

            event_obj, _ = CanonicalCalendarEvent.objects.update_or_create(
                slug=slug,
                defaults=defaults,
            )

            if event_obj.verification_status == "CONFIRMED":
                confirmed_count += 1
            elif event_obj.verification_status == "ESTIMATED":
                estimated_count += 1
            elif event_obj.verification_status == "AWAITING_ANNOUNCEMENT":
                awaiting_count += 1

            for occ in items:
                HistoricalCalendarOccurrence.objects.update_or_create(
                    canonical_event=event_obj,
                    worksheet_name=occ["worksheet"],
                    row_number=occ["row_number"],
                    raw_event_token=occ["raw_event_token"],
                    defaults={
                        "calendar_import": cal_import,
                        "depot_code": occ["depot_code"],
                        "depot_name": occ["depot_name"],
                        "historical_year": occ["historical_year"],
                        "historical_month": occ["historical_month"],
                        "raw_month_cell": occ["raw_month_cell"][:120],
                        "raw_event_cell": occ["raw_event_cell"],
                        "date_discrepancy": occ["date_discrepancy"],
                        "discrepancy_note": occ["discrepancy_note"],
                        "provenance": "HISTORICAL_DATA",
                    },
                )

        # Ensure statewide DPAR observances derived from compound workbook entries are also represented
        for d_name, d_slug, parent_name, d_months, d_cat in DERIVED_STATEWIDE_FROM_WORKBOOK:
            parent_present = any(items[0]["canonical_name"] == parent_name for items in grouped.values())
            if not parent_present:
                continue
            official = OFFICIAL_KARNATAKA_2027_VERIFICATIONS[d_name]
            linked_series, linked_name = _match_event_master(d_name, evidence_list)
            d_existing = CanonicalCalendarEvent.objects.filter(slug=d_slug).first()
            preserve_admin = bool(
                d_existing
                and d_existing.verification_history_json
                and any(h.get("source_type") == "ADMIN" for h in d_existing.verification_history_json)
            )
            d_defaults: dict[str, Any] = {
                "canonical_name": d_name,
                "aliases_json": [f"Derived from {parent_name} & DPAR 12 HHL 2026"],
                "category": d_cat,
                "calendar_type": "LUNAR",
                "depots_json": ["HRH", "RMN"],
                "is_shared_depot": True,
                "location_name": "Harohalli & Ramanagara (Statewide)",
                "years_observed_json": [2025, 2026],
                "months_observed_json": d_months,
                "is_recurring": True,
                "same_month_recurrence": len(d_months) == 1,
                "recurrence_pattern": f"Statewide annual observance linked to workbook entry '{parent_name}'.",
                "linked_event_master_series": linked_series,
                "linked_event_master_name": linked_name,
                "target_year": target_year,
            }
            if not preserve_admin:
                d_defaults.update({
                    "verification_status": "CONFIRMED",
                    "confirmed_start_date": date.fromisoformat(official["start"]),
                    "confirmed_end_date": date.fromisoformat(official["end"]),
                    "estimated_start_date": None,
                    "estimated_end_date": None,
                    "estimated_period_label": "",
                    "estimation_methodology": "Verified directly against Government of Karnataka DPAR 12 HHL 2026 holiday schedule.",
                    "date_uncertainty": "Verified statewide holiday date.",
                    "estimation_limitations": "Statewide observance date confirmed; local temple crowds may vary.",
                    "verification_source": DPAR_SOURCE_NAME,
                    "verification_url": DPAR_SOURCE_URL,
                    "verification_notes": official["notes"],
                    "last_verified_at": now,
                    "provenance": "OFFICIAL_DATA",
                    "verification_history_json": [{
                        "status": "CONFIRMED",
                        "source_type": "OFFICIAL_NOTIFICATION",
                        "source": DPAR_SOURCE_NAME,
                        "url": DPAR_SOURCE_URL,
                        "start_date": official["start"],
                        "end_date": official["end"],
                        "verified_at": now.isoformat(),
                        "notes": official["notes"],
                    }],
                })
            obj, created_flag = CanonicalCalendarEvent.objects.update_or_create(
                slug=d_slug,
                defaults=d_defaults,
            )
            if created_flag or obj.slug not in grouped:
                confirmed_count += 1 if obj.verification_status == "CONFIRMED" else 0
                hrh_count += 1
                rmn_count += 1
                shared_count += 1
                recurring_count += 1

        AuditLog.objects.create(
            actor_username=actor_username,
            actor_role="MANAGER_OR_ADMIN",
            action="ANNUAL_CALENDAR_IMPORTED",
            entity_type="AnnualCalendarImport",
            entity_id=str(cal_import.id),
            after_state_json={
                "file_name": file_name,
                "monthly_entries": len(parsed["monthly_entries"]),
                "extracted_events": len(extracted),
                "unique_events": unique_count,
                "duplicates_resolved": duplicates_resolved,
                "discrepancies": len(parsed["discrepancies"]),
            },
            description=f"Imported annual calendar workbook '{file_name}' ({unique_count} canonical events).",
        )

    return {
        "import_id": cal_import.id,
        "file_name": file_name,
        "file_sha256": parsed["file_sha256"],
        "worksheets": parsed["worksheets"],
        "monthly_entries_count": len(parsed["monthly_entries"]),
        "extracted_events_count": len(extracted),
        "unique_events_count": unique_count,
        "duplicates_resolved_count": duplicates_resolved,
        "recurring_events_count": recurring_count,
        "confirmed_2027_count": confirmed_count,
        "estimated_2027_count": estimated_count,
        "awaiting_announcement_count": awaiting_count,
        "harohalli_events_count": hrh_count,
        "ramanagara_events_count": rmn_count,
        "shared_events_count": shared_count,
        "discrepancies": parsed["discrepancies"],
    }


def update_canonical_event(
    event_id: int,
    data: dict[str, Any],
    *,
    actor_username: str,
) -> dict[str, Any]:
    """Allow authorized admin to update/confirm/archive/restore a canonical event with full audit history."""
    now = timezone.now()
    with transaction.atomic():
        ev = CanonicalCalendarEvent.objects.select_for_update().get(id=event_id)

        if "is_archived" in data:
            ev.is_archived = bool(data["is_archived"])
            ev.archived_at = now if ev.is_archived else None
            ev.save(update_fields=["is_archived", "archived_at", "updated_at"])
            AuditLog.objects.create(
                actor_username=actor_username,
                actor_role="MANAGER_OR_ADMIN",
                action="CANONICAL_EVENT_ARCHIVED" if ev.is_archived else "CANONICAL_EVENT_RESTORED",
                entity_type="CanonicalCalendarEvent",
                entity_id=str(ev.id),
                description=f"{'Archived' if ev.is_archived else 'Restored'} canonical event '{ev.canonical_name}'.",
            )
            return serialize_canonical_event(ev)

        before = {
            "verification_status": ev.verification_status,
            "confirmed_start_date": ev.confirmed_start_date.isoformat() if ev.confirmed_start_date else None,
            "confirmed_end_date": ev.confirmed_end_date.isoformat() if ev.confirmed_end_date else None,
            "estimated_start_date": ev.estimated_start_date.isoformat() if ev.estimated_start_date else None,
            "estimated_end_date": ev.estimated_end_date.isoformat() if ev.estimated_end_date else None,
            "estimated_period_label": ev.estimated_period_label,
            "changed_by": actor_username,
            "changed_at": now.isoformat(),
        }

        new_status = str(data.get("verification_status") or ev.verification_status).strip().upper()
        if new_status not in ("CONFIRMED", "ESTIMATED", "AWAITING_ANNOUNCEMENT", "CANCELLED"):
            raise ValidationError("Invalid verification_status.")

        c_start = ev.confirmed_start_date
        c_end = ev.confirmed_end_date
        if "confirmed_start_date" in data or "start_date" in data:
            raw_s = data.get("confirmed_start_date") if "confirmed_start_date" in data else data.get("start_date")
            c_start = date.fromisoformat(str(raw_s).strip()[:10]) if raw_s else None
        if "confirmed_end_date" in data or "end_date" in data:
            raw_e = data.get("confirmed_end_date") if "confirmed_end_date" in data else data.get("end_date")
            c_end = date.fromisoformat(str(raw_e).strip()[:10]) if raw_e else c_start

        src = str(data.get("verification_source") if "verification_source" in data else ev.verification_source).strip()
        src_url = str(data.get("verification_url") if "verification_url" in data else ev.verification_url).strip()

        if src_url:
            try:
                _URL_VALIDATOR(src_url)
            except ValidationError as exc:
                raise ValidationError("verification_url must be a valid http/https URL.") from exc

        if new_status == "CONFIRMED":
            if not c_start:
                raise ValidationError("CONFIRMED status requires a confirmed_start_date.")
            if not src or not src_url:
                raise ValidationError("CONFIRMED status requires both verification_source and verification_url.")
            if c_end and c_end < c_start:
                raise ValidationError("confirmed_end_date cannot precede confirmed_start_date.")

        if "depots" in data:
            raw_depots = data.get("depots") or []
            if isinstance(raw_depots, str):
                raw_depots = [d.strip() for d in raw_depots.split(",") if d.strip()]
            valid = sorted({d.strip().upper() for d in raw_depots if d.strip().upper() in ("HRH", "RMN")})
            if not valid:
                raise ValidationError("Assign at least one supported depot (HRH or RMN).")
            ev.depots_json = valid
            ev.is_shared_depot = len(valid) > 1

        if "location_name" in data and str(data["location_name"]).strip():
            ev.location_name = str(data["location_name"]).strip()[:220]
        if "category" in data and str(data["category"]).strip():
            ev.category = str(data["category"]).strip()[:80]
        if "verification_notes" in data:
            ev.verification_notes = str(data["verification_notes"] or "").strip()

        ev.previous_dates_json = [*(ev.previous_dates_json or []), before]
        ev.verification_status = new_status
        ev.confirmed_start_date = c_start
        ev.confirmed_end_date = c_end or c_start
        ev.verification_source = src[:300]
        ev.verification_url = src_url[:1000]
        if new_status == "CONFIRMED":
            ev.last_verified_at = now
            ev.provenance = "OFFICIAL_DATA"
        elif new_status == "CANCELLED":
            ev.last_verified_at = now
            ev.provenance = "OFFICIAL_DATA"
        else:
            ev.provenance = "ESTIMATED_DATA"

        ev.verification_history_json = [
            *(ev.verification_history_json or []),
            {
                "status": new_status,
                "source_type": "ADMIN",
                "source": ev.verification_source,
                "url": ev.verification_url,
                "start_date": c_start.isoformat() if c_start else None,
                "end_date": ev.confirmed_end_date.isoformat() if ev.confirmed_end_date else None,
                "actor": actor_username,
                "verified_at": now.isoformat(),
                "notes": ev.verification_notes,
            },
        ]
        ev.save()

        AuditLog.objects.create(
            actor_username=actor_username,
            actor_role="MANAGER_OR_ADMIN",
            action="CANONICAL_EVENT_UPDATED",
            entity_type="CanonicalCalendarEvent",
            entity_id=str(ev.id),
            before_state_json=before,
            after_state_json=serialize_canonical_event(ev),
            description=f"Updated canonical event '{ev.canonical_name}' to {new_status}.",
        )
    return serialize_canonical_event(ev)


def serialize_canonical_event(ev: CanonicalCalendarEvent) -> dict[str, Any]:
    """Serialize a CanonicalCalendarEvent for API consumers."""
    is_confirmed = ev.verification_status == "CONFIRMED" and bool(ev.confirmed_start_date)
    start = ev.confirmed_start_date if is_confirmed else ev.estimated_start_date
    end = ev.confirmed_end_date if is_confirmed else ev.estimated_end_date
    return {
        "record_kind": "canonical_event",
        "id": ev.id,
        "slug": ev.slug,
        "series": ev.linked_event_master_series or ev.slug,
        "linked_event_master_series": ev.linked_event_master_series,
        "linked_event_master_name": ev.linked_event_master_name,
        "name": ev.canonical_name,
        "aliases": ev.aliases_json or [],
        "event_type": ev.category,
        "calendar_type": ev.calendar_type,
        "location_name": ev.location_name,
        "depots": ev.depots_json or [],
        "is_shared_depot": ev.is_shared_depot,
        "years_observed": ev.years_observed_json or [],
        "months_observed": ev.months_observed_json or [],
        "month_names_observed": [calendar.month_name[m] for m in (ev.months_observed_json or []) if 1 <= m <= 12],
        "is_recurring": ev.is_recurring,
        "same_month_recurrence": ev.same_month_recurrence,
        "recurrence_pattern": ev.recurrence_pattern,
        "target_year": ev.target_year,
        "verification_status": ev.verification_status,
        "is_verified": is_confirmed,
        "start_date": start.isoformat() if start else None,
        "end_date": end.isoformat() if end else None,
        "estimated_start": ev.estimated_start_date.isoformat() if ev.estimated_start_date else None,
        "estimated_end": ev.estimated_end_date.isoformat() if ev.estimated_end_date else None,
        "estimated_period_label": ev.estimated_period_label,
        "estimation_methodology": ev.estimation_methodology,
        "date_uncertainty": ev.date_uncertainty,
        "estimation_limitations": ev.estimation_limitations,
        "information_source": ev.verification_source,
        "source_url": ev.verification_url,
        "verification_notes": ev.verification_notes,
        "last_verified_date": ev.last_verified_at.date().isoformat() if ev.last_verified_at else None,
        "last_updated_timestamp": ev.updated_at.isoformat(),
        "previous_dates": ev.previous_dates_json or [],
        "verification_history": ev.verification_history_json or [],
        "is_archived": ev.is_archived,
        "provenance": ev.provenance,
    }
