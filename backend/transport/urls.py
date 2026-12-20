"""URL routing for Smart Transport AI REST API."""

from django.urls import path

from .views import (
    AIRecommendationsView,
    AutomaticAlertsView,
    DashboardSummaryView,
    DemandCalendarView,
    EventsFestivalView,
    FleetDetailUpdateView,
    FleetManagementView,
    LiveOccupancyView,
    ReportExportView,
    ReportPreviewView,
    RouteAnalyticsView,
    SimulateOccupancyView,
)

urlpatterns = [
    path("dashboard/", DashboardSummaryView.as_view(), name="api-dashboard"),
    path("calendar/", DemandCalendarView.as_view(), name="api-calendar"),
    path("events/", EventsFestivalView.as_view(), name="api-events"),
    path("routes/", RouteAnalyticsView.as_view(), name="api-routes"),
    path("fleet/", FleetManagementView.as_view(), name="api-fleet"),
    path("fleet/<str:depot_name>/", FleetDetailUpdateView.as_view(), name="api-fleet-update"),
    path("recommendations/", AIRecommendationsView.as_view(), name="api-recommendations"),
    path("occupancy/", LiveOccupancyView.as_view(), name="api-occupancy"),
    path("occupancy/simulate/", SimulateOccupancyView.as_view(), name="api-occupancy-simulate"),
    path("alerts/", AutomaticAlertsView.as_view(), name="api-alerts"),
    path("reports/", ReportPreviewView.as_view(), name="api-reports-preview"),
    path("reports/export/", ReportExportView.as_view(), name="api-reports-export"),
]
