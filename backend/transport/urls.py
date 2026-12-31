"""URL routing for Smart Transport AI REST API."""

from django.urls import path
from .balance_views import BalanceView, SmartRouteView
from rest_framework_simplejwt.views import TokenRefreshView

from .auth_views import (
    CurrentUserProfileView,
    DemoRolesDirectoryView,
    JWTLoginView,
    UserManagementDetailView,
    UserManagementListCreateView,
)
from .daily_views import DailyView
from .dataset_views import DatasetImportListUploadView, DatasetProvenanceView
from .event_intelligence_views import (
    AnnualCalendarImportView,
    CanonicalEventDetailView,
    EventAnalysisPredictionView,
    EventFeedRefreshView,
    EventIntelligenceCalendarView,
    EventTransferProposalView,
    ManagedEventDetailView,
    ManagedEventListCreateView,
)
from .ml_views import (
    HighLowDemandRoutesView,
    MLIntervalDemandPredictView,
    MLModelMetricsView,
    MLModelRetrainView,
)
from .operational_views import (
    AllocationHistoryAndAuditView,
    AutomaticReallocationEvaluateView,
    BusDetailUpdateView,
    BusInventoryListCreateView,
    CrowdMonitoringView,
    DepotDetailManageView,
    DepotManagementView,
    DriverAssignmentsPortalView,
    DynamicAllocationOptimizeView,
    EventDetailLifecycleView,
    EventManagementListCreateView,
    InteractiveSimulationView,
    LiveDemandMapOverviewView,
    NotificationCenterView,
    NotificationInlineDecisionView,
    NotificationMarkReadView,
    NotificationRetryView,
    RouteManagementDetailView,
    RouteManagementListCreateView,
    SystemSettingsView,
    TransferActionView,
    TransferListView,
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
    path("daily/", DailyView.as_view(), name="api-daily"),
    path("datasets/import/", DatasetImportListUploadView.as_view(), name="api-datasets-import"),
    path("datasets/provenance/", DatasetProvenanceView.as_view(), name="api-datasets-provenance"),
    # ML Demand Prediction, Benchmarking & High/Low Route Classifiers
    path("ml/models/", MLModelMetricsView.as_view(), name="api-ml-models"),
    path("ml/retrain/", MLModelRetrainView.as_view(), name="api-ml-retrain"),
    path("ml/predict/", MLIntervalDemandPredictView.as_view(), name="api-ml-predict"),
    path("routes/demand-band/", HighLowDemandRoutesView.as_view(), name="api-routes-demand-band"),
    # v2 Dynamic Fleet Allocation, Approvals, Notifications, Crowd, Map & Simulation
    path("v2/depots/", DepotManagementView.as_view(), name="api-v2-depots"),
    path("v2/depots/<int:depot_id>/", DepotDetailManageView.as_view(), name="api-v2-depot-detail"),
    path("v2/map-overview/", LiveDemandMapOverviewView.as_view(), name="api-v2-map-overview"),
    path("v2/buses/", BusInventoryListCreateView.as_view(), name="api-v2-buses"),
    path("v2/buses/<int:bus_id>/", BusDetailUpdateView.as_view(), name="api-v2-bus-detail"),
    path("v2/routes/", RouteManagementListCreateView.as_view(), name="api-v2-routes"),
    path("v2/routes/<int:route_id>/", RouteManagementDetailView.as_view(), name="api-v2-route-detail"),
    path("v2/events/", EventManagementListCreateView.as_view(), name="api-v2-events"),
    path("v2/events/<int:event_id>/", EventDetailLifecycleView.as_view(), name="api-v2-event-detail"),
    path("v2/crowd/", CrowdMonitoringView.as_view(), name="api-v2-crowd"),
    path("v2/allocations/optimize/", DynamicAllocationOptimizeView.as_view(), name="api-v2-allocations-optimize"),
    path("v2/reallocation/routes/", SmartRouteView.as_view()),
    path("v2/reallocation/balance/", BalanceView.as_view()),
    path("v2/reallocation/evaluate/", AutomaticReallocationEvaluateView.as_view(), name="api-v2-reallocation-evaluate"),
    path("v2/transfers/", TransferListView.as_view(), name="api-v2-transfers"),
    path("v2/transfers/<int:transfer_id>/action/", TransferActionView.as_view(), name="api-v2-transfer-action"),
    path("v2/driver/assignments/", DriverAssignmentsPortalView.as_view(), name="api-v2-driver-assignments"),
    path("v2/notifications/", NotificationCenterView.as_view(), name="api-v2-notifications"),
    path("v2/notifications/read-all/", NotificationMarkReadView.as_view(), name="api-v2-notifications-read-all"),
    path("v2/notifications/<int:notification_id>/read/", NotificationMarkReadView.as_view(), name="api-v2-notification-read"),
    path("v2/notifications/<int:notification_id>/retry/", NotificationRetryView.as_view(), name="api-v2-notification-retry"),
    path("v2/notifications/<int:notification_id>/decision/", NotificationInlineDecisionView.as_view(), name="api-v2-notification-decision"),
    path("v2/allocation-history/", AllocationHistoryAndAuditView.as_view(), name="api-v2-allocation-history"),
    path("v2/simulation/", InteractiveSimulationView.as_view(), name="api-v2-simulation"),
    path("v2/settings/", SystemSettingsView.as_view(), name="api-v2-settings"),
    # 2027 Event-Based Real-Time Intelligence Module
    path("v2/event-intelligence/calendar/", EventIntelligenceCalendarView.as_view(), name="api-v2-ei-calendar"),
    path("v2/event-intelligence/import-calendar/", AnnualCalendarImportView.as_view(), name="api-v2-ei-import-calendar"),
    path("v2/event-intelligence/canonical-events/<int:event_id>/", CanonicalEventDetailView.as_view(), name="api-v2-ei-canonical-detail"),
    path("v2/event-intelligence/refresh/", EventFeedRefreshView.as_view(), name="api-v2-ei-refresh"),
    path("v2/event-intelligence/manual-events/", ManagedEventListCreateView.as_view(), name="api-v2-ei-manual-list"),
    path("v2/event-intelligence/manual-events/<int:event_id>/", ManagedEventDetailView.as_view(), name="api-v2-ei-manual-detail"),
    path("v2/event-intelligence/analysis/", EventAnalysisPredictionView.as_view(), name="api-v2-ei-analysis"),
    path("v2/event-intelligence/propose-transfer/", EventTransferProposalView.as_view(), name="api-v2-ei-propose-transfer"),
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
