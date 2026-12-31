"""Normalized database models for Smart Transport AI.

Covers all 20 required operational domains while preserving legacy v1 models
(`PassengerRecord`, `DepotFleet`, `LiveBusOccupancy`) for backward compatibility.
"""

from __future__ import annotations

from django.contrib.auth.models import User
from django.db import models
from django.utils import timezone


# ==============================================================================
# Enumerations & Choice Sets
# ==============================================================================


class DepotChoices(models.TextChoices):
    RAMANAGARA = "Ramanagara", "Ramanagara"
    HAROHALLI = "Harohalli", "Harohalli"
    KANAKAPURA = "Kanakapura", "Kanakapura"
    CHANNAPATNA = "Channapatna", "Channapatna"
    MAGADI = "Magadi", "Magadi"
    MYSURU = "Mysuru", "Mysuru"
    MAJESTIC = "Majestic", "Majestic"
    SILK_BOARD = "Silk Board", "Silk Board"
    BANASHANKARI = "Banashankari", "Banashankari"


class OccupancyStatusChoices(models.TextChoices):
    NORMAL = "Normal", "Normal"
    HIGH = "High", "High"
    OVERLOADED = "Overloaded", "Overloaded"


class UserRoleChoices(models.TextChoices):
    SUPER_ADMIN = "SUPER_ADMIN", "Super Admin"
    REGIONAL_MANAGER = "REGIONAL_MANAGER", "Regional Manager"
    DEPOT_MANAGER = "DEPOT_MANAGER", "Depot Manager"
    DRIVER = "DRIVER", "Driver"


class BusStatusChoices(models.TextChoices):
    OPERATING = "OPERATING", "Operating on Scheduled Route"
    AVAILABLE = "AVAILABLE", "Available Surplus in Depot"
    ALLOCATED_TEMP = "ALLOCATED_TEMP", "Temporarily Allocated to High-Demand Route"
    IN_TRANSIT = "IN_TRANSIT", "In Transit (Inter-Depot Transfer)"
    MAINTENANCE = "MAINTENANCE", "Under Maintenance"
    BREAKDOWN = "BREAKDOWN", "Breakdown / Unserviceable"
    RESERVED = "RESERVED", "Emergency / Statutory Reserve"


class DriverStatusChoices(models.TextChoices):
    AVAILABLE = "AVAILABLE", "Available for Dispatch"
    ON_DUTY = "ON_DUTY", "On Scheduled Route Duty"
    IN_TRANSIT = "IN_TRANSIT", "Driving Inter-Depot Transfer"
    OFF_DUTY = "OFF_DUTY", "Off Duty"
    REST_MANDATORY = "REST_MANDATORY", "Mandatory Rest Period"


class DataProvenanceChoices(models.TextChoices):
    ACTUAL_HISTORICAL = "ACTUAL_HISTORICAL", "Actual Historical Record"
    SYNTHETIC_DATASET = "SYNTHETIC_DATASET", "Synthetic Demonstration Dataset"
    MANUAL_REPORT = "MANUAL_REPORT", "Manual Manager Report"
    TICKETING = "TICKETING", "Ticketing Feed"
    SIMULATION = "SIMULATION", "Interactive Simulation Record"


class DemandLevelChoices(models.TextChoices):
    LOW = "LOW", "Low"
    MEDIUM = "MEDIUM", "Medium"
    HIGH = "HIGH", "High"
    VERY_HIGH = "VERY_HIGH", "Very High"


class EventTypeChoices(models.TextChoices):
    FESTIVAL = "FESTIVAL", "Festival / Jathre"
    SPORTS_MATCH = "SPORTS_MATCH", "Sports Match (Stadium)"
    CONCERT = "CONCERT", "Concert / Cultural Show"
    RELIGIOUS = "RELIGIOUS", "Religious Gathering"
    COLLEGE_EVENT = "COLLEGE_EVENT", "University / College Event"
    TRANSIT_HUB_SURGE = "TRANSIT_HUB_SURGE", "Railway / Bus Station Unexpected Surge"
    PUBLIC_GATHERING = "PUBLIC_GATHERING", "Public Gathering / Tourist Surge"


class PriorityChoices(models.TextChoices):
    LOW = "LOW", "Low"
    MEDIUM = "MEDIUM", "Medium"
    HIGH = "HIGH", "High"
    CRITICAL = "CRITICAL", "Critical"


class CrowdSourceChoices(models.TextChoices):
    MANUAL_MANAGER = "MANUAL_MANAGER", "Manual Crowd Report (Manager)"
    HISTORICAL = "HISTORICAL", "Historical Ridership Baseline"
    EVENT_SCHEDULE = "EVENT_SCHEDULE", "Registered Event Schedule"
    TICKETING = "TICKETING", "Ticketing / Pass Count"
    SIMULATED_REALTIME = "SIMULATED_REALTIME", "Simulated Real-Time Passenger Count"
    CCTV_OPTIONAL = "CCTV_OPTIONAL", "Optional CCTV Crowd Counter (Connector)"
    GPS_OPTIONAL = "GPS_OPTIONAL", "Optional GPS Fleet Telemetry (Connector)"


class TransferLifecycleChoices(models.TextChoices):
    PROPOSED = "PROPOSED", "Proposed"
    PENDING_APPROVAL = "PENDING_APPROVAL", "Pending Approval"
    APPROVED = "APPROVED", "Approved"
    DISPATCHED = "DISPATCHED", "Dispatched"
    IN_TRANSIT = "IN_TRANSIT", "In Transit"
    ARRIVED = "ARRIVED", "Arrived"
    ACTIVE = "ACTIVE", "Active on Destination Route"
    REALLOCATION_REQUESTED = "REALLOCATION_REQUESTED", "Reallocation Requested"
    RETURNED = "RETURNED", "Returned to Original Depot"
    REALLOCATED = "REALLOCATED", "Reallocated to New High-Demand Route"
    REJECTED = "REJECTED", "Rejected"
    CANCELLED = "CANCELLED", "Cancelled"


class NotificationTriggerChoices(models.TextChoices):
    DEMAND_INCREASE = "DEMAND_INCREASE", "Passenger Demand Increased"
    SHORTAGE_PREDICTED = "SHORTAGE_PREDICTED", "Bus Shortage Predicted"
    SURPLUS_IDENTIFIED = "SURPLUS_IDENTIFIED", "Surplus Buses Identified"
    EVENT_APPROACHING = "EVENT_APPROACHING", "Event Approaching"
    TRANSFER_RECOMMENDED = "TRANSFER_RECOMMENDED", "Bus Transfer Recommended"
    TRANSFER_APPROVED = "TRANSFER_APPROVED", "Transfer Approved"
    TRANSFER_REJECTED = "TRANSFER_REJECTED", "Transfer Rejected"
    BUSES_DISPATCHED = "BUSES_DISPATCHED", "Buses Dispatched"
    BUSES_ARRIVED = "BUSES_ARRIVED", "Buses Arrived"
    DEMAND_DECREASE = "DEMAND_DECREASE", "Passenger Demand Decreased"
    REALLOCATION_REQUIRED = "REALLOCATION_REQUIRED", "Bus Reallocation Required"
    EMERGENCY_SHORTAGE = "EMERGENCY_SHORTAGE", "Emergency Bus Shortage"


