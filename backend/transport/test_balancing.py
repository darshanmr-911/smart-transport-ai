from datetime import timedelta
from unittest.mock import patch

from django.contrib.auth.models import User
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from .balance_views import restore
from .models import (Bus, BusTransfer, Depot, DepotDistance, Driver, PassengerDemand,
                     Route, TransportOperator, UserProfile)


class BalanceTests(TestCase):
    url = "/api/v2/reallocation/balance/"

    def setUp(self):
        op = TransportOperator.objects.create(code="TEST")
        self.client = APIClient()
        self.users = []
        self.routes = []
        for i, name in enumerate(["Harohalli", "Ramanagara", "Harohalli"]):
            dep, _ = Depot.objects.get_or_create(name=name, defaults=dict(code=name,
                operator=op, latitude=12, longitude=77, min_reserve_buses=0))
            r = Route.objects.create(operator=op, depot=dep, code=str(i), name=str(i),
                                     scheduled_buses=1, trips_per_bus_per_day=1)
            self.routes.append(r)
            u = User.objects.create(username=str(i))
            UserProfile.objects.create(user=u, assigned_depot=dep)
            self.users.append(u)
            Driver.objects.create(employee_id=str(i), license_number=str(i),
                                  current_depot=dep, home_depot=dep)
            for j in range(2 if i == 0 else 1):
                Bus.objects.create(registration_number=f"{i}-{j}", current_route=r,
                    original_depot=dep, current_depot=dep, operator=op, status="OPERATING")
        a,b,_ = self.routes
        for src,dst in [(a,b),(b,a)]:
            DepotDistance.objects.create(source_depot=src.depot, destination_depot=dst.depot,
                                         distance_km=20, estimated_travel_mins=30)
        self.loads = [20,180,40]
        mock = patch("transport.balancing.predict_route_interval_demand",
            side_effect=lambda r, **kw: dict(predicted_passengers=self.loads[int(r.code)], model_used="test"))
        mock.start()
        self.addCleanup(mock.stop)
        self.client.force_authenticate(self.users[0])

    def act(self,t,user,action,status=200,**kw):
        self.client.force_authenticate(self.users[user])
        res = self.client.post(f"/api/v2/transfers/{t.pk}/action/", dict(action=action, **kw),format="json")
        self.assertEqual(res.status_code,status,res.content)
        t.refresh_from_db()

    def test_capacity_and_reservations(self):
        r = self.client.post(self.url).json()["routes"]
        self.assertEqual([x["status"] for x in r], ["Underutilized","Overcrowded","Balanced"])
        self.assertEqual(r[1]["after_unmet"],80)
        self.assertEqual(r[0]["after_buses"],1)
        self.assertFalse(self.client.post(self.url).json()["moves"])
        t = BusTransfer.objects.get()
        self.act(t,0,"REJECT")
        self.assertEqual(t.lifecycle_status,"REJECTED")
        self.assertTrue(self.client.get(self.url).json()["moves"])
        DepotDistance.objects.update(is_authorized_corridor=False)
        self.assertFalse(self.client.get(self.url).json()["moves"])

    def test_change_before_dispatch(self):
        self.client.post(self.url)
        t = BusTransfer.objects.get()
        self.act(t,0,"APPROVE",403,approve_all_stages=True)
        self.act(t,0,"APPROVE")
        self.act(t,1,"REQUEST_MODIFICATION",duration=120)
        self.assertFalse(t.source_approved)
        self.act(t,1,"APPROVE")
        self.act(t,0,"DISPATCH",400)
        self.act(t,0,"APPROVE")
        self.loads[0]=80
        self.act(t,0,"DISPATCH",400)

    def test_restore(self):
        self.client.post(self.url)
        t = BusTransfer.objects.get()
        bus = t.assigned_buses.get()
        for i in range(2):
            self.act(t,0,"APPROVE")
            self.act(t,1,"APPROVE")
            for step in ["DISPATCH","ARRIVE","ACTIVATE"]:
                self.act(t,0,step)
            bus.refresh_from_db()
            self.assertEqual(bus.current_route,self.routes[1-i])
            if i == 0:
                t.activated_at=timezone.now()-timedelta(hours=3)
                t.save()
                bus.cooldown_until=None
                bus.save()
                self.assertEqual(restore(),0)
                self.loads[1]=30
                self.assertEqual(restore(),1)
                self.assertEqual(restore(),0)
                t=t.followup_transfers.get()
        self.assertEqual(t.lifecycle_status,"RETURNED")

    def test_observations(self):
        day=timezone.localdate()
        r=self.routes[0]
        p=PassengerDemand.objects.create(depot=r.depot, route=r, year=day.year,month_no=day.month,
            period_date=day,granularity="DAILY",total_passengers=100,provenance="SIMULATION")
        self.assertIsNone(self.client.get(self.url).json()["routes"][0]["observed"])
        p.provenance="TICKETING"
        p.save()
        self.assertFalse(self.client.get(self.url).json()["moves"])

    def test_temporary_capacity_limited_by_duration_and_shift(self):
        dst = self.routes[1]
        dst.trips_per_bus_per_day = 4
        dst.save()
        self.loads[1] = 300
        plan = self.client.post(self.url).json()
        self.assertEqual(plan["routes"][1]["after_capacity"], 250)
        t = BusTransfer.objects.get()
        self.assertEqual(t.balance["after"], 120)
        self.act(t, 0, "REQUEST_MODIFICATION", duration=180)
        self.assertEqual(t.balance["after"], 100)
        self.act(t, 0, "REQUEST_MODIFICATION", 400, duration=540)

    smart = "/api/v2/reallocation/routes/"

    def test_multi_source_review_and_conflict(self):
        other = self.routes[2]
        Bus.objects.create(registration_number="extra", current_route=other,
            original_depot=other.depot, current_depot=other.depot,
            operator=other.operator, status="OPERATING")
        before = list(Bus.objects.order_by("id").values_list("current_route_id", flat=True))
        preview = self.client.get(self.smart).json()
        self.assertEqual(len(preview["allocations"]), 2)
        for pair in preview["allocations"]:
            self.assertEqual(pair["source"]["after_buses"], 1)
            self.assertEqual(pair["destination"]["after_buses"], 3)
            self.assertEqual(pair["destination"]["after_unmet"], 30)
        self.assertEqual(self.client.post(self.smart, {"plan_id":"old"}).status_code,409)
        self.assertFalse(BusTransfer.objects.exists())
        payload = {"plan_id":preview["plan_id"]}
        saved = self.client.post(self.smart, payload)
        self.assertEqual(saved.status_code,200)
        self.assertEqual(len(saved.json()["history"]),2)
        self.assertEqual(self.client.post(self.smart,payload).status_code,409)
        self.assertEqual(BusTransfer.objects.values("assigned_driver").distinct().order_by().count(),2)
        self.assertEqual(before,list(Bus.objects.order_by("id").values_list("current_route_id",flat=True)))
        self.assertFalse(self.client.get(self.url).json()["history"])

    def test_next_peak_protects_donor_and_configured_depots(self):
        self.routes[0].depot.name = "Another depot"
        self.routes[0].depot.save()
        with patch("transport.balancing.predict_route_interval_demand",
                   side_effect=lambda r, **kw: dict(model_used="test",
                      predicted_passengers=90 if r.code=="0" and kw["time_slot"]=="MIDDAY"
                      else self.loads[int(r.code)])):
            plan = self.client.get(self.smart, {"slot":"MORNING_PEAK"}).json()
        self.assertEqual(plan["routes"][0]["depot"], "Another depot")
        self.assertEqual(plan["routes"][0]["next_demand"],90)
        self.assertFalse(plan["moves"])

    def test_smart_notification_and_return_follow_the_same_plan(self):
        from .models import Notification
        plan_id = self.client.get(self.smart).json()["plan_id"]
        self.client.post(self.smart, {"plan_id": plan_id})
        t = BusTransfer.objects.get()
        notice = Notification.objects.filter(transfer=t, recipient=self.users[1]).get()
        self.assertEqual(notice.event_name, "Smart Route Reallocation")
        self.assertIn("from 0 to 1", notice.title)
        self.act(t, 0, "APPROVE")
        self.act(t, 1, "APPROVE")
        for step in ["DISPATCH", "ARRIVE", "ACTIVATE"]:
            self.act(t, 0, step)
        t.activated_at = timezone.now() - timedelta(hours=3)
        t.save()
        t.assigned_buses.update(cooldown_until=None)
        self.loads[1] = 20
        self.assertEqual(restore(), 1)
        child = t.followup_transfers.get()
        self.assertEqual(child.balance["plan_id"], plan_id)
        self.assertEqual(child.destination_route, self.routes[0])
        self.assertEqual(len(self.client.get(self.smart).json()["history"]), 2)

    def test_preview_dates_and_approval_controls(self):
        tomorrow = timezone.localdate() + timedelta(days=1)
        for url in (self.smart, self.url):
            self.assertTrue(self.client.get(url, {"date": tomorrow}).json()["preview_only"])
            self.assertEqual(self.client.post(url, {"date": tomorrow}).status_code, 400)
        result = self.client.post(self.url).json()
        self.assertFalse(result["preview_only"])
        self.assertTrue(result["history"][0]["can_approve"])
        self.act(BusTransfer.objects.get(), 0, "APPROVE")
        self.assertFalse(self.client.get(self.url).json()["history"][0]["can_approve"])
        self.client.force_authenticate(self.users[1])
        self.assertTrue(self.client.get(self.url).json()["history"][0]["can_approve"])
        self.client.force_authenticate(User.objects.create(username="admin", is_superuser=True))
        self.assertFalse(self.client.get(self.url).json()["history"][0]["can_approve"])
