"""JWT Authentication, User Profile, and Super Admin User Management Views."""

from __future__ import annotations

from django.conf import settings
from django.contrib.auth import authenticate
from django.contrib.auth.models import User
from django.shortcuts import get_object_or_404
from rest_framework import serializers, status
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.tokens import RefreshToken

from .models import AuditLog, Depot, TransportOperator, UserProfile, UserRoleChoices
from .permissions import IsAuthenticatedRole, IsSuperAdmin, get_user_profile, get_user_role


def serialize_user_with_profile(user: User) -> dict:
    profile = get_user_profile(user)
    role = get_user_role(user) or "UNASSIGNED"
    assigned_depot = profile.assigned_depot if profile else None
    managed_depots = list(profile.managed_depots.values("id", "code", "name")) if profile else []
    driver_rec = getattr(user, "driver_record", None)

    return {
        "id": user.id,
        "username": user.username,
        "full_name": f"{user.first_name} {user.last_name}".strip() or user.username,
        "email": user.email,
        "is_active": user.is_active,
        "role": role,
        "role_display": dict(UserRoleChoices.choices).get(role, role),
        "assigned_depot_id": assigned_depot.id if assigned_depot else None,
        "assigned_depot_name": assigned_depot.name if assigned_depot else None,
        "assigned_depot_code": assigned_depot.code if assigned_depot else None,
        "managed_region": profile.managed_region if profile else "",
        "managed_depots": managed_depots,
        "operator_code": profile.operator.code if (profile and profile.operator) else "KSRTC",
        "phone": profile.phone if profile else "",
        "receive_push_notifications": profile.receive_push_notifications if profile else True,
        "has_fcm_token": bool(profile and profile.fcm_device_token),
        "driver_id": driver_rec.id if driver_rec else None,
        "driver_employee_id": driver_rec.employee_id if driver_rec else None,
    }


class UserCreateUpdateSerializer(serializers.Serializer):
    username = serializers.CharField(max_length=120)
    password = serializers.CharField(max_length=128, required=False, allow_blank=True)
    full_name = serializers.CharField(max_length=150, required=False, allow_blank=True)
    email = serializers.EmailField(required=False, allow_blank=True)
    role = serializers.ChoiceField(choices=UserRoleChoices.choices)
    assigned_depot_id = serializers.IntegerField(required=False, allow_null=True)
    managed_region = serializers.CharField(max_length=100, required=False, allow_blank=True)
    phone = serializers.CharField(max_length=24, required=False, allow_blank=True)
    is_active = serializers.BooleanField(required=False, default=True)


