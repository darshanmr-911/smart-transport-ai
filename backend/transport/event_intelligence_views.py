"""REST API views for 2027 Event-Based Real-Time Intelligence."""

from __future__ import annotations

from datetime import date
from xml.sax.saxutils import escape

from django.core.exceptions import ValidationError
from django.http import HttpResponse
from django.shortcuts import get_object_or_404
from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import APIView

from .event_intelligence import (
    build_analysis_report_dataset,
    build_event_analysis_and_prediction,
    build_event_calendar,
    create_manual_event,
    delete_manual_event,
    sync_external_event_sources,
    update_manual_event,
)
from .models import ManagedCalendarEvent
from .permissions import IsAuthenticatedRole, IsManagerOrAdmin, IsSuperAdmin
from .reports import generate_excel_bytes, generate_pdf_bytes


def _parse_optional_int(value) -> int | None:
    if value is None or str(value).strip() in ("", "all", "All"):
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _parse_optional_date(value) -> date | None:
    if not value or not str(value).strip():
        return None
    return date.fromisoformat(str(value).strip()[:10])


class EventIntelligenceCalendarView(APIView):
    """3-category dynamic calendar: Confirmed Upcoming, AI-Estimated 2027, Historical (2025–2026+)."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        q = request.query_params
        try:
            filter_start = _parse_optional_date(q.get("start_date"))
            filter_end = _parse_optional_date(q.get("end_date"))
            today_override = q.get("as_of_date")
            if today_override:
                date.fromisoformat(today_override)
        except ValueError:
            return Response(
                {"detail": "Dates must use ISO format YYYY-MM-DD."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        payload = build_event_calendar(
            target_year=_parse_optional_int(q.get("year")),
            historical_year=_parse_optional_int(q.get("historical_year")),
            month=_parse_optional_int(q.get("month")),
            filter_start=filter_start,
            filter_end=filter_end,
            category=str(q.get("category") or ""),
            depot=str(q.get("depot") or ""),
            route=str(q.get("route") or ""),
            verification=str(q.get("verification") or ""),
            chrono_status=str(q.get("status") or ""),
            search=str(q.get("search") or ""),
            sort_by=str(q.get("sort") or "date").lower(),
            today_override=today_override,
        )
        return Response(payload)


class EventFeedRefreshView(APIView):
    """Trigger manual refresh against the authorized external event feed (or record unavailable state)."""

    permission_classes = [IsManagerOrAdmin]

    def post(self, request):
        result = sync_external_event_sources(trigger="MANUAL")
        return Response(result)


class ManagedEventListCreateView(APIView):
    """List or create manual calendar events (never auto-marked CONFIRMED without evidence)."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        cal = build_event_calendar()
        manual_items = [
            e for e in (*cal["confirmed_upcoming"], *cal["ai_estimated"], *cal["historical"])
            if e.get("record_kind") == "manual"
        ]
        return Response({
            "count": len(manual_items),
            "events": manual_items,
            "archived": cal["archived_manual"],
        })

    def post(self, request):
        if not IsManagerOrAdmin().has_permission(request, self):
            return Response(
                {"detail": "Manager or Administrator permission required."},
                status=status.HTTP_403_FORBIDDEN,
            )
        try:
            created = create_manual_event(
                dict(request.data),
                actor_username=getattr(request.user, "username", "admin"),
            )
            return Response(created, status=status.HTTP_201_CREATED)
        except ValidationError as exc:
            msg = "; ".join(exc.messages) if hasattr(exc, "messages") else str(exc)
            return Response({"detail": msg}, status=status.HTTP_400_BAD_REQUEST)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_400_BAD_REQUEST)


class ManagedEventDetailView(APIView):
    """Edit, archive, restore, or permanently delete a manually created calendar event."""

    permission_classes = [IsManagerOrAdmin]

    def patch(self, request, event_id: int):
        get_object_or_404(ManagedCalendarEvent, id=event_id)
        try:
            updated = update_manual_event(
                event_id,
                dict(request.data),
                actor_username=getattr(request.user, "username", "admin"),
            )
            return Response(updated)
        except ValidationError as exc:
            msg = "; ".join(exc.messages) if hasattr(exc, "messages") else str(exc)
            return Response({"detail": msg}, status=status.HTTP_400_BAD_REQUEST)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

    def delete(self, request, event_id: int):
        if not IsSuperAdmin().has_permission(request, self):
            return Response(
                {"detail": "Only Super Admin can permanently delete a manual event."},
                status=status.HTTP_403_FORBIDDEN,
            )
        if str(request.query_params.get("confirm", "")).lower() not in ("true", "1", "yes"):
            return Response(
                {"detail": "Pass ?confirm=true to permanently delete a manual event."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        get_object_or_404(ManagedCalendarEvent, id=event_id)
        try:
            result = delete_manual_event(
                event_id,
                actor_username=getattr(request.user, "username", "admin"),
            )
            return Response(result)
        except ValidationError as exc:
            msg = "; ".join(exc.messages) if hasattr(exc, "messages") else str(exc)
            return Response({"detail": msg}, status=status.HTTP_400_BAD_REQUEST)


class EventAnalysisPredictionView(APIView):
    """Full Event Analysis, AI Passenger Demand Prediction, Fleet Capacity & PDF/Excel Export."""

    permission_classes = [IsAuthenticatedRole]

    def _handle(self, params, *, export_fmt: str | None = None):
        series = (params.get("series") or "").strip() or None
        manual_id_raw = params.get("manual_event_id")
        manual_event_id = int(manual_id_raw) if manual_id_raw else None
        depot = str(params.get("depot") or "HRH")
        analysis = build_event_analysis_and_prediction(
            series=series,
            manual_event_id=manual_event_id,
            depot=depot,
            start_date=params.get("start_date") or params.get("start"),
            end_date=params.get("end_date") or params.get("end"),
            minutes=int(str(params.get("minutes", 840))),
            duration=int(str(params.get("duration", 90))),
            turnaround=int(str(params.get("turnaround", 10))),
            lead=int(str(params.get("lead", 60))),
            available_buses=int(str(params.get("available_buses", 0))),
        )
        if not export_fmt:
            return Response(analysis)
        if export_fmt not in ("pdf", "xlsx"):
            raise ValueError("export must be 'pdf' or 'xlsx'.")
        dataset = build_analysis_report_dataset(analysis)
        if export_fmt == "pdf":
            dataset["rows"] = [
                [escape(v) if isinstance(v, str) else v for v in row]
                for row in dataset["rows"]
            ]
            payload = generate_pdf_bytes(dataset)
            content_type = "application/pdf"
        else:
            payload = generate_excel_bytes(dataset)
            content_type = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        return HttpResponse(
            payload,
            content_type=content_type,
            headers={"Content-Disposition": f'attachment; filename="event_analysis.{export_fmt}"'},
        )

    def get(self, request):
        try:
            return self._handle(request.query_params, export_fmt=request.query_params.get("export"))
        except ManagedCalendarEvent.DoesNotExist:
            return Response({"detail": "Manual event not found."}, status=status.HTTP_404_NOT_FOUND)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

    def post(self, request):
        try:
            return self._handle(request.data, export_fmt=request.data.get("export"))
        except ManagedCalendarEvent.DoesNotExist:
            return Response({"detail": "Manual event not found."}, status=status.HTTP_404_NOT_FOUND)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_400_BAD_REQUEST)
