"""Planning and transaction boundaries for temporary route transfers."""
from datetime import timedelta
from uuid import uuid4

from django.db import transaction
from django.utils import timezone
from rest_framework import serializers
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response
from rest_framework.views import APIView

from .route_plans import reviewed_plan
from .balancing import TIME_SLOT_SHARES, corridor, deployment_trips, drivers, occupancy, optimize, snapshot
from .models import BusTransfer, Depot, DepotDistance, SystemOptimizationSetting
from .notification_service import notify_transfer_recommended
from .permissions import IsManagerOrAdminWriteAuthenticatedRead, get_user_profile, get_user_role


class Window(serializers.Serializer):
    date = serializers.DateField(default=timezone.localdate)
    slot = serializers.ChoiceField(choices=list(TIME_SLOT_SHARES), default="FULL_DAY")
    duration = serializers.IntegerField(min_value=1, max_value=540, default=90)


def lock_depots():
    list(Depot.objects.select_for_update().order_by("pk"))


def propose(move, day, slot, duration, actor, parent=None, regional=False, detail=None, plan_id=None):
    s, t, bus, driver, arc = move
    src, dst = s["_route"], t["_route"]
    reason = ("Demand normalized. Restore original route." if parent else
              f"{t['event'] or slot} forecast exceeds capacity. Source retains minimum service.")
    if detail:
        reason = detail["reason"]
    if parent:
        plan_id = parent.balance.get("plan_id")
    runs = t["trips"] if parent else deployment_trips(t, duration)
    transfer = BusTransfer.objects.create(
        transfer_code=f"BAL-{uuid4().hex}", source_depot=src.depot, destination_depot=dst.depot,
        source_route=src, destination_route=dst, assigned_driver=driver,
        destination_label=t["route"][:180], requested_by=actor, reason=reason,
        parent_transfer=parent, is_return_transfer=bool(parent),
        predicted_demand=t["predicted"], existing_buses_snapshot=t["buses"],
        required_buses_snapshot=t["required"], distance_km=arc.distance_km,
        estimated_travel_mins=arc.travel_mins, estimated_cost_inr=arc.cost_per_bus_inr,
        requires_regional_approval=regional or src.depot.region != dst.depot.region,
        balance=dict(plan_id=plan_id, detail=detail, date=str(day), slot=slot, duration=duration,
            source=s["depot"]+" / "+s["route"], destination=t["depot"]+" / "+t["route"],
            before=t["occupancy"], capacity=t["capacity"], trips=t["trips"],
            demand=t["demand"], seats=bus.capacity,
            after=occupancy(t["demand"], t["capacity"]+bus.capacity*runs)))
    transfer.assigned_buses.add(bus)
    notify_transfer_recommended(transfer)
    return transfer


def safe_release(s, parent, bus):
    if not parent:
        return s["surplus"] > 0
    contribution = bus.capacity * deployment_trips(s, parent.balance["duration"])
    return (s["buses"] > s["_minimum"] and s["capacity"] - contribution >= s["demand"]
            and bus.current_route_id == s["id"])


def check_dispatch(t, buses):
    lock_depots()
    today = timezone.localdate()
    if not t.is_fully_approved or str(today) != t.balance["date"] or len(buses) != 1:
        raise ValidationError("Check approvals, service date and assigned bus.")
    rows = snapshot(today, t.balance["slot"], ignore=t.pk, smart=bool(t.balance.get("plan_id")))
    s, dst = rows.get(t.source_route_id), rows.get(t.destination_route_id)
    b = buses[0]
    driver = drivers(t.pk).select_for_update().filter(pk=t.assigned_driver_id,
        current_depot=t.source_depot).first()
    if not t.is_return_transfer and (not s or b not in s["_buses"] or not dst
            or dst["status"] != "Overcrowded" or b.capacity < dst["_route"].bus_capacity):
        raise ValidationError("Replan with the current demand and vehicle availability.")
    if (not s or not dst or not safe_release(s, t.parent_transfer, b) or b.current_route_id != t.source_route_id
            or b.current_depot_id != t.source_depot_id or b.is_simulation
            or b.status not in ("AVAILABLE", "OPERATING", "ALLOCATED_TEMP")
            or (b.cooldown_until and b.cooldown_until > timezone.now())
            or not driver or driver.shift_hours_today + (t.balance["duration"]+t.estimated_travel_mins)/60
            > driver.max_shift_hours or not corridor(s["_route"], dst["_route"], distances(),
                SystemOptimizationSetting.get_active())):
        raise ValidationError("Source capacity, crew or corridor changed. Replan before dispatch.")


def distances():
    return {(d.source_depot_id, d.destination_depot_id): d for d in DepotDistance.objects.all()}