# ==============================================================================
# Preserved Legacy v1 Models (Backward Compatible)
# ==============================================================================


class PassengerRecord(models.Model):
    """Monthly route-level passenger ridership record per depot (v1 + imported rows)."""

    depot = models.CharField(
        max_length=80,
        db_index=True,
    )
    month = models.CharField(max_length=20, db_index=True)
    year = models.IntegerField(db_index=True)
    month_no = models.IntegerField(db_index=True)
    si_no = models.IntegerField(default=1)
    scch_no = models.CharField(max_length=40)
    origin = models.CharField(max_length=120)
    destination = models.CharField(max_length=120)
    route = models.CharField(max_length=255, db_index=True)
    service_type = models.CharField(max_length=50, db_index=True)
    inter_intra = models.CharField(max_length=50, default="Intra-State")
    shakthi = models.IntegerField()
    non_shakthi = models.IntegerField()
    total = models.IntegerField()
    route_group = models.CharField(max_length=120, blank=True)
    festivals_events = models.TextField(blank=True)
    data_type = models.CharField(max_length=30, default="Actual", db_index=True)

    class Meta:
        ordering = ["year", "month_no", "depot", "si_no"]
        indexes = [
            models.Index(fields=["depot", "year", "month_no"]),
            models.Index(fields=["depot", "service_type"]),
            models.Index(fields=["data_type"]),
        ]

    def __str__(self) -> str:
        return f"{self.depot} | {self.month} | {self.scch_no} ({self.route}) - {self.total}"


class DepotFleet(models.Model):
    """Depot-level bus fleet status breakdown (v1 compatible)."""

    depot = models.CharField(
        max_length=80,
        unique=True,
    )
    total_buses = models.IntegerField(default=0)
    operating_buses = models.IntegerField(default=0)
    available_buses = models.IntegerField(default=0)
    maintenance_buses = models.IntegerField(default=0)
    breakdown_buses = models.IntegerField(default=0)
    reserved_buses = models.IntegerField(default=0)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["depot"]

    @property
    def deployable_buses(self) -> int:
        return self.operating_buses + self.available_buses

    def __str__(self) -> str:
        return (
            f"{self.depot} Fleet: Total={self.total_buses}, "
            f"Operating={self.operating_buses}, Available={self.available_buses}"
        )


class LiveBusOccupancy(models.Model):
    """Simulated real-time bus crowd and occupancy status (v1 compatible)."""

    bus_number = models.CharField(max_length=40, unique=True)
    depot = models.CharField(
        max_length=80,
        db_index=True,
    )
    scch_no = models.CharField(max_length=40)
    origin = models.CharField(max_length=120)
    destination = models.CharField(max_length=120)
    route = models.CharField(max_length=255)
    service_type = models.CharField(max_length=50)
    capacity = models.IntegerField(default=50)
    current_passengers = models.IntegerField(default=0)
    status = models.CharField(
        max_length=20,
        choices=OccupancyStatusChoices.choices,
        default=OccupancyStatusChoices.NORMAL,
        db_index=True,
    )
    last_updated = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-current_passengers", "bus_number"]

    @staticmethod
    def compute_status(current_passengers: int, capacity: int = 50) -> str:
        if current_passengers > capacity:
            return OccupancyStatusChoices.OVERLOADED
        if current_passengers >= int(capacity * 0.76):
            return OccupancyStatusChoices.HIGH
        return OccupancyStatusChoices.NORMAL

    @property
    def occupancy_percentage(self) -> float:
        if self.capacity <= 0:
            return 0.0
        return round((self.current_passengers / self.capacity) * 100.0, 1)

    def save(self, *args, **kwargs):
        self.status = self.compute_status(self.current_passengers, self.capacity)
        super().save(*args, **kwargs)

    def __str__(self) -> str:
        return (
            f"{self.bus_number} ({self.depot} - {self.route}): "
            f"{self.current_passengers}/{self.capacity} [{self.status}]"
        )


# ==============================================================================
# Normalized Production Domain Models (v2)
# ==============================================================================


class TransportOperator(models.Model):
    """Public transit corporation / operator (e.g., KSRTC, BMTC)."""

    code = models.CharField(max_length=20, unique=True)
    name = models.CharField(max_length=150)
    region = models.CharField(max_length=120, default="Southern Karnataka")
    headquarters = models.CharField(max_length=120, default="Bengaluru")
    allow_inter_operator_sharing = models.BooleanField(default=True)
    fuel_cost_per_km_inr = models.FloatField(default=42.0)
    driver_cost_per_hour_inr = models.FloatField(default=260.0)
    min_route_service_ratio = models.FloatField(default=0.60)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["code"]

    def __str__(self) -> str:
        return f"{self.code} — {self.name}"


class Depot(models.Model):
    """Normalized transportation depot or major transit terminal."""

    code = models.CharField(max_length=24, unique=True)
    name = models.CharField(max_length=100, unique=True, db_index=True)
    operator = models.ForeignKey(
        TransportOperator,
        on_delete=models.PROTECT,
        related_name="depots",
    )
    region = models.CharField(max_length=100, default="Ramanagara Division", db_index=True)
    city = models.CharField(max_length=100, default="Ramanagara")
    latitude = models.FloatField()
    longitude = models.FloatField()
    total_capacity = models.IntegerField(default=100)
    min_reserve_buses = models.IntegerField(default=2)
    address = models.CharField(max_length=255, blank=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]
        indexes = [
            models.Index(fields=["region", "is_active"]),
        ]

    def __str__(self) -> str:
        return f"{self.name} ({self.code})"


class DepotDistance(models.Model):
    """Road distance, travel duration, and deadhead operational cost between depots."""

    source_depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="outbound_distances",
    )
    destination_depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="inbound_distances",
    )
    distance_km = models.FloatField()
    estimated_travel_mins = models.IntegerField()
    fuel_cost_per_bus_inr = models.FloatField(default=0.0)
    corridor_name = models.CharField(max_length=180, blank=True)
    is_authorized_corridor = models.BooleanField(default=True)

    class Meta:
        ordering = ["distance_km"]
        constraints = [
            models.UniqueConstraint(
                fields=["source_depot", "destination_depot"],
                name="uniq_depot_distance_pair",
            ),
        ]
        indexes = [
            models.Index(fields=["source_depot", "is_authorized_corridor"]),
            models.Index(fields=["destination_depot", "distance_km"]),
        ]

    def __str__(self) -> str:
        return (
            f"{self.source_depot.name} -> {self.destination_depot.name} "
            f"({self.distance_km} km, {self.estimated_travel_mins} min)"
        )


