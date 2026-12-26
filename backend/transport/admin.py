"""Django Admin registrations for Smart Transport AI models."""

from django.contrib import admin

from .models import (
    AllocationHistory,
    AllocationRecommendation,
    AuditLog,
    Bus,
    BusSchedule,
    BusTransfer,
    CrowdObservation,
    DatasetImportLog,
    DemandPrediction,
    Depot,
    DepotDistance,
    DepotFleet,
    Driver,
    Event,
    FleetAvailability,
    LiveBusOccupancy,
    ModelTrainingHistory,
    Notification,
    NotificationDeliveryAttempt,
    PassengerDemand,
    PassengerRecord,
    Route,
    SystemOptimizationSetting,
    TransferApproval,
    TransportOperator,
    UserProfile,
)

admin.site.register(TransportOperator)
admin.site.register(Depot)
admin.site.register(DepotDistance)
admin.site.register(UserProfile)
admin.site.register(Route)
admin.site.register(Bus)
admin.site.register(Driver)
admin.site.register(BusSchedule)
admin.site.register(DatasetImportLog)
admin.site.register(PassengerDemand)
admin.site.register(ModelTrainingHistory)
admin.site.register(Event)
admin.site.register(DemandPrediction)
admin.site.register(CrowdObservation)
admin.site.register(FleetAvailability)
admin.site.register(AllocationRecommendation)
admin.site.register(BusTransfer)
admin.site.register(TransferApproval)
admin.site.register(Notification)
admin.site.register(NotificationDeliveryAttempt)
admin.site.register(AllocationHistory)
admin.site.register(AuditLog)
admin.site.register(SystemOptimizationSetting)
admin.site.register(PassengerRecord)
admin.site.register(DepotFleet)
admin.site.register(LiveBusOccupancy)
