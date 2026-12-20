"""PDF (ReportLab) and Excel (OpenPyXL) report builder for Smart Transport AI."""

from __future__ import annotations

from datetime import datetime
from io import BytesIO
from typing import Any

from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

from machine_learning.ml_engine import (
    MONTH_ABBR,
    get_bus_allocation_recommendations,
    get_events_festival_predictions,
    get_monthly_calendar,
    get_route_predictions,
    normalize_depot,
    normalize_weather,
)
from .models import DepotFleet, LiveBusOccupancy

REPORT_TYPES = {
    "monthly": "Monthly Passenger Demand Report",
    "yearly": "Yearly Passenger Demand Report",
    "peak_day": "Peak-Day & Festival Surge Report",
    "route_wise": "Route-Wise Demand Prediction Report",
    "bus_utilization": "Fleet & Bus Utilization Report",
}


def build_report_dataset(
    report_type: str = "monthly",
    depot: str = "All",
    weather: str = "Normal",
    year: int = 2026,
    month_no: int = 10,
) -> dict[str, Any]:
    """Assemble structured title, summary metrics, column headers, and rows for any of the 5 reports."""
    rtype = report_type.strip().lower()
    if rtype not in REPORT_TYPES:
        rtype = "monthly"

    depot_norm = normalize_depot(depot)
    weather_norm = normalize_weather(weather)
    month_label = f"{MONTH_ABBR[month_no]}-{year}"
    title = REPORT_TYPES[rtype]
    subtitle = f"Depot: {depot_norm} | Period: {month_label if rtype != 'yearly' else year} | Weather: {weather_norm}"

    if rtype == "monthly":
        cal = get_monthly_calendar(year=year, selected_month=month_no, depot=depot_norm, weather=weather_norm)
        det = cal["selected_month_detail"]
        summary = [
            ("Report Period", det["month_label"]),
            ("Depot Scope", depot_norm),
            ("Total Passengers", f"{det['total']:,}"),
            ("Shakthi Passengers", f"{det['shakthi']:,} ({det['shakthi_share_pct']}%)"),
            ("Non-Shakthi Passengers", f"{det['non_shakthi']:,}"),
            ("Peak Day Demand", f"{det['peak_day_demand']:,}"),
            ("Operating / Available Buses", f"{det['operating_buses']} / {det['available_buses']}"),
            ("Additional Buses Needed", str(det["additional_buses_needed"])),
        ]
        headers = ["Date", "Weekday", "Shakthi", "Non-Shakthi", "Total Passengers", "Peak Day", "Primary Driver"]
        rows = [
            [
                d["date"],
                d["weekday"],
                d["shakthi"],
                d["non_shakthi"],
                d["total"],
                "YES" if d["is_peak"] else "No",
                d["reason"],
            ]
            for d in det["daily_breakdown"]
        ]

    elif rtype == "yearly":
        cal = get_monthly_calendar(year=year, selected_month=month_no, depot=depot_norm, weather=weather_norm)
        months = cal["months"]
        year_total = sum(m["total"] for m in months)
        year_shakthi = sum(m["shakthi"] for m in months)
        year_non_shakthi = sum(m["non_shakthi"] for m in months)
        peak_month = max(months, key=lambda m: m["total"])
        summary = [
            ("Calendar Year", str(year)),
            ("Depot Scope", depot_norm),
            ("Annual Predicted Ridership", f"{year_total:,}"),
            ("Annual Shakthi Ridership", f"{year_shakthi:,}"),
            ("Annual Non-Shakthi Ridership", f"{year_non_shakthi:,}"),
            ("Highest Demand Month", f"{peak_month['month_label']} ({peak_month['total']:,})"),
        ]
        headers = [
            "Month",
            "Shakthi",
            "Non-Shakthi",
            "Total Demand",
            "Avg Daily",
            "Peak Day",
            "Demand Level",
            "Req. Buses",
            "Extra Buses",
        ]
        rows = [
            [
                m["month_label"],
                m["shakthi"],
                m["non_shakthi"],
                m["total"],
                m["average_daily"],
                m["peak_day_demand"],
                m["demand_badge"],
                m["required_buses"],
                m["additional_buses_needed"],
            ]
            for m in months
        ]

    elif rtype == "peak_day":
        cal = get_monthly_calendar(year=year, selected_month=month_no, depot=depot_norm, weather=weather_norm)
        events = get_events_festival_predictions(depot=depot_norm, weather=weather_norm, year=year)
        peak_rows = []
        for m in cal["months"]:
            for p in m["peak_days"]:
                peak_rows.append(
                    [
                        p["date"],
                        m["month_label"],
                        p["weekday"],
                        p["shakthi"],
                        p["non_shakthi"],
                        p["total"],
                        p["reason"],
                        m["required_buses"],
                        m["additional_buses_needed"],
                    ]
                )
        peak_rows.sort(key=lambda r: r[5], reverse=True)
        top_event = events["events"][0] if events["events"] else None
        summary = [
            ("Year Analyzed", str(year)),
            ("Depot Scope", depot_norm),
            ("Total Highlighted Peak Days", str(len(peak_rows))),
            ("Tracked Festival Surges", str(events["total_events"])),
            (
                "Highest Surge Event",
                f"{top_event['name']} (+{top_event['predicted_surge_pct']}%)" if top_event else "N/A",
            ),
        ]
        headers = [
            "Date",
            "Month",
            "Day",
            "Shakthi",
            "Non-Shakthi",
            "Peak Passengers",
            "Festival / Surge Driver",
            "Req. Buses",
            "Extra Needed",
        ]
        rows = peak_rows[:36]

    elif rtype == "route_wise":
        rp = get_route_predictions(
            depot=depot_norm,
            service_type="All",
            weather=weather_norm,
            year=year,
            month_no=month_no,
        )
        bc = rp["badge_counts"]
        summary = [
            ("Report Period", rp["month_label"]),
            ("Depot Scope", depot_norm),
            ("Total Routes Evaluated", str(rp["count"])),
            ("Very High / High Routes", f"{bc['Very High']} / {bc['High']}"),
            ("Medium / Low Routes", f"{bc['Medium']} / {bc['Low']}"),
        ]
        headers = [
            "Depot",
            "Schedule",
            "Route",
            "Service Type",
            "Shakthi",
            "Non-Shakthi",
            "Predicted Total",
            "Peak Daily",
            "Demand Level",
            "Rec. Buses",
        ]
        rows = [
            [
                r["depot"],
                r["scch_no"],
                r["route"],
                r["service_type"],
                r["shakthi"],
                r["non_shakthi"],
                r["predicted_total"],
                r["peak_day_demand"],
                r["demand_badge"],
                r["recommended_buses"],
            ]
            for r in rp["routes"]
        ]

    else:  # bus_utilization
        alloc = get_bus_allocation_recommendations(
            depot=depot_norm,
            weather=weather_norm,
            year=year,
            month_no=month_no,
        )
        fleet_qs = DepotFleet.objects.all()
        if depot_norm != "All":
            fleet_qs = fleet_qs.filter(depot=depot_norm)

        occ_qs = LiveBusOccupancy.objects.all()
        if depot_norm != "All":
            occ_qs = occ_qs.filter(depot=depot_norm)

        total_fleet = sum(f.total_buses for f in fleet_qs)
        operating_fleet = sum(f.operating_buses for f in fleet_qs)
        available_fleet = sum(f.available_buses for f in fleet_qs)
        overloaded_live = occ_qs.filter(status="Overloaded").count()

        summary = [
            ("Report Period", alloc["month_label"]),
            ("Depot Scope", depot_norm),
            ("Total / Operating Fleet", f"{total_fleet} / {operating_fleet}"),
            ("Available Spare Buses", str(available_fleet)),
            ("Live Overloaded Buses", str(overloaded_live)),
            (
                "Inter-Depot Transfer Plan",
                (
                    f"{alloc['inter_depot_transfers'][0]['from_depot']} -> "
                    f"{alloc['inter_depot_transfers'][0]['to_depot']} "
                    f"({alloc['inter_depot_transfers'][0]['buses_to_transfer']} buses)"
                )
                if alloc["inter_depot_transfers"]
                else "Balanced",
            ),
        ]
        headers = [
            "Bus / Fleet Unit",
            "Depot",
            "Schedule",
            "Route",
            "Service",
            "Capacity",
            "Live Passengers",
            "Utilization %",
            "Status",
        ]
        rows = []
        for f in fleet_qs:
            util = round((f.operating_buses / max(f.total_buses, 1)) * 100.0, 1)
            rows.append(
                [
                    f"DEPOT FLEET ({f.depot.upper()})",
                    f.depot,
                    f"Avail:{f.available_buses} Maint:{f.maintenance_buses}",
                    f"Operating:{f.operating_buses} | Brk:{f.breakdown_buses} | Res:{f.reserved_buses}",
                    "All Services",
                    f.total_buses,
                    f.operating_buses,
                    f"{util}%",
                    "Fleet Summary",
                ]
            )
        for b in occ_qs:
            rows.append(
                [
                    b.bus_number,
                    b.depot,
                    b.scch_no,
                    b.route,
                    b.service_type,
                    b.capacity,
                    b.current_passengers,
                    f"{b.occupancy_percentage}%",
                    b.status,
                ]
            )

    return {
        "report_type": rtype,
        "title": title,
        "subtitle": subtitle,
        "depot": depot_norm,
        "weather": weather_norm,
        "year": year,
        "month_no": month_no,
        "generated_at": datetime.now().strftime("%Y-%m-%d %H:%M"),
        "summary": summary,
        "headers": headers,
        "rows": rows,
    }