class UserProfile(models.Model):
    """Role-based access control profile for Super Admin, Regional/Depot Managers, and Drivers."""

    user = models.OneToOneField(
        User,
        on_delete=models.CASCADE,
        related_name="profile",
    )
    role = models.CharField(
        max_length=30,
        choices=UserRoleChoices.choices,
        default=UserRoleChoices.DEPOT_MANAGER,
        db_index=True,
    )
    operator = models.ForeignKey(
        TransportOperator,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="staff_profiles",
    )
    assigned_depot = models.ForeignKey(
        Depot,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="assigned_users",
    )
    managed_depots = models.ManyToManyField(
        Depot,
        blank=True,
        related_name="regional_managers",
    )
    managed_region = models.CharField(max_length=100, blank=True)
    phone = models.CharField(max_length=24, blank=True)
    fcm_device_token = models.CharField(max_length=255, blank=True)
    receive_push_notifications = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["role", "user__username"]

    def __str__(self) -> str:
        depot_label = self.assigned_depot.name if self.assigned_depot else "All Depots"
        return f"{self.user.username} ({self.role} @ {depot_label})"


class Route(models.Model):
    """Normalized transit route with minimum service guarantees and capacity parameters."""

    code = models.CharField(max_length=40, db_index=True)
    name = models.CharField(max_length=255, db_index=True)
    operator = models.ForeignKey(
        TransportOperator,
        on_delete=models.PROTECT,
        related_name="routes",
    )
    depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="routes",
    )
    origin = models.CharField(max_length=120)
    destination = models.CharField(max_length=120)
    origin_lat = models.FloatField(default=12.7150)
    origin_lng = models.FloatField(default=77.2813)
    destination_lat = models.FloatField(default=12.9767)
    destination_lng = models.FloatField(default=77.5713)
    distance_km = models.FloatField(default=45.0)
    estimated_trip_mins = models.IntegerField(default=75)
    service_type = models.CharField(max_length=50, default="Ordinary", db_index=True)
    inter_intra = models.CharField(max_length=50, default="Intra-State")
    route_group = models.CharField(max_length=120, blank=True)
    bus_capacity = models.IntegerField(default=50)
    min_buses_required = models.IntegerField(default=1)
    scheduled_buses = models.IntegerField(default=2)
    trips_per_bus_per_day = models.IntegerField(default=4)
    base_frequency_mins = models.IntegerField(default=30)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["depot__name", "code"]
        constraints = [
            models.UniqueConstraint(
                fields=["depot", "code"],
                name="uniq_depot_route_code",
            ),
        ]
        indexes = [
            models.Index(fields=["depot", "service_type"]),
            models.Index(fields=["origin", "destination"]),
        ]

    def __str__(self) -> str:
        return f"{self.depot.name} [{self.code}] {self.name}"


class Bus(models.Model):
    """Individual fleet vehicle tracking original depot, current depot, route, and cooldown."""

    registration_number = models.CharField(max_length=40, unique=True)
    operator = models.ForeignKey(
        TransportOperator,
        on_delete=models.PROTECT,
        related_name="buses",
    )
    original_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="home_buses",
    )
    current_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="present_buses",
    )
    current_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="assigned_buses_set",
    )
    service_type = models.CharField(max_length=50, default="Ordinary")
    capacity = models.IntegerField(default=50)
    status = models.CharField(
        max_length=30,
        choices=BusStatusChoices.choices,
        default=BusStatusChoices.OPERATING,
        db_index=True,
    )
    assigned_since = models.DateTimeField(null=True, blank=True)
    last_transfer_at = models.DateTimeField(null=True, blank=True)
    cooldown_until = models.DateTimeField(null=True, blank=True)
    odometer_km = models.FloatField(default=42000.0)
    is_simulation = models.BooleanField(default=False, db_index=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["registration_number"]
        indexes = [
            models.Index(fields=["current_depot", "status", "is_simulation"]),
            models.Index(fields=["original_depot", "current_depot"]),
        ]

    @property
    def is_displaced_from_origin(self) -> bool:
        return self.original_depot_id != self.current_depot_id

    @property
    def in_cooldown(self) -> bool:
        return bool(self.cooldown_until and self.cooldown_until > timezone.now())

    def __str__(self) -> str:
        return f"{self.registration_number} ({self.status} @ {self.current_depot.name})"


class Driver(models.Model):
    """Bus driver availability, depot assignment, and shift constraints."""

    employee_id = models.CharField(max_length=32, unique=True)
    user = models.OneToOneField(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="driver_record",
    )
    full_name = models.CharField(max_length=120)
    phone = models.CharField(max_length=24, blank=True)
    license_number = models.CharField(max_length=40, unique=True)
    home_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="home_drivers",
    )
    current_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="present_drivers",
    )
    assigned_bus = models.ForeignKey(
        Bus,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="drivers",
    )
    conductor_available = models.BooleanField(default=True)
    status = models.CharField(
        max_length=24,
        choices=DriverStatusChoices.choices,
        default=DriverStatusChoices.AVAILABLE,
        db_index=True,
    )
    shift_hours_today = models.FloatField(default=3.0)
    max_shift_hours = models.FloatField(default=9.0)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["employee_id"]
        indexes = [
            models.Index(fields=["current_depot", "status"]),
        ]

    @property
    def remaining_shift_hours(self) -> float:
        return max(0.0, round(self.max_shift_hours - self.shift_hours_today, 2))

    def __str__(self) -> str:
        return f"{self.employee_id} - {self.full_name} ({self.status})"


class BusSchedule(models.Model):
    """Scheduled trip timetable linking routes, buses, and drivers."""

    DAY_TYPES = [
        ("WEEKDAY", "Weekday"),
        ("WEEKEND", "Weekend"),
        ("FESTIVAL_SPECIAL", "Festival / Event Special"),
    ]

    schedule_code = models.CharField(max_length=48, db_index=True)
    route = models.ForeignKey(
        Route,
        on_delete=models.CASCADE,
        related_name="schedules",
    )
    bus = models.ForeignKey(
        Bus,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="schedules",
    )
    driver = models.ForeignKey(
        Driver,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="schedules",
    )
    departure_time = models.TimeField()
    arrival_time = models.TimeField()
    frequency_mins = models.IntegerField(default=30)
    trips_count = models.IntegerField(default=4)
    day_type = models.CharField(max_length=24, choices=DAY_TYPES, default="WEEKDAY")
    trip_status = models.CharField(max_length=32, default="SCHEDULED")
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["route__depot__name", "schedule_code", "departure_time"]
        indexes = [
            models.Index(fields=["route", "is_active"]),
        ]

    def __str__(self) -> str:
        return f"{self.schedule_code} ({self.route.name})"


class DatasetImportLog(models.Model):
    """Audit record for reusable Excel/CSV dataset imports and data-cleaning summaries."""

    file_name = models.CharField(max_length=255)
    file_format = models.CharField(max_length=16)
    depot_label = models.CharField(max_length=80, blank=True)
    sheet_name = models.CharField(max_length=80, blank=True)
    total_rows_read = models.IntegerField(default=0)
    rows_imported = models.IntegerField(default=0)
    actual_rows_count = models.IntegerField(default=0)
    synthetic_rows_count = models.IntegerField(default=0)
    duplicate_rows_skipped = models.IntegerField(default=0)
    invalid_rows_rejected = models.IntegerField(default=0)
    missing_values_cleaned = models.IntegerField(default=0)
    columns_mapped_json = models.JSONField(default=dict, blank=True)
    validation_warnings_json = models.JSONField(default=list, blank=True)
    status = models.CharField(max_length=24, default="SUCCESS")
    imported_by = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="dataset_imports",
    )
    imported_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-imported_at"]

    def __str__(self) -> str:
        return f"{self.file_name} ({self.rows_imported}/{self.total_rows_read} imported)"


