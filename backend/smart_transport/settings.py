"""Django settings for Smart Transport AI backend."""

from __future__ import annotations

import os
import socket
from datetime import timedelta
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
PROJECT_ROOT = BASE_DIR.parent
DATA_DIR = PROJECT_ROOT / "data"
ML_ARTIFACTS_DIR = BASE_DIR / "machine_learning" / "artifacts"
ML_ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)

# Load environment variables from backend/.env or root .env if present
load_dotenv(BASE_DIR / ".env")
load_dotenv(PROJECT_ROOT / ".env")


def _env_bool(name: str, default: bool) -> bool:
    val = os.getenv(name)
    if val is None:
        return default
    return val.strip().lower() in ("1", "true", "yes", "on")


def _postgres_reachable(host: str, port: int, timeout: float = 0.35) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


SECRET_KEY = os.getenv(
    "DJANGO_SECRET_KEY",
    "django-insecure-smart-transport-ai-dev-secret-key-change-in-prod",
)

DEBUG = _env_bool("DJANGO_DEBUG", True)

ALLOWED_HOSTS = [
    h.strip()
    for h in os.getenv("DJANGO_ALLOWED_HOSTS", "127.0.0.1,localhost,10.0.2.2,*" if DEBUG else "127.0.0.1,localhost").split(",")
    if h.strip()
]

INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "corsheaders",
    "rest_framework",
    "rest_framework_simplejwt",
    "drf_spectacular",
    "transport",
]

MIDDLEWARE = [
    "corsheaders.middleware.CorsMiddleware",
    "django.middleware.security.SecurityMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

CORS_ALLOW_ALL_ORIGINS = DEBUG
CORS_ALLOWED_ORIGINS = [origin.strip() for origin in os.getenv("DJANGO_CORS_ORIGINS", "").split(",") if origin.strip()]

ROOT_URLCONF = "smart_transport.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.debug",
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "smart_transport.wsgi.application"
ASGI_APPLICATION = "smart_transport.asgi.application"

# PostgreSQL primary configuration with optional local dev fallback to SQLite
DB_ENGINE_PREF = os.getenv("DB_ENGINE", "postgresql").strip().lower()
DB_FALLBACK_SQLITE = _env_bool("DB_FALLBACK_SQLITE", True)
PG_HOST = os.getenv("POSTGRES_HOST", "127.0.0.1").strip()
PG_PORT = int(os.getenv("POSTGRES_PORT", "5432"))

POSTGRES_DATABASE_CONFIG = {
    "ENGINE": "django.db.backends.postgresql",
    "NAME": os.getenv("POSTGRES_DB", "smart_transport_ai"),
    "USER": os.getenv("POSTGRES_USER", "postgres"),
    "PASSWORD": os.getenv("POSTGRES_PASSWORD", "postgres"),
    "HOST": PG_HOST,
    "PORT": str(PG_PORT),
    "CONN_MAX_AGE": 60,
}

SQLITE_DATABASE_CONFIG = {
    "ENGINE": "django.db.backends.sqlite3",
    "NAME": BASE_DIR / "db.sqlite3",
}

if DB_ENGINE_PREF in ("postgresql", "postgres", "psql"):
    if not DB_FALLBACK_SQLITE or _postgres_reachable(PG_HOST, PG_PORT):
        DATABASES = {"default": POSTGRES_DATABASE_CONFIG}
        ACTIVE_DATABASE_BACKEND = "postgresql"
    else:
        DATABASES = {"default": SQLITE_DATABASE_CONFIG}
        ACTIVE_DATABASE_BACKEND = "sqlite3_fallback"
else:
    DATABASES = {"default": SQLITE_DATABASE_CONFIG}
    ACTIVE_DATABASE_BACKEND = "sqlite3"

AUTH_PASSWORD_VALIDATORS = []

LANGUAGE_CODE = "en-us"
TIME_ZONE = "Asia/Kolkata"
USE_I18N = True
USE_TZ = True

STATIC_URL = "static/"

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "rest_framework_simplejwt.authentication.JWTAuthentication",
        "rest_framework.authentication.SessionAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": [
        "rest_framework.permissions.AllowAny",
    ],
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    "URL_FORMAT_OVERRIDE": None,
}

