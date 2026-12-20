from django.contrib import admin

from .models import DepotFleet, LiveBusOccupancy, PassengerRecord


@admin.register(PassengerRecord)
class PassengerRecordAdmin(admin.ModelAdmin):
    list_display = (
        "depot",
        "month",
        "scch_no",
        "route",
        "service_type",
        "shakthi",
        "non_shakthi",
        "total",
        "data_type",
    )
    list_filter = ("depot", "year", "service_type", "data_type")
    search_fields = ("route", "scch_no", "origin", "destination", "festivals_events")


@admin.register(DepotFleet)
class DepotFleetAdmin(admin.ModelAdmin):
    list_display = (
        "depot",
        "total_buses",
        "operating_buses",
        "available_buses",
        "maintenance_buses",
        "breakdown_buses",
        "reserved_buses",
        "updated_at",
    )


@admin.register(LiveBusOccupancy)
class LiveBusOccupancyAdmin(admin.ModelAdmin):
    list_display = (
        "bus_number",
        "depot",
        "scch_no",
        "route",
        "service_type",
        "current_passengers",
        "capacity",
        "status",
        "last_updated",
    )
    list_filter = ("depot", "status", "service_type")
    search_fields = ("bus_number", "route", "scch_no")
