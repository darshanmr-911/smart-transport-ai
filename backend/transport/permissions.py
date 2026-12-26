"""Backend-enforced Role-Based Access Control (RBAC) permissions for Smart Transport AI."""

from __future__ import annotations

from rest_framework.permissions import SAFE_METHODS, BasePermission

from .models import BusTransfer, UserProfile, UserRoleChoices


def get_user_role(user) -> str | None:
    if not user or not user.is_authenticated:
        return None
    if user.is_superuser:
        return UserRoleChoices.SUPER_ADMIN
    profile = getattr(user, "profile", None)
    if profile is not None:
        return profile.role
    try:
        return UserProfile.objects.get(user=user).role
    except UserProfile.DoesNotExist:
        return UserRoleChoices.DEPOT_MANAGER


def get_user_profile(user) -> UserProfile | None:
    if not user or not user.is_authenticated:
        return None
    try:
        return user.profile
    except UserProfile.DoesNotExist:
        if user.is_superuser:
            profile, _ = UserProfile.objects.get_or_create(
                user=user,
                defaults={"role": UserRoleChoices.SUPER_ADMIN},
            )
            return profile
        return None


class IsAuthenticatedRole(BasePermission):
    """Requires an authenticated user with any valid Smart Transport AI role."""

    def has_permission(self, request, view) -> bool:
        return bool(request.user and request.user.is_authenticated)


class IsSuperAdmin(BasePermission):
    """Allows access strictly to Super Admin users."""

    def has_permission(self, request, view) -> bool:
        return get_user_role(request.user) == UserRoleChoices.SUPER_ADMIN


class IsSuperAdminOrReadOnlyForAuthenticated(BasePermission):
    """Authenticated users can read; only Super Admin can create/update/delete."""

    def has_permission(self, request, view) -> bool:
        if not request.user or not request.user.is_authenticated:
            return False
        if request.method in SAFE_METHODS:
            return True
        return get_user_role(request.user) == UserRoleChoices.SUPER_ADMIN


class IsRegionalOrSuperAdmin(BasePermission):
    """Allows access to Regional Manager and Super Admin roles."""

    def has_permission(self, request, view) -> bool:
        return get_user_role(request.user) in (
            UserRoleChoices.SUPER_ADMIN,
            UserRoleChoices.REGIONAL_MANAGER,
        )


class IsManagerOrAdmin(BasePermission):
    """Allows access to Depot Manager, Regional Manager, and Super Admin (excludes Driver)."""

    def has_permission(self, request, view) -> bool:
        return get_user_role(request.user) in (
            UserRoleChoices.SUPER_ADMIN,
            UserRoleChoices.REGIONAL_MANAGER,
            UserRoleChoices.DEPOT_MANAGER,
        )


class IsManagerOrAdminWriteAuthenticatedRead(BasePermission):
    """All authenticated users (including Drivers) may read; only Managers/Admins may mutate."""

    def has_permission(self, request, view) -> bool:
        if not request.user or not request.user.is_authenticated:
            return False
        if request.method in SAFE_METHODS:
            return True
        return get_user_role(request.user) in (
            UserRoleChoices.SUPER_ADMIN,
            UserRoleChoices.REGIONAL_MANAGER,
            UserRoleChoices.DEPOT_MANAGER,
        )


def can_user_approve_transfer_stage(user, transfer: BusTransfer, stage: str) -> tuple[bool, str]:
    """Validate depot-specific and regional authorization for a transfer approval stage."""
    role = get_user_role(user)
    profile = get_user_profile(user)
    if not role:
        return False, "Authentication required."

    if role == UserRoleChoices.DRIVER:
        return False, "Drivers are not authorized to approve or reject bus transfers."

    if role == UserRoleChoices.SUPER_ADMIN:
        return True, "Authorized (Super Admin)."

    if stage == "REGIONAL_AUTHORIZATION":
        if role != UserRoleChoices.REGIONAL_MANAGER:
            return False, "Only a Regional Manager or Super Admin can grant regional authorization."
        if profile and profile.managed_depots.exists():
            managed_ids = set(profile.managed_depots.values_list("id", flat=True))
            if (
                transfer.source_depot_id not in managed_ids
                and transfer.destination_depot_id not in managed_ids
            ):
                return False, "Regional Manager does not manage either depot in this transfer."
        return True, "Authorized (Regional Manager)."

    if role == UserRoleChoices.REGIONAL_MANAGER:
        return True, "Authorized (Regional Manager oversight)."

    # Depot Manager check: must match assigned_depot for the specific stage
    if role == UserRoleChoices.DEPOT_MANAGER:
        assigned_depot_id = profile.assigned_depot_id if profile else None
        if stage == "SOURCE_DEPOT":
            if assigned_depot_id != transfer.source_depot_id:
                return (
                    False,
                    f"Only the Source Depot Manager ({transfer.source_depot.name}) "
                    "or Regional/Super Admin can approve the source release.",
                )
            return True, "Authorized (Source Depot Manager)."
        if stage == "DESTINATION_DEPOT":
            if assigned_depot_id != transfer.destination_depot_id:
                return (
                    False,
                    f"Only the Destination Depot Manager ({transfer.destination_depot.name}) "
                    "or Regional/Super Admin can approve destination intake.",
                )
            return True, "Authorized (Destination Depot Manager)."

    return False, "Insufficient permissions for requested approval stage."