SIMPLE_JWT = {
    "ACCESS_TOKEN_LIFETIME": timedelta(
        minutes=int(os.getenv("JWT_ACCESS_TOKEN_LIFETIME_MINUTES", "180"))
    ),
    "REFRESH_TOKEN_LIFETIME": timedelta(
        days=int(os.getenv("JWT_REFRESH_TOKEN_LIFETIME_DAYS", "7"))
    ),
    "ROTATE_REFRESH_TOKENS": False,
    "AUTH_HEADER_TYPES": ("Bearer",),
}

SPECTACULAR_SETTINGS = {
    "TITLE": "Smart Transport AI — Dynamic Fleet Allocation & Optimization API",
    "DESCRIPTION": (
        "Production REST API for AI-based public transportation passenger demand prediction, "
        "Google OR-Tools dynamic bus allocation & automatic reallocation, crowd monitoring, "
        "multi-stage depot/regional manager approval workflows, notifications, and simulation."
    ),
    "VERSION": "2.0.0",
    "SERVE_INCLUDE_SCHEMA": False,
    "DISABLE_ERRORS_AND_WARNINGS": True,
}

# Celery & Redis configuration
CELERY_BROKER_URL = os.getenv("CELERY_BROKER_URL", "redis://127.0.0.1:6379/0")
CELERY_RESULT_BACKEND = os.getenv("CELERY_RESULT_BACKEND", "redis://127.0.0.1:6379/0")
CELERY_ACCEPT_CONTENT = ["json"]
CELERY_TASK_SERIALIZER = "json"
CELERY_RESULT_SERIALIZER = "json"
CELERY_TIMEZONE = TIME_ZONE
CELERY_TASK_ALWAYS_EAGER = _env_bool(
    "CELERY_TASK_ALWAYS_EAGER",
    not _postgres_reachable("127.0.0.1", 6379, timeout=0.2),
)
CELERY_TASK_EAGER_PROPAGATES = True

# Firebase Cloud Messaging (ONLY for push notifications)
FCM_ENABLED = _env_bool("FCM_ENABLED", False)
FCM_PROJECT_ID = os.getenv("FCM_PROJECT_ID", "")

# Fleet Optimization & Reallocation Defaults
FLEET_OPTIMIZATION_CONFIG = {
    "BUS_DEFAULT_CAPACITY": int(os.getenv("BUS_DEFAULT_CAPACITY", "50")),
    "MIN_ROUTE_SERVICE_BUSES": int(os.getenv("MIN_ROUTE_SERVICE_BUSES", "1")),
    "FUEL_COST_PER_KM_INR": float(os.getenv("FUEL_COST_PER_KM_INR", "42.0")),
    "DRIVER_COST_PER_HOUR_INR": float(os.getenv("DRIVER_COST_PER_HOUR_INR", "260.0")),
    "REALLOCATION_MONITOR_INTERVAL_MINS": int(
        os.getenv("REALLOCATION_MONITOR_INTERVAL_MINS", "15")
    ),
    "DEMAND_DROP_THRESHOLD_PCT": float(os.getenv("DEMAND_DROP_THRESHOLD_PCT", "20.0")),
    "MIN_ASSIGNMENT_DURATION_MINS": int(os.getenv("MIN_ASSIGNMENT_DURATION_MINS", "90")),
    "TRANSFER_COOLDOWN_MINS": int(os.getenv("TRANSFER_COOLDOWN_MINS", "60")),
    "REGIONAL_APPROVAL_BUS_THRESHOLD": int(
        os.getenv("REGIONAL_APPROVAL_BUS_THRESHOLD", "10")
    ),
}

TEST_RUNNER = "smart_transport.test_runner.TransportTestRunner"