class PassengerDemand(models.Model):
    """Normalized passenger demand fact table clearly separating Actual, Synthetic, and Simulation data."""

    GRANULARITY_CHOICES = [
        ("HOURLY", "Hourly"),
        ("DAILY", "Daily"),
        ("MONTHLY", "Monthly"),
    ]

    depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="passenger_demands",
    )
    route = models.ForeignKey(
        Route,
        on_delete=models.CASCADE,
        related_name="passenger_demands",
    )
    period_date = models.DateField(db_index=True)
    time_slot = models.CharField(max_length=24, default="ALL_DAY")
    year = models.IntegerField(db_index=True)
    month_no = models.IntegerField(db_index=True)
    day_of_week = models.IntegerField(default=0)
    granularity = models.CharField(max_length=16, choices=GRANULARITY_CHOICES, default="MONTHLY")
    shakthi_passengers = models.IntegerField(default=0)
    non_shakthi_passengers = models.IntegerField(default=0)
    total_passengers = models.IntegerField(default=0)
    official_monthly_total = models.IntegerField(null=True, blank=True)
    is_holiday = models.BooleanField(default=False)
    festival_or_event_name = models.CharField(max_length=255, blank=True)
    weather_condition = models.CharField(max_length=40, default="Normal")
    traffic_condition = models.CharField(max_length=40, default="Normal")
    provenance = models.CharField(
        max_length=32,
        choices=DataProvenanceChoices.choices,
        default=DataProvenanceChoices.ACTUAL_HISTORICAL,
        db_index=True,
    )
    is_simulation = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-period_date", "depot__name", "route__code"]
        indexes = [
            models.Index(fields=["depot", "year", "month_no", "is_simulation"]),
            models.Index(fields=["route", "period_date"]),
            models.Index(fields=["provenance", "is_simulation"]),
        ]

    def __str__(self) -> str:
        return (
            f"{self.depot.name} | {self.route.code} | {self.period_date} | "
            f"{self.total_passengers} [{self.provenance}]"
        )


class ModelTrainingHistory(models.Model):
    """Stores chronological train/test evaluation metrics (MAE, RMSE, R2) for compared ML models."""

    run_id = models.CharField(max_length=64, db_index=True)
    model_name = models.CharField(max_length=80)
    algorithm = models.CharField(max_length=80)
    is_selected_best = models.BooleanField(default=False, db_index=True)
    split_strategy = models.CharField(
        max_length=120,
        default="Chronological Split (No Future Data Leakage)",
    )
    train_rows = models.IntegerField(default=0)
    test_rows = models.IntegerField(default=0)
    train_period_label = models.CharField(max_length=80, blank=True)
    test_period_label = models.CharField(max_length=80, blank=True)
    mae = models.FloatField()
    rmse = models.FloatField()
    r2_score = models.FloatField()
    feature_columns_json = models.JSONField(default=list, blank=True)
    hyperparameters_json = models.JSONField(default=dict, blank=True)
    artifact_path = models.CharField(max_length=255, blank=True)
    data_provenance_note = models.TextField(blank=True)
    trained_by = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="ml_training_runs",
    )
    trained_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-trained_at", "rmse"]
        indexes = [
            models.Index(fields=["is_selected_best", "-trained_at"]),
        ]

    def __str__(self) -> str:
        star = " [BEST]" if self.is_selected_best else ""
        return f"{self.model_name}{star}: MAE={self.mae:.1f}, RMSE={self.rmse:.1f}, R2={self.r2_score:.4f}"


class Event(models.Model):
    """Large-scale festival, sports match, concert, or public gathering driving dynamic bus demand."""

    STATUS_CHOICES = [
        ("UPCOMING", "Upcoming"),
        ("ACTIVE", "Active / Ongoing"),
        ("COMPLETED", "Completed"),
        ("CANCELLED", "Cancelled"),
    ]

    name = models.CharField(max_length=180, db_index=True)
    event_type = models.CharField(
        max_length=32,
        choices=EventTypeChoices.choices,
        default=EventTypeChoices.FESTIVAL,
    )
    location_name = models.CharField(max_length=180)
    latitude = models.FloatField(default=12.9788)
    longitude = models.FloatField(default=77.5996)
    primary_depot = models.ForeignKey(
        Depot,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="hosted_events",
    )
    affected_depots = models.ManyToManyField(
        Depot,
        blank=True,
        related_name="impacted_events",
    )
    affected_routes = models.ManyToManyField(
        Route,
        blank=True,
        related_name="impacted_events",
    )
    start_datetime = models.DateTimeField(db_index=True)
    end_datetime = models.DateTimeField(db_index=True)
    expected_attendance = models.IntegerField(default=5000)
    current_crowd_estimate = models.IntegerField(default=0)
    surge_multiplier = models.FloatField(default=1.25)
    priority = models.CharField(
        max_length=16,
        choices=PriorityChoices.choices,
        default=PriorityChoices.HIGH,
    )
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default="UPCOMING", db_index=True)
    destination_split_json = models.JSONField(default=dict, blank=True)
    is_rule_based_surge_estimate = models.BooleanField(default=True)
    is_simulation = models.BooleanField(default=False, db_index=True)
    notes = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["start_datetime", "name"]
        indexes = [
            models.Index(fields=["status", "is_simulation"]),
        ]

    def __str__(self) -> str:
        return f"{self.name} ({self.status})"


class DemandPrediction(models.Model):
    """Persisted route/time-interval demand prediction and shortage/surplus calculation."""

    METHODS = [
        ("ML_MODEL", "Trained ML Model"),
        ("ML_PLUS_RULE_EVENT", "Trained ML Baseline + Labeled Rule-Based Event/Crowd Adjustment"),
        ("SIMULATION", "Interactive Crowd Simulation"),
    ]

    depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="demand_predictions",
    )
    route = models.ForeignKey(
        Route,
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name="demand_predictions",
    )
    event = models.ForeignKey(
        Event,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="demand_predictions",
    )
    target_date = models.DateField(db_index=True)
    time_slot = models.CharField(max_length=32, default="PEAK_WINDOW")
    year = models.IntegerField(default=2026)
    month_no = models.IntegerField(default=10)
    baseline_ml_passengers = models.IntegerField(default=0)
    predicted_passengers = models.IntegerField(default=0)
    adjustment_factor = models.FloatField(default=1.0)
    prediction_method = models.CharField(max_length=32, choices=METHODS, default="ML_MODEL")
    model_used = models.CharField(max_length=80, default="RandomForestRegressor")
    weather_condition = models.CharField(max_length=40, default="Normal")
    traffic_condition = models.CharField(max_length=40, default="Normal")
    demand_level = models.CharField(
        max_length=16,
        choices=DemandLevelChoices.choices,
        default=DemandLevelChoices.MEDIUM,
        db_index=True,
    )
    required_buses = models.IntegerField(default=1)
    existing_buses = models.IntegerField(default=1)
    shortage_buses = models.IntegerField(default=0)
    surplus_buses = models.IntegerField(default=0)
    confidence_note = models.CharField(max_length=255, blank=True)
    is_simulation = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-target_date", "-predicted_passengers"]
        indexes = [
            models.Index(fields=["depot", "target_date", "is_simulation"]),
            models.Index(fields=["demand_level", "is_simulation"]),
        ]

    def __str__(self) -> str:
        target = self.route.code if self.route else self.depot.name
        return f"Pred {target} @ {self.target_date}: {self.predicted_passengers} pax (Req={self.required_buses})"


