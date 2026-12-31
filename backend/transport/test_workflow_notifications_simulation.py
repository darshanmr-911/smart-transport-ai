"""End-to-end integration tests for Manager Approvals, Notifications, Retries, Crowd Surges, Celery Tasks, and Simulation."""

from io import StringIO
from unittest.mock import MagicMock, patch

from django.contrib.auth.models import User
from django.core.management import call_command
from django.test import TestCase, override_settings
from rest_framework.test import APIClient

from .models import (
    AuditLog,
    Bus,
    BusTransfer,
    Depot,
    Event,
    Notification,
    TransferLifecycleChoices,
)
from .notification_service import dispatch_operational_notification
from .tasks import monitor_demand_and_reallocate_task, retry_pending_notifications_task


class WorkflowNotificationsAndSimulationTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        call_command("load_depot_data", stdout=StringIO())
        call_command("seed_transport_network", stdout=StringIO())

    def setUp(self):
        self.client = APIClient()

    def _auth(self, username: str) -> dict:
        res = self.client.post(
            "/api/auth/login/",
            {"username": username, "password": "Transport@2026"},
            format="json",
        )
        self.assertEqual(res.status_code, 200, res.content)
        return {"HTTP_AUTHORIZATION": f"Bearer {res.json()['access']}"}

    def test_complete_lifecycle_crowd_surge_to_approval_dispatch_arrival_event_completion_and_return(self):
        mys = Depot.objects.get(code="MYS")
        dasara = Event.objects.filter(name__icontains="Dasara").first()

        # 1. Mysuru Manager reports sudden Dasara crowd surge (2,750 pax vs 40 buses -> shortage 15)
        mys_headers = self._auth("mysuru_mgr")
        surge_res = self.client.post(
            "/api/v2/crowd/",
            {
                "depot_id": mys.id,
                "event_id": dasara.id,
                "location_name": "Mysuru Dasara Terminal",
                "observed_crowd_count": 2750,
                "existing_buses": 40,
                "bus_capacity": 50,
                "source": "MANUAL_MANAGER",
                "auto_recommend_transfers": True,
            },
            format="json",
            **mys_headers,
        )
        self.assertEqual(surge_res.status_code, 201, surge_res.content)
        body = surge_res.json()
        self.assertEqual(body["shortage_buses"], 15)
        self.assertGreater(len(body["created_transfers"]), 0)

        trf_id = body["created_transfers"][0]["id"]
        trf = BusTransfer.objects.get(id=trf_id)
        src_code = trf.source_depot.code

        # 2. Verify Notification has all 13 required fields and unread count > 0
        admin_headers = self._auth("superadmin")
        notif_res = self.client.get("/api/v2/notifications/", **admin_headers)
        self.assertEqual(notif_res.status_code, 200)
        self.assertGreater(notif_res.json()["unread_count"], 0)
        n0 = notif_res.json()["notifications"][0]
        required_13_fields = [
            "title",
            "event_name",
            "source_depot",
            "destination_depot_or_route",
            "predicted_passenger_demand",
            "existing_bus_count",
            "required_bus_count",
            "recommended_transfer_count",
            "estimated_transfer_time_mins",
            "priority_level",
            "reason",
            "timestamp",
            "approval_status",
        ]
        for f in required_13_fields:
            self.assertIn(f, n0)

        # 3. Unauthorized Driver cannot approve transfer (403)
        drv_headers = self._auth("driver_kiran")
        denied = self.client.post(
            f"/api/v2/transfers/{trf_id}/action/",
            {"action": "APPROVE"},
            format="json",
            **drv_headers,
        )
        self.assertEqual(denied.status_code, 403)

        # 4. Multi-stage approval: Source Depot / Destination Depot / Regional Manager
        reg_headers = self._auth("regional_mgr")
        app_res = self.client.post(
            f"/api/v2/transfers/{trf_id}/action/",
            {
                "action": "APPROVE",
                "approve_all_stages": True,
                "comments": "Authorized Dasara corridor reinforcement.",
            },
            format="json",
            **reg_headers,
        )
        self.assertEqual(app_res.status_code, 200, app_res.content)
        self.assertEqual(app_res.json()["transfer"]["lifecycle_status"], TransferLifecycleChoices.APPROVED)

        # 5. Dispatch -> In Transit (with 12-min traffic delay) -> Arrive -> Activate
        for step, extra in [
            ("DISPATCH", {}),
            ("IN_TRANSIT", {"delay_mins": 12}),
            ("ARRIVE", {}),
            ("ACTIVATE", {}),
        ]:
            step_res = self.client.post(
                f"/api/v2/transfers/{trf_id}/action/",
                {"action": step, **extra},
                format="json",
                **reg_headers,
            )
            self.assertEqual(step_res.status_code, 200, step_res.content)

        trf.refresh_from_db()
        self.assertEqual(trf.lifecycle_status, TransferLifecycleChoices.ACTIVE)
        self.assertEqual(trf.delay_mins, 12)
        # Verify physical buses moved current_depot to Mysuru while preserving original_depot
        moved_bus = trf.assigned_buses.first()
        self.assertEqual(moved_bus.current_depot_id, mys.id)
        self.assertEqual(moved_bus.original_depot.code, src_code)

        # 6. Mark Event COMPLETED -> automatically generates Return-to-Origin / Reallocation transfer!
        comp_res = self.client.patch(
            f"/api/v2/events/{dasara.id}/",
            {"status": "COMPLETED", "current_crowd_estimate": 500},
            format="json",
            **reg_headers,
        )
        self.assertEqual(comp_res.status_code, 200, comp_res.content)
        realloc_info = comp_res.json()["post_event_reallocation"]
        self.assertGreater(realloc_info["recommendations_count"], 0)
        followup_id = realloc_info["decisions"][0]["followup_transfer_id"]

        # Approve and complete return transfer
        for step_payload in [
            {"action": "APPROVE", "approve_all_stages": True},
            {"action": "DISPATCH"},
            {"action": "ARRIVE"},
            {"action": "ACTIVATE"},
        ]:
            r_step = self.client.post(
                f"/api/v2/transfers/{followup_id}/action/",
                step_payload,
                format="json",
                **reg_headers,
            )
            self.assertEqual(r_step.status_code, 200, r_step.content)

        followup = BusTransfer.objects.get(id=followup_id)
        self.assertEqual(followup.lifecycle_status, TransferLifecycleChoices.RETURNED)
        moved_bus.refresh_from_db()
        self.assertEqual(moved_bus.current_depot.code, src_code)

    def test_manager_rejection_automatically_generates_alternative_allocation_plan(self):
        admin_headers = self._auth("superadmin")
        mys = Depot.objects.get(code="MYS")

        opt_res = self.client.post(
            "/api/v2/allocations/optimize/",
            {
                "materialize": True,
                "demands": [
                    {
                        "depot_id": mys.id,
                        "predicted_passengers": 2300,
                        "existing_buses": 40,
                        "bus_capacity": 50,
                        "priority": "CRITICAL",
                        "destination_label": "Mysuru Bus Stand",
                    }
                ],
            },
            format="json",
            **admin_headers,
        )
        self.assertEqual(opt_res.status_code, 200, opt_res.content)
        first_trf = opt_res.json()["created_transfers"][0]
        rejected_source_name = first_trf["source_depot_name"]

        # Reject transfer -> engine must release buses and create an alternative plan from a different depot!
        rej_res = self.client.post(
            f"/api/v2/transfers/{first_trf['id']}/action/",
            {"action": "REJECT", "comments": "Local depot breakdown reserve required."},
            format="json",
            **admin_headers,
        )
        self.assertEqual(rej_res.status_code, 200, rej_res.content)
        self.assertEqual(rej_res.json()["transfer"]["lifecycle_status"], TransferLifecycleChoices.REJECTED)
        alts = rej_res.json()["alternative_transfers_generated"]
        self.assertGreater(len(alts), 0)
        self.assertTrue(all(a["source_depot_name"] != rejected_source_name for a in alts))
        self.assertTrue(AuditLog.objects.filter(action="TRANSFER_REJECTED").exists())

    @override_settings(FCM_ENABLED=True, FCM_PROJECT_ID="test-project")
    @patch("transport.notification_service.google.auth.default", return_value=(MagicMock(), "test-project"))
    def test_notification_deduplication_fcm_failure_and_retry_plus_celery_tasks(self, credentials):
        user = User.objects.get(username="harohalli_mgr")
        user.profile.fcm_device_token = "device-tok-xyz"
        user.profile.save()

        # Simulate FCM 503 failure first
        fail_resp = MagicMock(status_code=503, text="FCM Unavailable", content=b"err")
        with patch("transport.notification_service.requests.post", return_value=fail_resp):
            created_1 = dispatch_operational_notification(
                recipients=[user],
                title="Shortage Alert",
                trigger_type="SHORTAGE_PREDICTED",
                reason="Test FCM retry flow",
                dedup_key="uniq-shortage-key-1",
            )
            # Duplicate call with identical dedup_key must produce 0 duplicates!
            created_dup = dispatch_operational_notification(
                recipients=[user],
                title="Shortage Alert",
                trigger_type="SHORTAGE_PREDICTED",
                reason="Test FCM retry flow",
                dedup_key="uniq-shortage-key-1",
            )
        self.assertEqual(len(created_1), 1)
        self.assertEqual(len(created_dup), 0)
        notif = created_1[0]
        self.assertEqual(notif.delivery_status, "RETRYING")
        self.assertEqual(notif.retry_count, 1)

        # Now mock FCM 200 success on retry via Celery task!
        ok_resp = MagicMock(
            status_code=200,
            content=b'{"failure":0,"results":[{"message_id":"fcm-msg-999"}]}',
        )
        ok_resp.json.return_value = {"name": "projects/test-project/messages/fcm-msg-999"}
        with patch("transport.notification_service.requests.post", return_value=ok_resp):
            task_out = retry_pending_notifications_task()
        self.assertGreaterEqual(task_out["retried_count"], 1)
        notif.refresh_from_db()
        self.assertEqual(notif.delivery_status, "PUSH_SENT")

        # Also smoke-test periodic monitoring Celery task
        mon_out = monitor_demand_and_reallocate_task()
        self.assertIn("evaluated", mon_out)

    def test_interactive_simulation_presets_are_isolated_from_operational_records(self):
        admin_headers = self._auth("superadmin")
        before_transfer_count = BusTransfer.objects.filter(is_simulation=False).count()
        before_bus_count = Bus.objects.filter(is_simulation=False).count()

        for preset in ("mysuru_dasara", "rcb_match", "unexpected_station_surge"):
            sim_res = self.client.post(
                "/api/v2/simulation/",
                {"preset": preset},
                format="json",
                **admin_headers,
            )
            self.assertEqual(sim_res.status_code, 200, sim_res.content)
            sim_body = sim_res.json()
            self.assertTrue(sim_body["is_simulation"])
            self.assertFalse(sim_body["operational_records_modified"])
            self.assertEqual(len(sim_body["timeline"]), 4)
            self.assertGreater(len(sim_body["before_after_chart"]), 0)

            if preset == "mysuru_dasara":
                self.assertEqual(sim_body["kpis"]["bus_shortage"], 15)
                self.assertEqual(sim_body["kpis"]["recommended_transfers_count"], 15)
            elif preset == "rcb_match":
                self.assertEqual(sim_body["kpis"]["required_buses"], 60)
                self.assertEqual(sim_body["kpis"]["bus_shortage"], 25)
                self.assertEqual(sim_body["kpis"]["recommended_transfers_count"], 25)

        # Verify ZERO operational DB pollution
        self.assertEqual(BusTransfer.objects.filter(is_simulation=False).count(), before_transfer_count)
        self.assertEqual(Bus.objects.filter(is_simulation=False).count(), before_bus_count)

        # rejects fake CCTV crowd report cleanly
        bad_cctv = self.client.post(
            "/api/v2/crowd/",
            {"observed_crowd_count": 500, "source": "CCTV_OPTIONAL"},
            format="json",
            **admin_headers,
        )
        self.assertEqual(bad_cctv.status_code, 400)

    def test_parallel_events_share_surplus_and_leave_operational_fleet_untouched(self):
        headers = self._auth("superadmin")
        before = BusTransfer.objects.count()
        payload = {
            "preset": "rcb_match", "crowd_size": 3000, "bus_capacity": 50,
            "event_start_time": "18:00", "event_end_time": "23:00",
            "destination_weights": {"Majestic": 3, "Silk Board": 2, "Banashankari": 1},
            "surplus_buses_override": 7,
            "parallel_events": [{"depot_code": "MYS", "label": "Fair", "passengers": 500, "existing_buses": 0}],
        }
        response = self.client.post("/api/v2/simulation/", payload, format="json", **headers)
        self.assertEqual(response.status_code, 200, response.content)
        data = response.json()
        self.assertEqual([r["predicted_passengers"] for r in data["before_after_chart"]], [1500, 1000, 500, 500])
        self.assertEqual(data["kpis"]["required_buses"], 70)
        self.assertEqual(data["kpis"]["recommended_transfers_count"], 7)
        self.assertEqual(data["kpis"]["remaining_passengers"], 1400)
        self.assertEqual(BusTransfer.objects.count(), before)
        payload["event_start_time"] = "22:59"
        short = self.client.post("/api/v2/simulation/", payload, format="json", **headers).json()
        self.assertTrue(short["configuration"]["preposition_required"])
        self.assertTrue(all(row["dispatch_by"] for row in short["recommended_transfers"]))
        payload["event_end_time"] = "26:00"
        self.assertEqual(self.client.post("/api/v2/simulation/", payload, format="json", **headers).status_code, 400)

    def test_dashboard_api_contracts(self):
        headers = self._auth("superadmin")
        for endpoint in (
            "depots", "map-overview", "buses", "routes", "events", "crowd",
            "allocations/optimize", "reallocation/evaluate", "transfers",
            "notifications", "allocation-history", "simulation", "settings",
        ):
            with self.subTest(endpoint=endpoint):
                response = self.client.get(f"/api/v2/{endpoint}/", **headers)
                self.assertEqual(response.status_code, 200, response.content[:500])
                self.assertIsInstance(response.json(), dict)
                if endpoint == "map-overview":
                    from .models import Route
                    self.assertEqual(len(response.json()["route_corridors"]), Route.objects.filter(is_active=True).count())

    def test_simulated_surge_never_dispatches_and_real_surge_notifies(self):
        from .models import CrowdObservation
        headers = self._auth("superadmin")
        payload = {"depot_id": Depot.objects.get(code="RMN").pk, "source": "SIMULATED_REALTIME",
                   "observed_crowd_count": 2000, "existing_buses": 20, "bus_capacity": 50}
        def counts():
            return CrowdObservation.objects.count(), BusTransfer.objects.count(), Notification.objects.count()

        before = counts()
        result = self.client.post("/api/v2/crowd/", payload, format="json", **headers)
        self.assertEqual(result.status_code, 201, result.content)
        self.assertEqual(result.json()["shortage_buses"], 20)
        self.assertTrue(result.json()["optimization_plan"]["allocations"])
        self.assertEqual(counts(), before)
        payload["source"] = "MANUAL_MANAGER"
        result = self.client.post("/api/v2/crowd/", payload, format="json", **headers)
        self.assertEqual(result.status_code, 201, result.content)
        self.assertTrue(all(a > b for a, b in zip(counts(), before)))

    def test_match_destination_requests_can_be_approved_from_inbox(self):
        headers = self._auth("superadmin")
        stadium = Depot.objects.get(code="CSH")
        targets = [("Majestic", 1500, 18), ("Silk Board", 1000, 11), ("Banashankari", 500, 6)]
        result = self.client.post("/api/v2/allocations/optimize/", {
            "demands": [{"depot_id": stadium.pk, "destination_label": label,
                         "predicted_passengers": count, "existing_buses": buses,
                         "trips_per_bus": 1, "bus_capacity": 50} for label, count, buses in targets],
            "materialize": True,
        }, format="json", **headers)
        self.assertEqual(result.status_code, 200, result.content)
        self.assertEqual(result.json()["plan"]["total_shortage_buses"], 25)
        transfers = result.json()["created_transfers"]
        self.assertTrue(transfers)
        for transfer in transfers:
            note = Notification.objects.get(transfer_id=transfer["id"], recipient__username="superadmin")
            decision = self.client.post(f"/api/v2/notifications/{note.pk}/decision/",
                                        {"action": "APPROVE", "approve_all_stages": True},
                                        format="json", **headers)
            self.assertEqual(decision.status_code, 200, decision.content)
            self.assertEqual(decision.json()["transfer"]["lifecycle_status"], "APPROVED")

    def test_transfer_list_status_counts_enriched_fields_and_invalid_transition_guard(self):
        headers = self._auth("superadmin")

        # Empty state returns real zero DB counts
        empty_res = self.client.get("/api/v2/transfers/", **headers)
        self.assertEqual(empty_res.status_code, 200)
        empty_body = empty_res.json()
        self.assertEqual(empty_body["total_count"], 0)
        self.assertEqual(empty_body["status_counts"]["ALL"], 0)
        self.assertEqual(empty_body["status_counts"]["PENDING_APPROVAL"], 0)
        self.assertEqual(empty_body["transfers"], [])

        # Generate real proposals via optimization
        mys = Depot.objects.get(code="MYS")
        opt = self.client.post(
            "/api/v2/allocations/optimize/",
            {
                "demands": [
                    {
                        "depot_id": mys.pk,
                        "destination_label": "Mysuru Dasara Terminal",
                        "predicted_passengers": 2750,
                        "existing_buses": 40,
                        "bus_capacity": 50,
                        "trips_per_bus": 1,
                    }
                ],
                "materialize": True,
            },
            format="json",
            **headers,
        )
        self.assertEqual(opt.status_code, 200, opt.content)
        created = opt.json()["created_transfers"]
        self.assertGreaterEqual(len(created), 1)
        first_id = created[0]["id"]

        # Invalid transition: DISPATCH before manager approval must fail with 400
        invalid_dispatch = self.client.post(
            f"/api/v2/transfers/{first_id}/action/",
            {"action": "DISPATCH"},
            format="json",
            **headers,
        )
        self.assertEqual(invalid_dispatch.status_code, 400, invalid_dispatch.content)

        # Populated list includes enriched card fields and accurate status counts
        listed = self.client.get("/api/v2/transfers/", **headers).json()
        self.assertEqual(listed["total_count"], len(created))
        self.assertEqual(listed["status_counts"]["PENDING_APPROVAL"], len(created))
        card = next(t for t in listed["transfers"] if t["id"] == first_id)
        for field in (
            "buses_requested",
            "buses_approved",
            "capacity_shortage_buses",
            "capacity_shortage_pax",
            "provenance",
            "provenance_label",
            "approvals",
            "distance_km",
            "estimated_cost_inr",
            "created_at",
        ):
            self.assertIn(field, card)
        self.assertEqual(card["buses_approved"], 0)
        self.assertGreater(card["buses_requested"], 0)

        # Approve one transfer and verify filtered view preserves unfiltered status_counts
        appr = self.client.post(
            f"/api/v2/transfers/{first_id}/action/",
            {"action": "APPROVE", "approve_all_stages": True},
            format="json",
            **headers,
        )
        self.assertEqual(appr.status_code, 200, appr.content)
        self.assertEqual(appr.json()["transfer"]["buses_approved"], card["buses_count"])

        filtered = self.client.get("/api/v2/transfers/?status=APPROVED", **headers).json()
        self.assertEqual(filtered["count"], 1)
        self.assertEqual(filtered["total_count"], len(created))
        self.assertEqual(filtered["status_counts"]["APPROVED"], 1)
        self.assertEqual(filtered["status_counts"]["PENDING_APPROVAL"], len(created) - 1)
