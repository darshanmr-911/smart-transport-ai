"""REST API Views for Smart Transport AI."""

import random
from datetime import date
from collections import Counter

from machine_learning.daily import DEPOTS
from . import daily_registry

from .permissions import IsManagerOrAdmin

from django.http import HttpResponse
from django.shortcuts import get_object_or_404
from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import APIView

from machine_learning.ml_engine import (
    WEATHER_PROFILES,
    get_automatic_alerts,
    get_bus_allocation_recommendations,
    get_events_festival_predictions,
    get_monthly_calendar,
    get_route_predictions,
    normalize_depot,
    normalize_weather,
)
from .models import DepotChoices, DepotFleet, LiveBusOccupancy
from .reports import (
    REPORT_TYPES,
    build_report_dataset,
    generate_excel_bytes,
    generate_pdf_bytes,
)
from .serializers import DepotFleetSerializer, LiveBusOccupancySerializer


def _upcoming(depot, year):
    if not daily_registry.read("active"):
        return []
    today = daily_registry.now().date().isoformat()
    events = daily_registry.load()["info"]["events"]
    return list({e["id"]: e for e in events if e["start"] > today
                 and e["start"][:4] == str(year)
                 and depot in ("All", DEPOTS[e["depot"]])}.values())


def _calendar_alerts(depot, weather, year, month_no):
    payload = get_automatic_alerts(depot=depot, weather=weather, year=year, month_no=month_no)
    alerts = [a for a in payload["alerts"] if a["type"] != "FESTIVAL_APPROACHING"]
    today = daily_registry.now().date()
    for e in _upcoming(depot, year):
        if (date.fromisoformat(e["start"])-today).days <= 14:
            alerts.append(dict(id=f"sheet-{e['id']}", type="FESTIVAL_APPROACHING",
                               severity="Medium", depot=depot, title=e["name"],
                               message=f"Synthetic calendar · {e['start']} to {e['end']}",
                               recommended_action="Verify event schedule and available capacity."))
    counts = Counter(a["severity"] for a in alerts)
    payload.update(alerts=alerts, total_alerts=len(alerts),
                   severity_counts={k: counts[k] for k in payload["severity_counts"]})
    return payload


def _parse_int(value, default: int, min_val: int | None = None, max_val: int | None = None) -> int:
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        return default
    if min_val is not None and parsed < min_val:
        return min_val
    if max_val is not None and parsed > max_val:
        return max_val
    return parsed


def _build_occupancy_payload(depot: str = "All", status_filter: str = "All") -> dict:
    depot_norm = normalize_depot(depot)
    qs = LiveBusOccupancy.objects.all()
    if depot_norm != "All":
        qs = qs.filter(depot=depot_norm)

    all_buses = list(qs)
    normal_count = sum(1 for b in all_buses if b.status == "Normal")
    high_count = sum(1 for b in all_buses if b.status == "High")
    overloaded_count = sum(1 for b in all_buses if b.status == "Overloaded")
    avg_occ = (
        round(sum(b.occupancy_percentage for b in all_buses) / len(all_buses), 1)
        if all_buses
        else 0.0
    )

    filtered_buses = all_buses
    if status_filter and status_filter.lower() != "all":
        filtered_buses = [
            b for b in all_buses if b.status.lower() == status_filter.strip().lower()
        ]

    serializer = LiveBusOccupancySerializer(filtered_buses, many=True)
    return {
        "depot": depot_norm,
        "status_filter": status_filter,
        "summary": {
            "total_tracked_buses": len(all_buses),
            "normal_count": normal_count,
            "high_count": high_count,
            "overloaded_count": overloaded_count,
            "average_occupancy_pct": avg_occ,
            "standard_capacity": 50,
        },
        "buses": serializer.data,
    }