class CrowdObservation(models.Model):
    """Multi-source crowd observation (Manual manager report, event schedule, ticketing, simulation, optional CCTV/GPS)."""

    depot = models.ForeignKey(
        Depot,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="crowd_observations",
    )
    route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="crowd_observations",
    )
    event = models.ForeignKey(
        Event,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="crowd_observations",
    )
    location_name = models.CharField(max_length=180)
    observed_at = models.DateTimeField(default=timezone.now, db_index=True)
    observed_crowd_count = models.IntegerField()
    estimated_waiting_passengers = models.IntegerField(default=0)
    bus_occupancy_pct = models.FloatField(default=0.0)
    source = models.CharField(
        max_length=32,
        choices=CrowdSourceChoices.choices,
        default=CrowdSourceChoices.MANUAL_MANAGER,
        db_index=True,
    )
    is_live_connector_active = models.BooleanField(default=False)
    reported_by = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="reported_crowds",
    )
    triggers_recalculation = models.BooleanField(default=True)
    is_simulation = models.BooleanField(default=False, db_index=True)
    notes = models.TextField(blank=True)

    class Meta:
        ordering = ["-observed_at"]
        indexes = [
            models.Index(fields=["source", "is_simulation", "-observed_at"]),
        ]

    def __str__(self) -> str:
        return f"{self.location_name}: {self.observed_crowd_count} pax [{self.source}]"


class FleetAvailability(models.Model):
    """Point-in-time depot fleet, crew, surplus, and shortage snapshot."""

    depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="availability_snapshots",
    )
    snapshot_time = models.DateTimeField(default=timezone.now, db_index=True)
    total_buses = models.IntegerField(default=0)
    operating_buses = models.IntegerField(default=0)
    min_protected_buses = models.IntegerField(default=1)
    available_surplus_buses = models.IntegerField(default=0)
    allocated_out_buses = models.IntegerField(default=0)
    allocated_in_buses = models.IntegerField(default=0)
    maintenance_buses = models.IntegerField(default=0)
    breakdown_buses = models.IntegerField(default=0)
    reserved_buses = models.IntegerField(default=0)
    available_drivers = models.IntegerField(default=0)
    available_conductors = models.IntegerField(default=0)
    predicted_demand_passengers = models.IntegerField(default=0)
    required_buses = models.IntegerField(default=0)
    shortage_buses = models.IntegerField(default=0)
    is_simulation = models.BooleanField(default=False, db_index=True)

    class Meta:
        ordering = ["-snapshot_time", "depot__name"]
        indexes = [
            models.Index(fields=["depot", "is_simulation", "-snapshot_time"]),
        ]

    def __str__(self) -> str:
        return (
            f"{self.depot.name}: Surplus={self.available_surplus_buses}, "
            f"Shortage={self.shortage_buses}"
        )


class AllocationRecommendation(models.Model):
    """OR-Tools optimization engine output recommending inter-depot or inter-route bus allocation/reallocation."""

    REC_TYPES = [
        ("INITIAL_ALLOCATION", "Initial Shortage Allocation"),
        ("REALLOCATION", "Dynamic Reallocation to High-Demand Route"),
        ("RETURN_TO_ORIGIN", "Post-Peak Return to Original Depot"),
        ("ALTERNATIVE_PLAN", "Alternative Allocation Plan After Rejection"),
        ("EMERGENCY_SHORTAGE", "Emergency Shortage Mitigation"),
    ]
    REC_STATUS = [
        ("PROPOSED", "Proposed"),
        ("PENDING_APPROVAL", "Pending Manager Approval"),
        ("APPROVED", "Approved"),
        ("REJECTED", "Rejected"),
        ("MODIFICATION_REQUESTED", "Modification Requested"),
        ("EXECUTED", "Executed"),
        ("SUPERSEDED", "Superseded"),
    ]

    recommendation_code = models.CharField(max_length=48, unique=True)
    recommendation_type = models.CharField(
        max_length=32,
        choices=REC_TYPES,
        default="INITIAL_ALLOCATION",
    )
    event = models.ForeignKey(
        Event,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="allocation_recommendations",
    )
    source_depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="outbound_recommendations",
    )
    destination_depot = models.ForeignKey(
        Depot,
        on_delete=models.CASCADE,
        related_name="inbound_recommendations",
    )
    source_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="donor_recommendations",
    )
    destination_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="receiver_recommendations",
    )
    destination_label = models.CharField(max_length=180, blank=True)
    predicted_demand = models.IntegerField(default=0)
    existing_buses = models.IntegerField(default=0)
    required_buses = models.IntegerField(default=0)
    recommended_buses_count = models.IntegerField(default=0)
    remaining_shortage = models.IntegerField(default=0)
    distance_km = models.FloatField(default=0.0)
    estimated_travel_mins = models.IntegerField(default=0)
    estimated_cost_inr = models.FloatField(default=0.0)
    priority = models.CharField(
        max_length=16,
        choices=PriorityChoices.choices,
        default=PriorityChoices.HIGH,
    )
    status = models.CharField(max_length=32, choices=REC_STATUS, default="PROPOSED", db_index=True)
    solver_name = models.CharField(max_length=64, default="Google OR-Tools SCIP")
    reason = models.TextField()
    alternative_actions = models.TextField(blank=True)
    is_simulation = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at", "priority"]
        indexes = [
            models.Index(fields=["status", "is_simulation"]),
            models.Index(fields=["destination_depot", "status"]),
        ]

    def __str__(self) -> str:
        return (
            f"{self.recommendation_code}: {self.source_depot.name} -> "
            f"{self.destination_depot.name} ({self.recommended_buses_count} buses)"
        )


