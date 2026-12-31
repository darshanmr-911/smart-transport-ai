"""Celery background tasks for continuous demand monitoring, automatic reallocation, and notification retries."""

from __future__ import annotations

from celery import shared_task

from machine_learning.optimization_engine import evaluate_post_peak_reallocation

from .models import Notification
from .notification_service import notify_transfer_recommended, retry_notification_delivery


@shared_task(name="transport.tasks.monitor_demand_and_reallocate_task")
def monitor_demand_and_reallocate_task() -> dict:
    """Periodic background task monitoring active deployments and generating post-peak reallocation recommendations."""
    from .balance_views import restore
    returns = restore()
    result = evaluate_post_peak_reallocation(
        materialize=True,
        is_simulation=False,
        notify_callback=notify_transfer_recommended,
    )
    return {
        "evaluated": result["evaluated_active_transfers"],
        "recommendations_created": result["recommendations_count"] + returns,
    }


@shared_task(name="transport.tasks.retry_pending_notifications_task")
def retry_pending_notifications_task() -> dict:
    """Retry push notifications currently in RETRYING state up to max_retries."""
    pending = list(
        Notification.objects.filter(delivery_status="RETRYING").order_by("created_at")[:25]
    )
    retried = 0
    for notif in pending:
        if notif.retry_count < notif.max_retries:
            retry_notification_delivery(notif)
            retried += 1
    return {"retried_count": retried}


@shared_task(name="transport.tasks.sync_external_event_feed_task")
def sync_external_event_feed_task() -> dict:
    """Periodically poll authorized external official event feed when configured."""
    from .event_intelligence import sync_external_event_sources

    return sync_external_event_sources(trigger="CELERY_PERIODIC")
