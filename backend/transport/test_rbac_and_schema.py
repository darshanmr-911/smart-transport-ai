"""Unit tests for normalized schema, network seeding, JWT authentication, and RBAC enforcement."""

from io import StringIO

from django.contrib.auth.models import User
from django.core.management import call_command
from django.db import IntegrityError
from django.test import TestCase
from rest_framework.test import APIClient

from .models import (
    AuditLog,
    Bus,
    BusSchedule,
    BusTransfer,
    Depot,
    DepotDistance,
    Driver,
    Event,
    PassengerDemand,
    Route,
    TransportOperator,
    UserProfile,
    UserRoleChoices,
)
from .permissions import can_user_approve_transfer_stage


class NormalizedSchemaAndRBACTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())
        call_command("seed_transport_network", stdout=StringIO())

    def setUp(self):
        self.client = APIClient()

    def _login(self, username: str, password: str = "Transport@2026") -> str:
        res = self.client.post(
            "/api/auth/login/",
            {"username": username, "password": password},
            format="json",
        )
        self.assertEqual(res.status_code, 200, res.content)
        return res.json()["access"]

    def test_seeded_normalized_network_and_provenance(self):
        self.assertEqual(TransportOperator.objects.count(), 2)
        self.assertGreaterEqual(Depot.objects.count(), 10)
        self.assertGreaterEqual(DepotDistance.objects.count(), 90)
        # 143 dataset routes + 16 regional/metro routes = 159 routes
        self.assertGreaterEqual(Route.objects.count(), 155)
        self.assertGreater(Bus.objects.filter(is_simulation=False).count(), 400)
        self.assertGreater(Driver.objects.count(), 400)
        self.assertGreater(BusSchedule.objects.count(), 20)
        self.assertGreaterEqual(Event.objects.count(), 2)
        self.assertEqual(PassengerDemand.objects.filter(is_simulation=False).count(), 2607)

        # Verify actual vs synthetic provenance distinction is preserved
        actual_count = PassengerDemand.objects.filter(provenance="ACTUAL_HISTORICAL").count()
        synth_count = PassengerDemand.objects.filter(provenance="SYNTHETIC_DATASET").count()
        self.assertEqual(actual_count, 88 + 55)  # Oct-2026 Ramanagara (88) + Aug-2026 Harohalli (55)
        self.assertEqual(actual_count + synth_count, 2607)

    def test_unassigned_users_and_drivers_cannot_modify_fleet(self):
        for user in (User.objects.create_user("unassigned"), User.objects.get(username="driver_ravi")):
            self.client.force_authenticate(user)
            self.assertEqual(self.client.patch("/api/fleet/Ramanagara/", {}, format="json").status_code, 403)
            self.assertEqual(self.client.post("/api/occupancy/simulate/", {}, format="json").status_code, 403)
        other = BusSchedule.objects.exclude(driver__user=user).first()
        self.assertIsNotNone(other)
        response = self.client.post("/api/v2/driver/assignments/", {
            "schedule_id": other.pk, "trip_status": "COMPLETED",
        }, format="json")
        self.assertEqual(response.status_code, 404)

    def test_unique_constraints_prevent_duplicates(self):
        rmn = Depot.objects.get(code="RMN")
        hrh = Depot.objects.get(code="HRH")
        with self.assertRaises(IntegrityError):
            DepotDistance.objects.create(
                source_depot=rmn,
                destination_depot=hrh,
                distance_km=26.0,
                estimated_travel_mins=38,
            )

    def test_jwt_login_refresh_and_profile(self):
        # Invalid login rejected with 401
        bad = self.client.post(
            "/api/auth/login/",
            {"username": "superadmin", "password": "wrong-password"},
            format="json",
        )
        self.assertEqual(bad.status_code, 401)

        # Unauthenticated /api/auth/me/ rejected
        unauth = self.client.get("/api/auth/me/")
        self.assertEqual(unauth.status_code, 401)

        # Valid login + token refresh + profile check
        login_res = self.client.post(
            "/api/auth/login/",
            {
                "username": "harohalli_mgr",
                "password": "Transport@2026",
                "fcm_device_token": "demo-fcm-token-123",
            },
            format="json",
        )
        self.assertEqual(login_res.status_code, 200)
        body = login_res.json()
        self.assertIn("access", body)
        self.assertIn("refresh", body)
        self.assertEqual(body["user"]["role"], UserRoleChoices.DEPOT_MANAGER)
        self.assertEqual(body["user"]["assigned_depot_name"], "Harohalli")
        self.assertTrue(body["user"]["has_fcm_token"])

        refresh_res = self.client.post(
            "/api/auth/refresh/",
            {"refresh": body["refresh"]},
            format="json",
        )
        self.assertEqual(refresh_res.status_code, 200)
        self.assertIn("access", refresh_res.json())

        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {body['access']}")
        me_res = self.client.get("/api/auth/me/")
        self.assertEqual(me_res.status_code, 200)
        self.assertEqual(me_res.json()["username"], "harohalli_mgr")

    def test_rbac_user_management_blocks_non_super_admin(self):
        # Depot Manager cannot list or create users (403 Forbidden)
        mgr_token = self._login("ramanagara_mgr")
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {mgr_token}")
        self.assertEqual(self.client.get("/api/users/").status_code, 403)
        self.assertEqual(
            self.client.post(
                "/api/users/",
                {"username": "rogue", "role": "SUPER_ADMIN"},
                format="json",
            ).status_code,
            403,
        )

        # Driver cannot list users (403 Forbidden)
        drv_token = self._login("driver_ravi")
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {drv_token}")
        self.assertEqual(self.client.get("/api/users/").status_code, 403)

        # Super Admin can list, create, and update users + AuditLog is written
        admin_token = self._login("superadmin")
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {admin_token}")
        list_res = self.client.get("/api/users/")
        self.assertEqual(list_res.status_code, 200)
        self.assertGreaterEqual(list_res.json()["count"], 9)

        hrh = Depot.objects.get(code="HRH")
        create_res = self.client.post(
            "/api/users/",
            {
                "username": "new_depot_mgr",
                "full_name": "Deepa Hegde",
                "role": UserRoleChoices.DEPOT_MANAGER,
                "assigned_depot_id": hrh.id,
                "phone": "+919900112233",
            },
            format="json",
        )
        self.assertEqual(create_res.status_code, 201)
        self.assertTrue(AuditLog.objects.filter(action="USER_CREATED").exists())

    def test_depot_and_regional_transfer_approval_authorization_matrix(self):
        kkp = Depot.objects.get(code="KKP")
        mys = Depot.objects.get(code="MYS")
        transfer = BusTransfer.objects.create(
            transfer_code="TRF-TEST-001",
            source_depot=kkp,
            destination_depot=mys,
            buses_count=10,
            requires_regional_approval=True,
            reason="Dasara surge reinforcement test",
        )

        kkp_mgr = User.objects.get(username="kanakapura_mgr")
        mys_mgr = User.objects.get(username="mysuru_mgr")
        hrh_mgr = User.objects.get(username="harohalli_mgr")
        reg_mgr = User.objects.get(username="regional_mgr")
        driver = User.objects.get(username="driver_kiran")

        # Driver blocked everywhere
        self.assertFalse(can_user_approve_transfer_stage(driver, transfer, "SOURCE_DEPOT")[0])

        # Harohalli manager cannot approve Kanakapura -> Mysuru transfer
        self.assertFalse(can_user_approve_transfer_stage(hrh_mgr, transfer, "SOURCE_DEPOT")[0])
        self.assertFalse(can_user_approve_transfer_stage(hrh_mgr, transfer, "DESTINATION_DEPOT")[0])

        # Kanakapura manager can approve SOURCE_DEPOT but NOT DESTINATION_DEPOT or REGIONAL
        self.assertTrue(can_user_approve_transfer_stage(kkp_mgr, transfer, "SOURCE_DEPOT")[0])
        self.assertFalse(can_user_approve_transfer_stage(kkp_mgr, transfer, "DESTINATION_DEPOT")[0])
        self.assertFalse(can_user_approve_transfer_stage(kkp_mgr, transfer, "REGIONAL_AUTHORIZATION")[0])

        # Mysuru manager can approve DESTINATION_DEPOT
        self.assertTrue(can_user_approve_transfer_stage(mys_mgr, transfer, "DESTINATION_DEPOT")[0])

        # Regional manager can approve REGIONAL_AUTHORIZATION
        self.assertTrue(can_user_approve_transfer_stage(reg_mgr, transfer, "REGIONAL_AUTHORIZATION")[0])

    def test_openapi_schema_endpoint(self):
        res = self.client.get("/api/schema/")
        self.assertEqual(res.status_code, 200)