class BusTransfer(models.Model):
    """Transactional bus transfer record tracking the complete 10-stage approval & execution lifecycle."""
    balance = models.JSONField(null=True, blank=True)

    transfer_code = models.CharField(max_length=48, unique=True)
    recommendation = models.ForeignKey(
        AllocationRecommendation,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="transfers",
    )
    event = models.ForeignKey(
        Event,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="transfers",
    )
    source_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="outbound_transfers",
    )
    destination_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="inbound_transfers",
    )
    source_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="outbound_transfers",
    )
    destination_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="inbound_transfers",
    )
    destination_label = models.CharField(max_length=180, blank=True)
    predicted_demand = models.IntegerField(default=0)
    existing_buses_snapshot = models.IntegerField(default=0)
    required_buses_snapshot = models.IntegerField(default=0)
    buses_count = models.IntegerField(default=1)
    assigned_buses = models.ManyToManyField(
        Bus,
        blank=True,
        related_name="transfers",
    )
    assigned_driver = models.ForeignKey(
        Driver,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="assigned_transfers",
    )
    lifecycle_status = models.CharField(
        max_length=32,
        choices=TransferLifecycleChoices.choices,
        default=TransferLifecycleChoices.PENDING_APPROVAL,
        db_index=True,
    )
    requires_regional_approval = models.BooleanField(default=False)
    source_approved = models.BooleanField(default=False)
    destination_approved = models.BooleanField(default=False)
    regional_approved = models.BooleanField(default=False)
    distance_km = models.FloatField(default=0.0)
    estimated_travel_mins = models.IntegerField(default=30)
    delay_mins = models.IntegerField(default=0)
    estimated_cost_inr = models.FloatField(default=0.0)
    priority = models.CharField(
        max_length=16,
        choices=PriorityChoices.choices,
        default=PriorityChoices.HIGH,
    )
    reason = models.TextField()
    modification_notes = models.TextField(blank=True)
    requested_by = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="requested_transfers",
    )
    dispatched_at = models.DateTimeField(null=True, blank=True)
    arrived_at = models.DateTimeField(null=True, blank=True)
    activated_at = models.DateTimeField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)
    cooldown_until = models.DateTimeField(null=True, blank=True)
    is_return_transfer = models.BooleanField(default=False)
    parent_transfer = models.ForeignKey(
        "self",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="followup_transfers",
    )
    is_simulation = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["lifecycle_status", "is_simulation"]),
            models.Index(fields=["source_depot", "lifecycle_status"]),
            models.Index(fields=["destination_depot", "lifecycle_status"]),
        ]

    @property
    def is_fully_approved(self) -> bool:
        base_ok = self.source_approved and self.destination_approved
        if self.requires_regional_approval:
            return base_ok and self.regional_approved
        return base_ok

    def __str__(self) -> str:
        return (
            f"{self.transfer_code}: {self.source_depot.name} -> "
            f"{self.destination_depot.name} ({self.buses_count} buses) [{self.lifecycle_status}]"
        )


class TransferApproval(models.Model):
    """Granular approval, rejection, or modification decision on a BusTransfer."""

    STAGES = [
        ("SOURCE_DEPOT", "Source Depot Manager Approval"),
        ("DESTINATION_DEPOT", "Destination Depot Manager Approval"),
        ("REGIONAL_AUTHORIZATION", "Regional Manager Authorization"),
        ("SUPER_ADMIN_OVERRIDE", "Super Admin Authorization"),
    ]
    ACTIONS = [
        ("APPROVE", "Approve"),
        ("REJECT", "Reject"),
        ("REQUEST_MODIFICATION", "Request Modification"),
    ]

    transfer = models.ForeignKey(
        BusTransfer,
        on_delete=models.CASCADE,
        related_name="approvals",
    )
    approver = models.ForeignKey(
        User,
        on_delete=models.PROTECT,
        related_name="transfer_decisions",
    )
    approver_role = models.CharField(max_length=32)
    approval_stage = models.CharField(max_length=32, choices=STAGES)
    action = models.CharField(max_length=28, choices=ACTIONS)
    modified_buses_count = models.IntegerField(null=True, blank=True)
    comments = models.TextField(blank=True)
    decided_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["decided_at"]
        indexes = [
            models.Index(fields=["transfer", "approval_stage"]),
        ]

    def __str__(self) -> str:
        return f"{self.transfer.transfer_code} | {self.approval_stage} -> {self.action}"


class Notification(models.Model):
    """Rich operational notification containing all 13 required manager decision fields."""

    DELIVERY_STATUS = [
        ("PENDING", "Pending"),
        ("DELIVERED_IN_APP", "Delivered In-App"),
        ("PUSH_SENT", "In-App + FCM Push Sent"),
        ("RETRYING", "Retrying Push Delivery"),
        ("FAILED", "Delivery Failed"),
    ]

    title = models.CharField(max_length=220)
    trigger_type = models.CharField(
        max_length=36,
        choices=NotificationTriggerChoices.choices,
        db_index=True,
    )
    recipient = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="notifications",
    )
    recipient_role = models.CharField(max_length=32, blank=True)
    event_name = models.CharField(max_length=180, default="General Operations")
    source_depot = models.CharField(max_length=120, default="N/A")
    destination_depot_or_route = models.CharField(max_length=180, default="N/A")
    predicted_passenger_demand = models.IntegerField(default=0)
    existing_bus_count = models.IntegerField(default=0)
    required_bus_count = models.IntegerField(default=0)
    recommended_transfer_count = models.IntegerField(default=0)
    estimated_transfer_time_mins = models.IntegerField(default=0)
    priority_level = models.CharField(
        max_length=16,
        choices=PriorityChoices.choices,
        default=PriorityChoices.HIGH,
    )
    reason = models.TextField()
    approval_status = models.CharField(max_length=40, default="PENDING_APPROVAL")
    transfer = models.ForeignKey(
        BusTransfer,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="notifications",
    )
    recommendation = models.ForeignKey(
        AllocationRecommendation,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="notifications",
    )
    dedup_key = models.CharField(max_length=180, db_index=True)
    is_read = models.BooleanField(default=False, db_index=True)
    read_at = models.DateTimeField(null=True, blank=True)
    delivery_status = models.CharField(
        max_length=24,
        choices=DELIVERY_STATUS,
        default="DELIVERED_IN_APP",
        db_index=True,
    )
    retry_count = models.IntegerField(default=0)
    max_retries = models.IntegerField(default=3)
    is_simulation = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["recipient", "is_read", "is_simulation"]),
            models.Index(fields=["recipient", "dedup_key"]),
        ]

    def __str__(self) -> str:
        return f"[{self.priority_level}] {self.title} -> {self.recipient.username}"


class NotificationDeliveryAttempt(models.Model):
    """Per-channel delivery attempt log (Django In-App REST + Firebase Cloud Messaging Push)."""

    CHANNELS = [
        ("IN_APP", "In-App REST Notification"),
        ("FCM_PUSH", "Firebase Cloud Messaging Push"),
    ]
    STATUSES = [
        ("SUCCESS", "Success"),
        ("FAILED", "Failed"),
        ("SKIPPED_UNCONFIGURED", "Skipped (FCM Not Configured / No Device Token)"),
    ]

    notification = models.ForeignKey(
        Notification,
        on_delete=models.CASCADE,
        related_name="delivery_attempts",
    )
    channel = models.CharField(max_length=16, choices=CHANNELS)
    attempt_number = models.IntegerField(default=1)
    status = models.CharField(max_length=28, choices=STATUSES)
    provider_message_id = models.CharField(max_length=160, blank=True)
    error_message = models.TextField(blank=True)
    attempted_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["attempted_at"]

    def __str__(self) -> str:
        return f"Notif#{self.notification_id} {self.channel} #{self.attempt_number}: {self.status}"


