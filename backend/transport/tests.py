"""Tests for Smart Transport AI models and data ingestion."""

from io import StringIO

from django.core.management import call_command
from django.test import TestCase

from .models import DepotChoices, DepotFleet, LiveBusOccupancy, PassengerRecord


class DataIngestionTests(TestCase):
    def test_load_depot_data_command(self):
        out = StringIO()
        call_command("load_depot_data", stdout=out)

        self.assertEqual(PassengerRecord.objects.count(), 2607)
        self.assertEqual(
            PassengerRecord.objects.filter(depot=DepotChoices.RAMANAGARA).count(),
            1672,
        )
        self.assertEqual(
            PassengerRecord.objects.filter(depot=DepotChoices.HAROHALLI).count(),
            935,
        )
        self.assertEqual(DepotFleet.objects.count(), 2)
        self.assertEqual(LiveBusOccupancy.objects.count(), 24)
        self.assertTrue(
            LiveBusOccupancy.objects.filter(status="Overloaded").exists()
        )
        self.assertTrue(
            LiveBusOccupancy.objects.filter(status="High").exists()
        )
        self.assertTrue(
            LiveBusOccupancy.objects.filter(status="Normal").exists()
        )
