"""URL routing for Smart Transport AI REST API."""

from django.urls import path
from rest_framework_simplejwt.views import TokenRefreshView

from .auth_views import (
    CurrentUserProfileView,
    DemoRolesDirectoryView,
    JWTLoginView,
    UserManagementDetailView,
    UserManagementListCreateView,
)
from .dataset_views import DatasetImportListUploadView, DatasetProvenanceView
from .ml_views import (
    HighLowDemandRoutesView,
    MLIntervalDemandPredictView,
    MLModelMetricsView,
    MLModelRetrainView,
)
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
    # Authentication & RBAC User Management
    path("auth/login/", JWTLoginView.as_view(), name="api-auth-login"),
    path("auth/refresh/", TokenRefreshView.as_view(), name="api-auth-refresh"),
    path("auth/me/", CurrentUserProfileView.as_view(), name="api-auth-me"),
    path("auth/demo-roles/", DemoRolesDirectoryView.as_view(), name="api-auth-demo-roles"),
    path("users/", UserManagementListCreateView.as_view(), name="api-users-list"),
    path("users/<int:user_id>/", UserManagementDetailView.as_view(), name="api-users-detail"),
    # Dataset Import & Provenance Auditing
    path("datasets/import/", DatasetImportListUploadView.as_view(), name="api-datasets-import"),
    path("datasets/provenance/", DatasetProvenanceView.as_view(), name="api-datasets-provenance"),
    # ML Demand Prediction, Benchmarking & High/Low Route Classifiers
    path("ml/models/", MLModelMetricsView.as_view(), name="api-ml-models"),
    path("ml/retrain/", MLModelRetrainView.as_view(), name="api-ml-retrain"),
    path("ml/predict/", MLIntervalDemandPredictView.as_view(), name="api-ml-predict"),
    path("routes/demand-band/", HighLowDemandRoutesView.as_view(), name="api-routes-demand-band"),
    # Preserved Core v1 Endpoints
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