class AllocationHistory(models.Model):
    """Immutable movement ledger tracking every bus's allocation, dispatch, arrival, return, or reallocation."""

    ACTIONS = [
        ("PROPOSED", "Allocation Proposed"),
        ("APPROVED", "Transfer Approved"),
        ("DISPATCHED", "Dispatched from Source Depot"),
        ("IN_TRANSIT", "In Transit"),
        ("ARRIVED", "Arrived at Destination Depot"),
        ("ACTIVATED", "Activated on High-Demand Route"),
        ("REALLOCATION_REQUESTED", "Reallocation Requested"),
        ("RETURNED", "Returned to Original Depot"),
        ("REALLOCATED", "Reallocated to Secondary High-Demand Route"),
        ("REJECTED", "Rejected"),
        ("CANCELLED", "Cancelled"),
    ]

    transfer = models.ForeignKey(
        BusTransfer,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="history_entries",
    )
    bus = models.ForeignKey(
        Bus,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="allocation_history",
    )
    action_type = models.CharField(max_length=32, choices=ACTIONS, db_index=True)
    from_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="history_departures",
    )
    to_depot = models.ForeignKey(
        Depot,
        on_delete=models.PROTECT,
        related_name="history_arrivals",
    )
    from_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="history_route_departures",
    )
    to_route = models.ForeignKey(
        Route,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="history_route_arrivals",
    )
    buses_count = models.IntegerField(default=1)
    notes = models.TextField(blank=True)
    actor = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="allocation_actions",
    )
    is_simulation = models.BooleanField(default=False, db_index=True)
    recorded_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ["-recorded_at"]
        indexes = [
            models.Index(fields=["is_simulation", "-recorded_at"]),
            models.Index(fields=["bus", "-recorded_at"]),
        ]

    def __str__(self) -> str:
        return (
            f"{self.action_type}: {self.from_depot.name} -> {self.to_depot.name} "
            f"({self.buses_count} buses)"
        )


class AuditLog(models.Model):
    """Tamper-evident audit log for every manager approval, rejection, modification, transfer, and config update."""

    actor = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="audit_logs",
    )
    actor_username = models.CharField(max_length=120, default="system")
    actor_role = models.CharField(max_length=40, default="SYSTEM")
    action = models.CharField(max_length=80, db_index=True)
    entity_type = models.CharField(max_length=80, db_index=True)
    entity_id = models.CharField(max_length=64)
    before_state_json = models.JSONField(default=dict, blank=True)
    after_state_json = models.JSONField(default=dict, blank=True)
    description = models.TextField()
    ip_address = models.CharField(max_length=64, blank=True)
    is_simulation = models.BooleanField(default=False, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["entity_type", "entity_id"]),
            models.Index(fields=["action", "-created_at"]),
        ]

    def __str__(self) -> str:
        return f"[{self.created_at:%Y-%m-%d %H:%M}] {self.actor_username} -> {self.action} ({self.entity_type}#{self.entity_id})"


class SystemOptimizationSetting(models.Model):
    """Runtime AI & optimization configuration managed by Super Admin."""

    singleton_key = models.CharField(max_length=32, unique=True, default="ACTIVE")
    bus_default_capacity = models.IntegerField(default=50)
    min_route_service_buses = models.IntegerField(default=1)
    fuel_cost_per_km_inr = models.FloatField(default=42.0)
    driver_cost_per_hour_inr = models.FloatField(default=260.0)
    monitoring_interval_mins = models.IntegerField(default=15)
    demand_drop_threshold_pct = models.FloatField(default=20.0)
    min_assignment_duration_mins = models.IntegerField(default=90)
    transfer_cooldown_mins = models.IntegerField(default=60)
    regional_approval_bus_threshold = models.IntegerField(default=10)
    auto_notify_managers = models.BooleanField(default=True)
    enable_fcm_push = models.BooleanField(default=False)
    updated_by = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
    )
    updated_at = models.DateTimeField(auto_now=True)

    @classmethod
    def get_active(cls) -> "SystemOptimizationSetting":
        obj, _ = cls.objects.get_or_create(singleton_key="ACTIVE")
        return obj

    def __str__(self) -> str:
        return (
            f"Optimization Settings (Cap={self.bus_default_capacity}, "
            f"Drop={self.demand_drop_threshold_pct}%, Cooldown={self.transfer_cooldown_mins}m)"
        )


class WorkbookEvent(models.Model):
    """Immutable source row and linked synthetic evidence, scoped to a workbook."""
    dataset = models.CharField(max_length=64, db_index=True)
    source_id = models.CharField(max_length=128)
    series = models.CharField(max_length=64, db_index=True)
    evidence = models.JSONField()
    imported_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(
            fields=["dataset", "source_id"], name="unique_workbook_event")]


class EventReview(models.Model):
    """Append-only occurrence decisions. Dates refer to the verified scope only."""
    series = models.CharField(max_length=64)
    year = models.PositiveSmallIntegerField()
    revision = models.PositiveIntegerField()
    verification = models.CharField(max_length=32)
    start = models.DateField(null=True)
    end = models.DateField(null=True)
    source = models.CharField(max_length=300)
    url = models.URLField(max_length=1000)
    reviewer = models.CharField(max_length=150)
    checked = models.DateTimeField(auto_now_add=True)
    dataset = models.CharField(max_length=64)

    class Meta:
        constraints = [models.UniqueConstraint(
            fields=["series", "year", "revision"], name="unique_event_review")]


class ManagedCalendarEvent(models.Model):
    """Admin-managed calendar event with soft-archiving and revision history."""

    VERIFICATION_CHOICES = [
        ("CONFIRMED", "Confirmed"),
        ("TENTATIVE", "Tentative"),
        ("UNCONFIRMED", "Unconfirmed"),
        ("AWAITING_ANNOUNCEMENT", "Awaiting Announcement"),
    ]

    series = models.CharField(max_length=64, db_index=True, blank=True)
    name = models.CharField(max_length=200, db_index=True)
    event_type = models.CharField(max_length=80, default="Festival")
    location_name = models.CharField(max_length=200)
    district = models.CharField(max_length=120, blank=True)
    start_date = models.DateField(null=True, blank=True, db_index=True)
    end_date = models.DateField(null=True, blank=True, db_index=True)
    depots_json = models.JSONField(default=list, blank=True)
    routes_json = models.JSONField(default=list, blank=True)
    estimated_attendance = models.IntegerField(null=True, blank=True)
    verification_status = models.CharField(
        max_length=32,
        choices=VERIFICATION_CHOICES,
        default="UNCONFIRMED",
        db_index=True,
    )
    information_source = models.CharField(max_length=300, blank=True)
    source_url = models.URLField(max_length=1000, blank=True)
    last_verified_at = models.DateTimeField(null=True, blank=True)
    provenance = models.CharField(max_length=40, default="ESTIMATED_DATA")
    previous_dates_json = models.JSONField(default=list, blank=True)
    notes = models.TextField(blank=True)
    is_archived = models.BooleanField(default=False, db_index=True)
    archived_at = models.DateTimeField(null=True, blank=True)
    is_manual = models.BooleanField(default=True)
    created_by = models.CharField(max_length=150, default="admin")
    modified_by = models.CharField(max_length=150, default="admin")
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["start_date", "name"]
        indexes = [
            models.Index(fields=["is_archived", "verification_status"]),
            models.Index(fields=["start_date", "end_date"]),
        ]

    def __str__(self) -> str:
        return f"{self.name} ({self.verification_status})"