def generate_pdf_bytes(dataset: dict[str, Any]) -> bytes:
    """Render structured report dataset into a formatted landscape A4 PDF via ReportLab."""
    buffer = BytesIO()
    doc = SimpleDocTemplate(
        buffer,
        pagesize=landscape(A4),
        leftMargin=12 * mm,
        rightMargin=12 * mm,
        topMargin=12 * mm,
        bottomMargin=12 * mm,
        title=dataset["title"],
    )

    styles = getSampleStyleSheet()
    title_style = ParagraphStyle(
        "ReportTitle",
        parent=styles["Heading1"],
        fontSize=16,
        textColor=colors.HexColor("#0D47A1"),
        spaceAfter=4,
    )
    sub_style = ParagraphStyle(
        "ReportSub",
        parent=styles["Normal"],
        fontSize=9.5,
        textColor=colors.HexColor("#455A64"),
        spaceAfter=10,
    )
    cell_style = ParagraphStyle(
        "TableCell",
        parent=styles["Normal"],
        fontSize=7.5,
        leading=9.5,
    )

    elements = [
        Paragraph(f"Smart Transport AI — {dataset['title']}", title_style),
        Paragraph(
            f"{dataset['subtitle']} | Generated: {dataset['generated_at']}",
            sub_style,
        ),
    ]

    # Summary KPI table
    summary_pairs = dataset["summary"]
    sum_rows = []
    for i in range(0, len(summary_pairs), 2):
        left_k, left_v = summary_pairs[i]
        if i + 1 < len(summary_pairs):
            right_k, right_v = summary_pairs[i + 1]
        else:
            right_k, right_v = "", ""
        sum_rows.append([left_k, left_v, right_k, right_v])

    if sum_rows:
        sum_table = Table(sum_rows, colWidths=[48 * mm, 82 * mm, 48 * mm, 82 * mm])
        sum_table.setStyle(
            TableStyle(
                [
                    ("BACKGROUND", (0, 0), (0, -1), colors.HexColor("#E3F2FD")),
                    ("BACKGROUND", (2, 0), (2, -1), colors.HexColor("#E3F2FD")),
                    ("TEXTCOLOR", (0, 0), (-1, -1), colors.HexColor("#102027")),
                    ("FONTNAME", (0, 0), (0, -1), "Helvetica-Bold"),
                    ("FONTNAME", (2, 0), (2, -1), "Helvetica-Bold"),
                    ("FONTSIZE", (0, 0), (-1, -1), 8.5),
                    ("GRID", (0, 0), (-1, -1), 0.4, colors.HexColor("#B0BEC5")),
                    ("PADDING", (0, 0), (-1, -1), 5),
                ]
            )
        )
        elements.append(sum_table)
        elements.append(Spacer(1, 6 * mm))

    # Main data table
    headers = dataset["headers"]
    formatted_rows = [headers]
    for row in dataset["rows"]:
        formatted_row = []
        for val in row:
            if isinstance(val, int):
                formatted_row.append(f"{val:,}")
            elif isinstance(val, str) and len(val) > 32:
                formatted_row.append(Paragraph(val, cell_style))
            else:
                formatted_row.append(str(val))
        formatted_rows.append(formatted_row)

    data_table = Table(formatted_rows, repeatRows=1)
    data_table.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#0D47A1")),
                ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
                ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
                ("FONTSIZE", (0, 0), (-1, 0), 8.5),
                ("FONTSIZE", (0, 1), (-1, -1), 7.8),
                ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#F5F7FA")]),
                ("GRID", (0, 0), (-1, -1), 0.35, colors.HexColor("#CFD8DC")),
                ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                ("TOPPADDING", (0, 0), (-1, -1), 4),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
            ]
        )
    )
    elements.append(data_table)

    doc.build(elements)
    return buffer.getvalue()


