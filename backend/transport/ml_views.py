"""REST API views for ML model benchmarking, retraining, future interval predictions, and High/Low demand routes."""

from __future__ import annotations

from datetime import date

from django.shortcuts import get_object_or_404
from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import APIView

from machine_learning.demand_pipeline import (
    TIME_SLOT_SHARES,
    TRAFFIC_FACTORS,
    load_or_train_best_bundle,
    predict_route_interval_demand,
    train_and_evaluate_demand_models,
)
from .models import AuditLog, DemandLevelChoices, Event, ModelTrainingHistory, Route
from .permissions import IsAuthenticatedRole, IsManagerOrAdmin, get_user_role


class MLModelMetricsView(APIView):
    """Return compared ML models (MAE, RMSE, R2), chronological split metadata, and training history."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        if not ModelTrainingHistory.objects.exists():
            train_and_evaluate_demand_models()

        history = list(ModelTrainingHistory.objects.all()[:18])
        latest_run_id = history[0].run_id if history else ""
        latest_models = [h for h in history if h.run_id == latest_run_id]
        best = next((h for h in latest_models if h.is_selected_best), latest_models[0] if latest_models else None)

        return Response(
            {
                "latest_run_id": latest_run_id,
                "split_strategy": best.split_strategy if best else "Chronological Split",
                "train_period": best.train_period_label if best else "",
                "test_period": best.test_period_label if best else "",
                "train_rows": best.train_rows if best else 0,
                "test_rows": best.test_rows if best else 0,
                "selected_best_model": (
                    {
                        "model_name": best.model_name,
                        "algorithm": best.algorithm,
                        "mae": best.mae,
                        "rmse": best.rmse,
                        "r2_score": best.r2_score,
                        "trained_at": best.trained_at.isoformat(),
                    }
                    if best
                    else None
                ),
                "compared_models": [
                    {
                        "model_name": m.model_name,
                        "algorithm": m.algorithm,
                        "is_selected_best": m.is_selected_best,
                        "mae": m.mae,
                        "rmse": m.rmse,
                        "r2_score": m.r2_score,
                        "hyperparameters": m.hyperparameters_json,
                    }
                    for m in sorted(latest_models, key=lambda x: x.rmse)
                ],
                "training_history": [
                    {
                        "id": h.id,
                        "run_id": h.run_id,
                        "model_name": h.model_name,
                        "algorithm": h.algorithm,
                        "is_selected_best": h.is_selected_best,
                        "train_period": h.train_period_label,
                        "test_period": h.test_period_label,
                        "mae": h.mae,
                        "rmse": h.rmse,
                        "r2_score": h.r2_score,
                        "trained_at": h.trained_at.isoformat(),
                    }
                    for h in history
                ],
                "data_provenance_note": best.data_provenance_note if best else "",
                "available_time_slots": [
                    {"key": k, "label": v[1]} for k, v in TIME_SLOT_SHARES.items()
                ],
                "available_traffic_conditions": list(TRAFFIC_FACTORS.keys()),
            }
        )


class MLModelRetrainView(APIView):
    """Trigger chronological ML retraining across Ridge, Random Forest, and XGBoost."""

    permission_classes = [IsManagerOrAdmin]

    def post(self, request):
        summary = train_and_evaluate_demand_models(trained_by=request.user)
        AuditLog.objects.create(
            actor=request.user,
            actor_username=request.user.username,
            actor_role=get_user_role(request.user) or "MANAGER",
            action="ML_MODELS_RETRAINED",
            entity_type="ModelTrainingHistory",
            entity_id=summary["run_id"],
            after_state_json=summary["selected_best_model"],
            description=(
                f"Retrained demand models ({summary['run_id']}); selected "
                f"{summary['selected_best_model']['model_name']} "
                f"(RMSE={summary['selected_best_model']['rmse']})."
            ),
        )
        return Response(summary, status=status.HTTP_200_OK)


class MLIntervalDemandPredictView(APIView):
    """Predict future interval passenger demand for a specific route or depot with full factor transparency."""

    permission_classes = [IsAuthenticatedRole]

    def post(self, request):
        data = request.data
        raw_date = data.get("target_date")
        try:
            t_date = date.fromisoformat(str(raw_date)) if raw_date else date(2026, 10, 18)
        except ValueError:
            return Response(
                {"detail": "Invalid target_date format. Use YYYY-MM-DD."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        time_slot = str(data.get("time_slot") or "FULL_DAY")
        weather = str(data.get("weather") or "Normal")
        traffic = str(data.get("traffic") or "Normal")
        is_holiday = bool(data.get("is_holiday", False))
        festival_active = bool(data.get("festival_active", False))
        persist = bool(data.get("persist", True))
        event_obj = None
        if data.get("event_id"):
            event_obj = get_object_or_404(Event, id=int(data["event_id"]))

        route_id = data.get("route_id")
        depot_name = (data.get("depot") or "").strip()

        if route_id:
            routes = [get_object_or_404(Route.objects.select_related("depot"), id=int(route_id))]
        else:
            qs = Route.objects.select_related("depot").filter(is_active=True)
            if depot_name and depot_name.lower() not in ("all", "all depots"):
                qs = qs.filter(depot__name__iexact=depot_name)
            routes = list(qs[:40])

        predictions = [
            predict_route_interval_demand(
                rt,
                target_date=t_date,
                time_slot=time_slot,
                weather=weather,
                traffic=traffic,
                is_holiday=is_holiday,
                festival_active=festival_active,
                event=event_obj,
                persist=persist,
            )
            for rt in routes
        ]
        predictions.sort(key=lambda r: r["predicted_passengers"], reverse=True)

        bundle = load_or_train_best_bundle()
        return Response(
            {
                "target_date": t_date.isoformat(),
                "time_slot": time_slot,
                "weather": weather,
                "traffic": traffic,
                "active_best_model": bundle["best_model_name"],
                "count": len(predictions),
                "total_predicted_passengers": sum(p["predicted_passengers"] for p in predictions),
                "total_shortage_buses": sum(p["shortage_buses"] for p in predictions),
                "total_surplus_buses": sum(p["surplus_buses"] for p in predictions),
                "predictions": predictions,
            }
        )


class HighLowDemandRoutesView(APIView):
    """Dedicated classifier returning High-Demand (shortage risk) or Low-Demand (surplus donor) routes."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        band = (request.query_params.get("band") or "high").strip().lower()
        depot_name = (request.query_params.get("depot") or "All").strip()
        weather = request.query_params.get("weather") or "Normal"
        traffic = request.query_params.get("traffic") or "Normal"
        time_slot = request.query_params.get("time_slot") or "FULL_DAY"
        raw_date = request.query_params.get("target_date")
        try:
            t_date = date.fromisoformat(raw_date) if raw_date else date(2026, 10, 18)
        except ValueError:
            t_date = date(2026, 10, 18)

        qs = Route.objects.select_related("depot").filter(is_active=True)
        if depot_name and depot_name.lower() not in ("all", "all depots"):
            qs = qs.filter(depot__name__iexact=depot_name)

        evaluated = [
            predict_route_interval_demand(
                rt,
                target_date=t_date,
                time_slot=time_slot,
                weather=weather,
                traffic=traffic,
                persist=False,
            )
            for rt in qs
        ]

        if band == "low":
            filtered = [
                r
                for r in evaluated
                if r["demand_level"] in (DemandLevelChoices.LOW, DemandLevelChoices.MEDIUM)
                or r["surplus_buses"] > 0
            ]
            filtered.sort(key=lambda r: (-r["surplus_buses"], r["predicted_passengers"]))
        else:
            filtered = [
                r
                for r in evaluated
                if r["demand_level"] in (DemandLevelChoices.VERY_HIGH, DemandLevelChoices.HIGH)
                or r["shortage_buses"] > 0
            ]
            filtered.sort(key=lambda r: (-r["shortage_buses"], -r["predicted_passengers"]))

        return Response(
            {
                "band": band,
                "depot": depot_name,
                "target_date": t_date.isoformat(),
                "time_slot": time_slot,
                "weather": weather,
                "count": len(filtered),
                "routes": filtered,
            }
        )
