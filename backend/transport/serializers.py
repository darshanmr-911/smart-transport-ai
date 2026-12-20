"""DRF Serializers for Smart Transport AI."""

from rest_framework import serializers

from .models import DepotFleet, LiveBusOccupancy, PassengerRecord


class PassengerRecordSerializer(serializers.ModelSerializer):
    class Meta:
        model = PassengerRecord
        fields = [
            "id",
            "depot",
            "month",
            "year",
            "month_no",
            "si_no",
            "scch_no",
            "origin",
            "destination",
            "route",
            "service_type",
            "inter_intra",
            "shakthi",
            "non_shakthi",
            "total",
            "route_group",
            "festivals_events",
            "data_type",
        ]


class DepotFleetSerializer(serializers.ModelSerializer):
    deployable_buses = serializers.IntegerField(read_only=True)

    class Meta:
        model = DepotFleet
        fields = [
            "id",
            "depot",
            "total_buses",
            "operating_buses",
            "available_buses",
            "maintenance_buses",
            "breakdown_buses",
            "reserved_buses",
            "deployable_buses",
            "updated_at",
        ]


class LiveBusOccupancySerializer(serializers.ModelSerializer):
    occupancy_percentage = serializers.FloatField(read_only=True)

    class Meta:
        model = LiveBusOccupancy
        fields = [
            "id",
            "bus_number",
            "depot",
            "scch_no",
            "origin",
            "destination",
            "route",
            "service_type",
            "capacity",
            "current_passengers",
            "occupancy_percentage",
            "status",
            "last_updated",
        ]