class JWTLoginView(APIView):
    """Authenticate user credentials and return JWT access/refresh tokens + RBAC role context."""

    permission_classes = [AllowAny]

    def post(self, request):
        username = (request.data.get("username") or "").strip()
        password = request.data.get("password") or ""
        fcm_token = (request.data.get("fcm_device_token") or "").strip()

        if not username or not password:
            return Response(
                {"detail": "Username and password are required."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        user = authenticate(request, username=username, password=password)
        if user is None or not user.is_active:
            return Response(
                {"detail": "Invalid username or password."},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        profile = get_user_profile(user)
        if profile and fcm_token:
            profile.fcm_device_token = fcm_token
            profile.save(update_fields=["fcm_device_token"])

        refresh = RefreshToken.for_user(user)
        refresh["role"] = get_user_role(user)

        return Response(
            {
                "access": str(refresh.access_token),
                "refresh": str(refresh),
                "user": serialize_user_with_profile(user),
            }
        )


class DemoRolesDirectoryView(APIView):
    """Lists configured demo accounts (usernames & roles only, never passwords) for quick role testing."""

    permission_classes = [AllowAny]

    def get(self, request):
        if not settings.DEBUG:
            return Response({"accounts": []})
        profiles = UserProfile.objects.select_related("user", "assigned_depot").filter(
            user__is_active=True
        )
        accounts = [
            {
                "username": p.user.username,
                "full_name": f"{p.user.first_name} {p.user.last_name}".strip() or p.user.username,
                "role": p.role,
                "role_display": p.get_role_display(),
                "depot": p.assigned_depot.name if p.assigned_depot else "All Depots",
            }
            for p in profiles
        ]
        return Response({"accounts": accounts})


class CurrentUserProfileView(APIView):
    """Return or update the currently authenticated user's profile / FCM device token."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        return Response(serialize_user_with_profile(request.user))

    def patch(self, request):
        profile = get_user_profile(request.user)
        if profile is None:
            profile = UserProfile.objects.create(user=request.user)

        if "fcm_device_token" in request.data:
            profile.fcm_device_token = str(request.data.get("fcm_device_token") or "").strip()
        if "receive_push_notifications" in request.data:
            profile.receive_push_notifications = bool(request.data.get("receive_push_notifications"))
        if "phone" in request.data:
            profile.phone = str(request.data.get("phone") or "").strip()
        profile.save()
        return Response(serialize_user_with_profile(request.user))


class UserManagementListCreateView(APIView):
    """Super Admin user and RBAC role management endpoint."""

    permission_classes = [IsSuperAdmin]

    def get(self, request):
        users = User.objects.select_related("profile", "profile__assigned_depot").order_by("id")
        return Response(
            {
                "count": users.count(),
                "roles": [
                    {"value": k, "label": v} for k, v in UserRoleChoices.choices
                ],
                "users": [serialize_user_with_profile(u) for u in users],
            }
        )

    def post(self, request):
        ser = UserCreateUpdateSerializer(data=request.data)
        ser.is_valid(raise_exception=True)
        data = ser.validated_data

        if User.objects.filter(username=data["username"]).exists():
            return Response(
                {"detail": f"Username '{data['username']}' already exists."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        password = data.get("password") or "Transport@2026"
        full_name = (data.get("full_name") or "").strip()
        parts = full_name.split(" ", 1) if full_name else ["", ""]
        first_name = parts[0]
        last_name = parts[1] if len(parts) > 1 else ""

        user = User.objects.create_user(
            username=data["username"],
            password=password,
            email=data.get("email", ""),
            first_name=first_name,
            last_name=last_name,
            is_active=data.get("is_active", True),
            is_staff=data["role"] == UserRoleChoices.SUPER_ADMIN,
        )

        depot = None
        if data.get("assigned_depot_id"):
            depot = get_object_or_404(Depot, id=data["assigned_depot_id"])
        operator = depot.operator if depot else TransportOperator.objects.first()

        UserProfile.objects.create(
            user=user,
            role=data["role"],
            operator=operator,
            assigned_depot=depot,
            managed_region=data.get("managed_region", ""),
            phone=data.get("phone", ""),
        )

        AuditLog.objects.create(
            actor=request.user,
            actor_username=request.user.username,
            actor_role=get_user_role(request.user) or "SUPER_ADMIN",
            action="USER_CREATED",
            entity_type="User",
            entity_id=str(user.id),
            after_state_json=serialize_user_with_profile(user),
            description=f"Created user '{user.username}' with role {data['role']}.",
        )
        return Response(serialize_user_with_profile(user), status=status.HTTP_201_CREATED)


class UserManagementDetailView(APIView):
    """Super Admin user update / deactivation endpoint."""

    permission_classes = [IsSuperAdmin]

    def patch(self, request, user_id: int):
        target = get_object_or_404(User, id=user_id)
        profile, _ = UserProfile.objects.get_or_create(user=target)
        before = serialize_user_with_profile(target)

        if "role" in request.data and request.data["role"] in dict(UserRoleChoices.choices):
            profile.role = request.data["role"]
        if "assigned_depot_id" in request.data:
            depot_id = request.data["assigned_depot_id"]
            profile.assigned_depot = get_object_or_404(Depot, id=depot_id) if depot_id else None
        if "managed_region" in request.data:
            profile.managed_region = str(request.data["managed_region"] or "")
        if "phone" in request.data:
            profile.phone = str(request.data["phone"] or "")
        if "is_active" in request.data:
            target.is_active = bool(request.data["is_active"])
        if request.data.get("password"):
            target.set_password(str(request.data["password"]))

        target.save()
        profile.save()
        after = serialize_user_with_profile(target)

        AuditLog.objects.create(
            actor=request.user,
            actor_username=request.user.username,
            actor_role=get_user_role(request.user) or "SUPER_ADMIN",
            action="USER_UPDATED",
            entity_type="User",
            entity_id=str(target.id),
            before_state_json=before,
            after_state_json=after,
            description=f"Updated user '{target.username}' role/profile.",
        )
        return Response(after)
