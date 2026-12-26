"""Smart Transport AI Django package initializer with Celery app export."""

from .celery import app as celery_app

__all__ = ("celery_app",)
