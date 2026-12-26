"""URL configuration for Smart Transport AI."""

from django.conf import settings
from django.contrib import admin
from django.http import JsonResponse
from django.urls import include, path
from drf_spectacular.views import (
    SpectacularAPIView,
    SpectacularRedocView,
    SpectacularSwaggerView,
)


def health_check(request):
    return JsonResponse(
        {
            "status": "ok",
            "service": "Smart Transport AI Backend",
            "version": "2.0.0",
            "database_backend": getattr(settings, "ACTIVE_DATABASE_BACKEND", "default"),
            "fcm_configured": bool(getattr(settings, "FCM_ENABLED", False)),
        }
    )


urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/health/", health_check, name="health-check"),
    path("api/schema/", SpectacularAPIView.as_view(), name="openapi-schema"),
    path(
        "api/docs/",
        SpectacularSwaggerView.as_view(url_name="openapi-schema"),
        name="swagger-ui",
    ),
    path(
        "api/redoc/",
        SpectacularRedocView.as_view(url_name="openapi-schema"),
        name="redoc-ui",
    ),
    path("api/", include("transport.urls")),
]
