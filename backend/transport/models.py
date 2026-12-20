"""Database models for Smart Transport AI."""

from django.db import models


class DepotChoices(models.TextChoices):
    RAMANAGARA = "Ramanagara", "Ramanagara"
    HAROHALLI = "Harohalli", "Harohalli"


class OccupancyStatusChoices(models.TextChoices):
    NORMAL = "Normal", "Normal"
    HIGH = "High", "High"
    OVERLOADED = "Overloaded", "Overloaded"


class PassengerRecord(models.Model):
    """Monthly route-level passenger ridership record per depot."""

    depot = models.CharField(
        max_length=50,
        choices=DepotChoices.choices,
        db_index=True,
    )
    month = models.CharField(max_length=20, db_index=True)
    year = models.IntegerField(db_index=True)
    month_no = models.IntegerField(db_index=True)
    si_no = models.IntegerField()
    scch_no = models.CharField(max_length=30)
    origin = models.CharField(max_length=120)
    destination = models.CharField(max_length=120)
    route = models.CharField(max_length=255, db_index=True)
    service_type = models.CharField(max_length=50, db_index=True)
    inter_intra = models.CharField(max_length=50)
    shakthi = models.IntegerField()
    non_shakthi = models.IntegerField()
    total = models.IntegerField()
    route_group = models.CharField(max_length=120, blank=True)
    festivals_events = models.TextField(blank=True)
    data_type = models.CharField(max_length=30, default="Actual")

    class Meta:
        ordering = ["year", "month_no", "depot", "si_no"]
        indexes = [
            models.Index(fields=["depot", "year", "month_no"]),
            models.Index(fields=["depot", "service_type"]),
        ]

    def __str__(self) -> str:
        return f"{self.depot} | {self.month} | {self.scch_no} ({self.route}) - {self.total}"


class DepotFleet(models.Model):
    """Depot-level bus fleet status breakdown."""

    depot = models.CharField(
        max_length=50,
        unique=True,
        choices=DepotChoices.choices,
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
    """Simulated real-time bus crowd and occupancy status."""

    bus_number = models.CharField(max_length=40, unique=True)
    depot = models.CharField(
        max_length=50,
        choices=DepotChoices.choices,
        db_index=True,
    )
    scch_no = models.CharField(max_length=30)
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
        return f"{self.bus_number} ({self.depot} - {self.route}): {self.current_passengers}/{self.capacity} [{self.status}]"