class DashboardSummaryView(APIView):
    """Overview KPIs for the Smart Transport AI Home screen."""

    def get(self, request):
        depot = normalize_depot(request.query_params.get("depot", "All"))
        weather = normalize_weather(request.query_params.get("weather", "Normal"))
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        cal = get_monthly_calendar(
            year=year,
            selected_month=month_no,
            depot=depot,
            weather=weather,
        )
        detail = cal["selected_month_detail"]
        fleet = cal["fleet_summary"]
        routes = get_route_predictions(
            depot=depot,
            service_type="All",
            weather=weather,
            year=year,
            month_no=month_no,
        )
        events = _upcoming(depot, year)
        alerts = _calendar_alerts(
            depot=depot,
            weather=weather,
            year=year,
            month_no=month_no,
        )
        occ_qs = LiveBusOccupancy.objects.all()
        if depot != "All":
            occ_qs = occ_qs.filter(depot=depot)
        overloaded_count = occ_qs.filter(status="Overloaded").count()

        return Response(
            {
                "depot": depot,
                "year": year,
                "month_no": month_no,
                "month_label": detail["month_label"],
                "weather": WEATHER_PROFILES[weather],
                "available_weather_conditions": list(WEATHER_PROFILES.keys()),
                "provenance": {"demand": "Monthly estimate", "events": "Synthetic daily workbook",
                               "occupancy": "Simulation"},
                "kpis": {
                    "predicted_monthly_passengers": detail["total"],
                    "shakthi_passengers": detail["shakthi"],
                    "non_shakthi_passengers": detail["non_shakthi"],
                    "shakthi_share_pct": detail["shakthi_share_pct"],
                    "peak_day_demand": detail["peak_day_demand"],
                    "demand_badge": detail["demand_badge"],
                    "total_routes": routes["count"],
                    "very_high_demand_routes": routes["badge_counts"]["Very High"],
                    "total_buses": fleet["total_buses"],
                    "operating_buses": fleet["operating_buses"],
                    "available_buses": fleet["available_buses"],
                    "required_buses": detail["required_buses"],
                    "additional_buses_needed": detail["additional_buses_needed"],
                    "upcoming_events_count": len(events),
                    "overloaded_live_buses": overloaded_count,
                    "active_alerts_count": alerts["total_alerts"],
                    "critical_alerts_count": alerts["severity_counts"]["Critical"],
                },
            }
        )


