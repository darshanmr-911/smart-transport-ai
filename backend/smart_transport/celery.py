"""Celery application configuration for Smart Transport AI."""

import os

from celery import Celery
from celery.schedules import crontab

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "smart_transport.settings")

app = Celery("smart_transport")
app.config_from_object("django.conf:settings", namespace="CELERY")
app.autodiscover_tasks()

app.conf.beat_schedule = {
    "continuous-demand-and-reallocation-monitor": {
        "task": "transport.tasks.monitor_demand_and_reallocate_task",
        "schedule": crontab(minute="*/15"),
    },
    "retry-failed-notifications": {
        "task": "transport.tasks.retry_pending_notifications_task",
        "schedule": crontab(minute="*/5"),
    },
    "sync-external-event-feed": {
        "task": "transport.tasks.sync_external_event_feed_task",
        "schedule": crontab(minute=0, hour="*/6"),
    },
}