class EventFeedSyncLog(models.Model):
    """Audit and freshness record for external official event feed refresh attempts."""

    CONNECTION_STATES = [
        ("CONNECTED", "Connected"),
        ("UPDATING", "Updating"),
        ("DISCONNECTED", "Disconnected"),
        ("DATA_UNAVAILABLE", "Data unavailable"),
        ("STALE_DATA", "Stale data"),
        ("SIMULATION_MODE", "Simulation mode"),
    ]

    trigger_type = models.CharField(max_length=32, default="MANUAL")
    source_name = models.CharField(max_length=200, default="External Official Event Feed")
    source_url = models.URLField(max_length=1000, blank=True)
    is_external_configured = models.BooleanField(default=False)
    connection_status = models.CharField(
        max_length=32,
        choices=CONNECTION_STATES,
        default="DATA_UNAVAILABLE",
        db_index=True,
    )
    events_checked_count = models.IntegerField(default=0)
    events_updated_count = models.IntegerField(default=0)
    status_message = models.TextField(blank=True)
    error_detail = models.TextField(blank=True)
    checked_at = models.DateTimeField(auto_now_add=True, db_index=True)
    last_successful_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["-checked_at"]

    def __str__(self) -> str:
        return f"{self.source_name}: {self.connection_status} ({self.checked_at:%Y-%m-%d %H:%M})"


class AnnualCalendarImport(models.Model):
    """Audit record for an imported Harohalli/Ramanagara annual event calendar workbook."""

    file_name = models.CharField(max_length=255)
    file_sha256 = models.CharField(max_length=64, unique=True)
    worksheets_json = models.JSONField(default=list, blank=True)
    monthly_entries_count = models.IntegerField(default=0)
    extracted_events_count = models.IntegerField(default=0)
    unique_events_count = models.IntegerField(default=0)
    duplicates_resolved_count = models.IntegerField(default=0)
    discrepancies_json = models.JSONField(default=list, blank=True)
    imported_by = models.CharField(max_length=150, default="system")
    imported_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-imported_at"]

    def __str__(self) -> str:
        return f"{self.file_name} ({self.unique_events_count} unique / {self.extracted_events_count} extracted)"


class CanonicalCalendarEvent(models.Model):
    """Normalized shared event identity extracted from annual calendar workbooks."""

    CALENDAR_TYPES = [
        ("FIXED_DATE", "Fixed-Date Observance"),
        ("LUNAR", "Lunar Calendar-Based"),
        ("CHANGING_DATE", "Changing-Date / Seasonal"),
        ("UNKNOWN", "Unknown"),
    ]

    VERIFICATION_STATUSES = [
        ("CONFIRMED", "Confirmed"),
        ("ESTIMATED", "Estimated"),
        ("AWAITING_ANNOUNCEMENT", "Awaiting Announcement"),
        ("CANCELLED", "Cancelled"),
    ]

    slug = models.CharField(max_length=160, unique=True, db_index=True)
    canonical_name = models.CharField(max_length=220, db_index=True)
    aliases_json = models.JSONField(default=list, blank=True)
    category = models.CharField(max_length=80, default="Regional Celebration")
    calendar_type = models.CharField(
        max_length=24, choices=CALENDAR_TYPES, default="UNKNOWN"
    )
    depots_json = models.JSONField(default=list, blank=True)
    is_shared_depot = models.BooleanField(default=False, db_index=True)
    location_name = models.CharField(max_length=220, blank=True)
    years_observed_json = models.JSONField(default=list, blank=True)
    months_observed_json = models.JSONField(default=list, blank=True)
    is_recurring = models.BooleanField(default=False, db_index=True)
    same_month_recurrence = models.BooleanField(default=False)
    recurrence_pattern = models.CharField(max_length=160, blank=True)
    linked_event_master_series = models.CharField(max_length=64, blank=True, db_index=True)
    linked_event_master_name = models.CharField(max_length=220, blank=True)
    target_year = models.PositiveSmallIntegerField(default=2027, db_index=True)
    verification_status = models.CharField(
        max_length=32,
        choices=VERIFICATION_STATUSES,
        default="AWAITING_ANNOUNCEMENT",
        db_index=True,
    )
    confirmed_start_date = models.DateField(null=True, blank=True, db_index=True)
    confirmed_end_date = models.DateField(null=True, blank=True)
    estimated_start_date = models.DateField(null=True, blank=True, db_index=True)
    estimated_end_date = models.DateField(null=True, blank=True)
    estimated_period_label = models.CharField(max_length=120, blank=True)
    estimation_methodology = models.TextField(blank=True)
    date_uncertainty = models.CharField(max_length=260, blank=True)
    estimation_limitations = models.TextField(blank=True)
    verification_source = models.CharField(max_length=300, blank=True)
    verification_url = models.URLField(max_length=1000, blank=True)
    verification_notes = models.TextField(blank=True)
    last_verified_at = models.DateTimeField(null=True, blank=True)
    previous_dates_json = models.JSONField(default=list, blank=True)
    verification_history_json = models.JSONField(default=list, blank=True)
    is_archived = models.BooleanField(default=False, db_index=True)
    archived_at = models.DateTimeField(null=True, blank=True)
    provenance = models.CharField(max_length=40, default="ESTIMATED_DATA")
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["canonical_name"]
        indexes = [
            models.Index(fields=["is_archived", "verification_status"]),
            models.Index(fields=["is_recurring", "is_shared_depot"]),
        ]

    def __str__(self) -> str:
        return f"{self.canonical_name} [{self.verification_status}] ({','.join(self.depots_json or [])})"


class HistoricalCalendarOccurrence(models.Model):
    """Immutable historical occurrence extracted from a monthly cell in an annual calendar workbook."""

    calendar_import = models.ForeignKey(
        AnnualCalendarImport,
        on_delete=models.CASCADE,
        related_name="occurrences",
    )
    canonical_event = models.ForeignKey(
        CanonicalCalendarEvent,
        on_delete=models.CASCADE,
        related_name="occurrences",
    )
    depot_code = models.CharField(max_length=8, db_index=True)
    depot_name = models.CharField(max_length=80)
    worksheet_name = models.CharField(max_length=80)
    row_number = models.PositiveIntegerField()
    historical_year = models.PositiveSmallIntegerField(db_index=True)
    historical_month = models.PositiveSmallIntegerField(db_index=True)
    raw_month_cell = models.CharField(max_length=120)
    raw_event_cell = models.TextField()
    raw_event_token = models.CharField(max_length=220)
    date_discrepancy = models.BooleanField(default=False, db_index=True)
    discrepancy_note = models.TextField(blank=True)
    provenance = models.CharField(max_length=40, default="HISTORICAL_DATA")

    class Meta:
        ordering = ["historical_year", "historical_month", "worksheet_name", "row_number"]
        constraints = [
            models.UniqueConstraint(
                fields=["canonical_event", "worksheet_name", "row_number", "raw_event_token"],
                name="unique_historical_calendar_occurrence",
            )
        ]

    def __str__(self) -> str:
        return f"{self.canonical_event.canonical_name} ({self.worksheet_name} R{self.row_number} {self.historical_year}-{self.historical_month:02d})"