class DemandCalendarView(APIView):
    """12-month passenger demand calendar grid and selected month breakdown."""

    def get(self, request):
        depot = request.query_params.get("depot", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        payload = get_monthly_calendar(
            year=year,
            selected_month=month_no,
            depot=depot,
            weather=weather,
        )
        return Response(payload)


class EventsFestivalView(APIView):
    """Events & Festivals AI surge predictions and extra bus recommendations."""

    def get(self, request):
        depot = request.query_params.get("depot", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)

        if year != 2026:
            return Response({"depot": depot, "events": [], "total_events": 0,
                             "provenance": "No legacy scenario for selected year"})
        payload = get_events_festival_predictions(
            depot=depot,
            weather=weather,
            year=year,
        )
        payload["provenance"] = "Legacy simulation. See /api/daily/ for workbook evidence."
        return Response(payload)


class RouteAnalyticsView(APIView):
    """Route-wise demand predictions with depot, service-type, weather, and search filters."""

    def get(self, request):
        depot = request.query_params.get("depot", "All")
        service_type = request.query_params.get("service_type", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)
        search = (request.query_params.get("search") or "").strip().lower()

        payload = get_route_predictions(
            depot=depot,
            service_type=service_type,
            weather=weather,
            year=year,
            month_no=month_no,
        )

        if search:
            filtered = [
                r
                for r in payload["routes"]
                if search in r["route"].lower()
                or search in r["scch_no"].lower()
                or search in r["origin"].lower()
                or search in r["destination"].lower()
            ]
            badge_counts = {"Very High": 0, "High": 0, "Medium": 0, "Low": 0}
            for r in filtered:
                badge_counts[r["demand_badge"]] += 1
            payload["routes"] = filtered
            payload["count"] = len(filtered)
            payload["badge_counts"] = badge_counts

        return Response(payload)


class FleetManagementView(APIView):
    """Depot-wise fleet status compared against AI-predicted demand."""

    def get(self, request):
        depot = normalize_depot(request.query_params.get("depot", "All"))
        weather = normalize_weather(request.query_params.get("weather", "Normal"))
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        qs = DepotFleet.objects.all()
        if depot != "All":
            qs = qs.filter(depot=depot)

        depots_payload = []
        agg = {
            "total_buses": 0,
            "operating_buses": 0,
            "available_buses": 0,
            "maintenance_buses": 0,
            "breakdown_buses": 0,
            "reserved_buses": 0,
            "deployable_buses": 0,
            "required_buses": 0,
            "additional_buses_needed": 0,
            "predicted_peak_day_demand": 0,
        }

        for fleet_obj in qs:
            cal_d = get_monthly_calendar(
                year=year,
                selected_month=month_no,
                depot=fleet_obj.depot,
                weather=weather,
            )
            det = cal_d["selected_month_detail"]
            serialized = DepotFleetSerializer(fleet_obj).data

            req_buses = det["required_buses"]
            surplus_vs_operating = fleet_obj.operating_buses - req_buses
            surplus_vs_deployable = fleet_obj.deployable_buses - req_buses
            utilization_pct = (
                round((req_buses / fleet_obj.operating_buses) * 100.0, 1)
                if fleet_obj.operating_buses > 0
                else 0.0
            )

            if surplus_vs_deployable < 0:
                capacity_status = "Deficit - Inter-Depot Support Needed"
            elif surplus_vs_operating < 0:
                capacity_status = "Tight - Deploy Available Spare Buses"
            else:
                capacity_status = "Healthy Capacity"

            depot_entry = {
                **serialized,
                "month_label": det["month_label"],
                "predicted_monthly_demand": det["total"],
                "predicted_peak_day_demand": det["peak_day_demand"],
                "required_buses": req_buses,
                "additional_buses_needed": det["additional_buses_needed"],
                "surplus_vs_operating": surplus_vs_operating,
                "surplus_vs_deployable": surplus_vs_deployable,
                "utilization_pct": utilization_pct,
                "capacity_status": capacity_status,
            }
            depots_payload.append(depot_entry)

            agg["total_buses"] += fleet_obj.total_buses
            agg["operating_buses"] += fleet_obj.operating_buses
            agg["available_buses"] += fleet_obj.available_buses
            agg["maintenance_buses"] += fleet_obj.maintenance_buses
            agg["breakdown_buses"] += fleet_obj.breakdown_buses
            agg["reserved_buses"] += fleet_obj.reserved_buses
            agg["deployable_buses"] += fleet_obj.deployable_buses
            agg["required_buses"] += req_buses
            agg["additional_buses_needed"] += det["additional_buses_needed"]
            agg["predicted_peak_day_demand"] += det["peak_day_demand"]

        return Response(
            {
                "depot": depot,
                "year": year,
                "month_no": month_no,
                "weather": WEATHER_PROFILES[weather],
                "summary": agg,
                "depots": depots_payload,
            }
        )


class FleetDetailUpdateView(APIView):
    """Update fleet status counts for a specific depot."""

    permission_classes = [IsManagerOrAdmin]

    def patch(self, request, depot_name: str):
        depot_norm = normalize_depot(depot_name)
        if depot_norm not in (DepotChoices.RAMANAGARA, DepotChoices.HAROHALLI):
            return Response(
                {"detail": "Invalid depot name."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        fleet_obj = get_object_or_404(DepotFleet, depot=depot_norm)
        serializer = DepotFleetSerializer(fleet_obj, data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        inst = serializer.save()
        # Recompute total_buses automatically if component fields changed without explicit total_buses
        if "total_buses" not in request.data:
            inst.total_buses = (
                inst.operating_buses
                + inst.available_buses
                + inst.maintenance_buses
                + inst.breakdown_buses
                + inst.reserved_buses
            )
            inst.save()
        return Response(DepotFleetSerializer(inst).data)


class AIRecommendationsView(APIView):
    """AI extra bus allocation, priority ordering, and inter-depot transfer plans."""

    def get(self, request):
        depot = request.query_params.get("depot", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        payload = get_bus_allocation_recommendations(
            depot=depot,
            weather=weather,
            year=year,
            month_no=month_no,
        )
        return Response(payload)


class LiveOccupancyView(APIView):
    """Real-time bus crowd & occupancy monitoring."""

    def get(self, request):
        depot = request.query_params.get("depot", "All")
        status_filter = request.query_params.get("status", "All")
        return Response(_build_occupancy_payload(depot=depot, status_filter=status_filter))


class SimulateOccupancyView(APIView):
    """Simulate real-time passenger boarding/alighting fluctuations across tracked buses."""

    permission_classes = [IsManagerOrAdmin]

    def post(self, request):
        depot = request.data.get("depot") or request.query_params.get("depot", "All")
        weather = normalize_weather(
            request.data.get("weather") or request.query_params.get("weather", "Normal")
        )
        status_filter = request.data.get("status") or request.query_params.get("status", "All")

        weather_bias = int(round((WEATHER_PROFILES[weather]["demand_multiplier"] - 1.0) * 28))

        depot_norm = normalize_depot(depot)
        qs = LiveBusOccupancy.objects.all()
        if depot_norm != "All":
            qs = qs.filter(depot=depot_norm)

        buses = list(qs)
        for idx, bus in enumerate(buses):
            delta = random.randint(-9, 11) + weather_bias
            # Keep realistic spread across Normal, High, and Overloaded
            if idx % 6 == 0:
                new_pax = random.randint(51, 65)
            elif idx % 3 == 0:
                new_pax = random.randint(39, 50)
            else:
                new_pax = max(12, min(65, bus.current_passengers + delta))

            bus.current_passengers = new_pax
            bus.status = LiveBusOccupancy.compute_status(new_pax, bus.capacity)
            bus.save()

        payload = _build_occupancy_payload(depot=depot_norm, status_filter=status_filter)
        payload["simulated"] = True
        payload["weather_applied"] = weather
        return Response(payload)


class AutomaticAlertsView(APIView):
    """Automatic alerts when demand exceeds capacity, routes overcrowd, or festivals approach."""

    def get(self, request):
        depot = request.query_params.get("depot", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        payload = _calendar_alerts(
            depot=depot,
            weather=weather,
            year=year,
            month_no=month_no,
        )
        return Response(payload)


class ReportPreviewView(APIView):
    """JSON preview and available report catalog for the Reports screen."""

    def get(self, request):
        report_type = request.query_params.get("report_type", "monthly")
        depot = request.query_params.get("depot", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        dataset = build_report_dataset(
            report_type=report_type,
            depot=depot,
            weather=weather,
            year=year,
            month_no=month_no,
        )
        return Response(
            {
                "available_reports": [
                    {"key": k, "title": v} for k, v in REPORT_TYPES.items()
                ],
                "report": {
                    **dataset,
                    "total_rows": len(dataset["rows"]),
                    "preview_rows": dataset["rows"][:25],
                },
            }
        )


class ReportExportView(APIView):
    """Downloadable PDF (ReportLab) and Excel (OpenPyXL) report export endpoint."""

    def get(self, request):
        report_type = (request.query_params.get("report_type") or "monthly").strip().lower()
        if report_type not in REPORT_TYPES:
            return Response(
                {
                    "detail": f"Invalid report_type '{report_type}'. Valid types: {list(REPORT_TYPES.keys())}"
                },
                status=status.HTTP_400_BAD_REQUEST,
            )

        export_fmt = (
            request.query_params.get("format")
            or request.query_params.get("export_format")
            or "pdf"
        ).strip().lower()

        if export_fmt not in ("pdf", "excel", "xlsx"):
            return Response(
                {"detail": "Invalid format. Expected 'pdf' or 'excel'."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        depot = request.query_params.get("depot", "All")
        weather = request.query_params.get("weather", "Normal")
        year = _parse_int(request.query_params.get("year"), date.today().year, 1900, 9998)
        month_no = _parse_int(request.query_params.get("month"), 10, 1, 12)

        dataset = build_report_dataset(
            report_type=report_type,
            depot=depot,
            weather=weather,
            year=year,
            month_no=month_no,
        )
        depot_slug = dataset["depot"].lower().replace(" ", "_")

        if export_fmt == "pdf":
            pdf_bytes = generate_pdf_bytes(dataset)
            filename = f"smart_transport_{report_type}_{depot_slug}_{year}_{month_no:02d}.pdf"
            response = HttpResponse(pdf_bytes, content_type="application/pdf")
            response["Content-Disposition"] = f'attachment; filename="{filename}"'
            return response

        xlsx_bytes = generate_excel_bytes(dataset)
        filename = f"smart_transport_{report_type}_{depot_slug}_{year}_{month_no:02d}.xlsx"
        response = HttpResponse(
            xlsx_bytes,
            content_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        )
        response["Content-Disposition"] = f'attachment; filename="{filename}"'
        return response