@transaction.atomic
def restore():
    lock_depots()
    cfg = SystemOptimizationSetting.get_active()
    now = timezone.now()
    BusTransfer.objects.filter(balance__date__lt=str(timezone.localdate()),
        lifecycle_status__in=["PENDING_APPROVAL", "APPROVED"]).update(lifecycle_status="CANCELLED")
    count = 0
    for parent in BusTransfer.objects.filter(balance__isnull=False, lifecycle_status="ACTIVE",
            is_simulation=False).order_by("pk"):
        if (not parent.activated_at or now < parent.activated_at + timedelta(minutes=parent.balance["duration"])
                or parent.followup_transfers.exclude(lifecycle_status__in=["REJECTED", "CANCELLED"]).exists()):
            continue
        day = timezone.localdate()
        slot = parent.balance["slot"]
        rows = snapshot(day, slot, smart=bool(parent.balance.get("plan_id")))
        s, t = rows.get(parent.destination_route_id), rows.get(parent.source_route_id)
        b = parent.assigned_buses.first()
        if not s or not t or not b or not safe_release(s, parent, b) or (b.cooldown_until and b.cooldown_until > now):
            continue
        arc = corridor(s["_route"], t["_route"], distances(), cfg, smart=bool(parent.balance.get("plan_id")))
        if not arc:
            continue
        driver = next((d for d in drivers() if d.current_depot_id == parent.destination_depot_id
                       and d.shift_hours_today + arc.travel_mins/60 <= d.max_shift_hours), None)
        if driver:
            propose((s,t,b,driver,arc), day, slot, 0, None, parent, parent.requires_regional_approval)
            count += 1
    return count


def can_approve_next(transfer, role, profile):
    if transfer.lifecycle_status != "PENDING_APPROVAL":
        return False
    if role == "REGIONAL_MANAGER":
        return transfer.requires_regional_approval and not transfer.regional_approved
    if role != "DEPOT_MANAGER":
        return False
    depot = profile.assigned_depot_id
    return ((depot == transfer.source_depot_id and not transfer.source_approved)
            or (depot == transfer.destination_depot_id and not transfer.destination_approved))


class BalanceView(APIView):
    smart = False
    permission_classes = [IsManagerOrAdminWriteAuthenticatedRead]

    def get(self, request):
        return self.plan(request, request.query_params, False)

    @transaction.atomic
    def post(self, request):
        lock_depots()
        return self.plan(request, request.data, True)

    def plan(self, request, data, save):
        form = Window(data=data)
        form.is_valid(raise_exception=True)
        day, slot, duration = (form.validated_data[k] for k in ("date", "slot", "duration"))
        cfg = SystemOptimizationSetting.get_active()
        duration = max(duration, cfg.min_assignment_duration_mins)
        if save and day != timezone.localdate():
            raise ValidationError("Only today's service can reserve vehicles.")
        rows = snapshot(day, slot, smart=self.smart)
        role = get_user_role(request.user)
        profile = get_user_profile(request.user)
        scope = None
        if role == "DEPOT_MANAGER":
            scope = {profile.assigned_depot_id}
        elif role == "REGIONAL_MANAGER" and profile.managed_depots.exists():
            scope = set(profile.managed_depots.values_list("pk", flat=True))
        moves = optimize(rows, duration, smart=self.smart, scope=scope)
        for r in rows.values():
            r.update(after_capacity=r["capacity"], after_buses=r["buses"])
        links = []
        for move in moves:
            s,t,b,driver,arc = move
            links.append(dict(source=s["id"], destination=t["id"], cost=arc.cost_per_bus_inr,
                              minutes=arc.travel_mins))
            for row, sign in [(s,-1),(t,1)]:
                row["after_capacity"] += sign*b.capacity*(row["trips"] if sign < 0 else deployment_trips(row, duration))
                row["after_buses"] += sign
        for r in rows.values():
            route = r["_route"]
            r["after_unmet"] = max(0,r["demand"]-r["after_capacity"])
            r["after_occupancy"] = occupancy(r["demand"],r["after_capacity"])
            r["after_wait"] = (round(route.base_frequency_mins * max(1,r["demand"]/max(1,r["after_capacity"]))
                * max(1,r["buses"])/r["after_buses"]/2,1) if r["after_buses"] else None)
        groups, plan_id = {}, None
        if self.smart:
            groups, plan_id = reviewed_plan(rows, moves, day, slot, duration)
            if save and (not moves or data.get("plan_id") != plan_id):
                return Response({"detail": "Plan changed. Refresh and review before submitting."}, status=409)
        if save:
            for move in moves:
                s, t = move[:2]
                propose(move, day, slot, duration, request.user,
                        regional=len(moves)>=cfg.regional_approval_bus_threshold,
                        detail=groups.get((s["id"], t["id"])), plan_id=plan_id)
        for row in rows.values():
            for key in ("_route", "_buses", "_minimum"):
                row.pop(key)
        history = [dict(**tr.balance, id=tr.pk, status=tr.lifecycle_status, reason=tr.reason,
            can_approve=can_approve_next(tr, role, profile),
            source_id=tr.source_route_id, destination_id=tr.destination_route_id,
            source_ok=tr.source_approved, destination_ok=tr.destination_approved,
            regional=tr.requires_regional_approval, regional_ok=tr.regional_approved,
            count=tr.buses_count, predicted=tr.predicted_demand, cost=tr.estimated_cost_inr,
            minutes=tr.estimated_travel_mins) for tr in BusTransfer.objects.filter(
                balance__isnull=False, is_simulation=False)
                if bool(tr.balance.get("plan_id")) == self.smart and (scope is None or
                scope.intersection([tr.source_depot_id,tr.destination_depot_id]))]
        return Response(dict(routes=list(rows.values()), moves=links, history=history,
            plan_id=plan_id, allocations=list(groups.values()), as_of=timezone.now(),
            preview_only=day != timezone.localdate(),
            duration=duration, can_plan=role in ("SUPER_ADMIN", "REGIONAL_MANAGER", "DEPOT_MANAGER"), date=str(day), slot=slot))


class SmartRouteView(BalanceView):
    """All configured routes, reviewed multi-source plans and dedicated history."""
    smart = True