def generate_excel_bytes(dataset: dict[str, Any]) -> bytes:
    """Render structured report dataset into a styled OpenPyXL Excel workbook."""
    wb = Workbook()
    ws = wb.active
    ws.title = dataset["report_type"][:31].upper()

    header_fill = PatternFill(start_color="0D47A1", end_color="0D47A1", fill_type="solid")
    summary_fill = PatternFill(start_color="E3F2FD", end_color="E3F2FD", fill_type="solid")
    zebra_fill = PatternFill(start_color="F8FAFC", end_color="F8FAFC", fill_type="solid")
    thin_border = Border(
        left=Side(style="thin", color="CFD8DC"),
        right=Side(style="thin", color="CFD8DC"),
        top=Side(style="thin", color="CFD8DC"),
        bottom=Side(style="thin", color="CFD8DC"),
    )

    col_count = max(len(dataset["headers"]), 4)
    ws.cell(row=1, column=1, value=f"Smart Transport AI — {dataset['title']}").font = Font(
        bold=True, size=14, color="0D47A1"
    )
    ws.cell(
        row=2,
        column=1,
        value=f"{dataset['subtitle']} | Generated: {dataset['generated_at']}",
    ).font = Font(italic=True, size=10, color="455A64")

    curr_row = 4
    for key, val in dataset["summary"]:
        k_cell = ws.cell(row=curr_row, column=1, value=key)
        v_cell = ws.cell(row=curr_row, column=2, value=val)
        k_cell.font = Font(bold=True, size=10)
        k_cell.fill = summary_fill
        k_cell.border = thin_border
        v_cell.border = thin_border
        curr_row += 1

    curr_row += 1
    table_header_row = curr_row
    for col_idx, h_text in enumerate(dataset["headers"], start=1):
        c = ws.cell(row=table_header_row, column=col_idx, value=h_text)
        c.font = Font(bold=True, color="FFFFFF", size=10)
        c.fill = header_fill
        c.alignment = Alignment(horizontal="center", vertical="center")
        c.border = thin_border

    for r_offset, row_vals in enumerate(dataset["rows"], start=1):
        r_num = table_header_row + r_offset
        for col_idx, val in enumerate(row_vals, start=1):
            c = ws.cell(row=r_num, column=col_idx, value=val)
            c.border = thin_border
            if isinstance(val, int):
                c.number_format = "#,##0"
            if r_offset % 2 == 0:
                c.fill = zebra_fill

    for col_idx in range(1, col_count + 1):
        col_letter = get_column_letter(col_idx)
        max_len = 12
        for cell in ws[col_letter]:
            if cell.row in (1, 2):
                continue
            val_str = str(cell.value or "")
            if len(val_str) > max_len:
                max_len = min(len(val_str) + 3, 42)
        ws.column_dimensions[col_letter].width = max_len

    buffer = BytesIO()
    wb.save(buffer)
    return buffer.getvalue()
