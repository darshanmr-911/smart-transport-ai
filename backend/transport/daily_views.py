"""Daily model, schedule planning and dataset-derived event API."""
from datetime import date
from zipfile import BadZipFile
from xml.sax.saxutils import escape

from django.http import HttpResponse
from rest_framework.response import Response
from rest_framework.views import APIView

import joblib
from machine_learning.daily import analyze, capacity, forecast
from .daily_plans import network, schedule_days
from . import daily_registry as registry
from .permissions import IsSuperAdmin, IsAuthenticatedRole
from .reports import generate_excel_bytes, generate_pdf_bytes


def report(info, params):
    kind = params["report"]
    if kind == "events":
        headers = ["Event", "Depot", "Start", "End", "Normal/day", "Event/day", "Change %"]
        rows = [[e["name"], e["depot"], e["start"], e["end"],
                 *[round(e[k], 2) if e.get(k) is not None else "Unavailable"
                   for k in ("normal", "observed", "percent")]]
                for e in info["events"] if params.get("depot", e["depot"]) == e["depot"]
                and params.get("year", e["start"][:4]) == e["start"][:4]]
        note = "Matched non-event weekdays within six weeks. Overlapping events may confound changes."
    elif kind == "training":
        headers = ["Model", "Split", "MAE", "MSE", "RMSE", "MAPE %", "R squared"]
        rows = [[name, "Validation", *[metrics[k] for k in ("mae", "mse", "rmse", "mape", "r2")]]
                for name, metrics in info["validation"].items()]
        rows.append([info["selected"], "Test", *[info["test"][k] for k in ("mae", "mse", "rmse", "mape", "r2")]])
        note = "Lowest validation RMSE wins. Test metrics apply only to synthetic schedule days."
    elif kind in ("validation", "comparison"):
        headers = ["Import", "Dataset prefix", "Valid", "Duplicates", "Events", "Start", "End"]
        imports = registry.summary()["imports"]
        rows = [[x["imported"][:19], x["dataset"][:16], x["rows"], x["duplicates"],
                 x["event_count"], x["start"], x["end"]] for x in imports
                if kind == "comparison" or x["dataset"] == info["dataset"]]
        note = "Successful daily packs only. Each import is an independent snapshot. Never sum versions."
    elif kind == "backtest":
        headers = ["Date", "Depot", "Synthetic", "Predicted"]
        rows = [[r[k] for k in ("date", "depot", "total", "predicted")] for r in info.get("backtest", [])]
        note = "Held-out schedule predictions aggregated to depot days."
    elif kind in ("depot", "routes", "yearly", "monthly", "fleet", "recommendations", "transfers"):
        start = date.fromisoformat(params["date"])
        end = date.fromisoformat(params.get("end", params["date"]))
        bundle = registry.load(info["version"])
        frame = schedule_days(bundle, start, end)
        for key in ("depot", "schedule", "service"):
            if params.get(key):
                frame = frame[frame[key] == params[key]]
        if frame.empty:
            raise ValueError("No schedules matched")
        note = f"{start} to {end}. Predicted baseline. Last recorded seat and trip counts held constant."
        if kind == "transfers":
            plan = network(bundle, start, *(int(params[k]) for k in ("minutes","duration","turnaround","lead")))
            headers = ["Depot", "Demand", "Required", "Operating", "Spare", "Repair", "Reserve", "Short"]
            rows = [[r[k] for k in ("depot","predicted","required","operating","available",
                    "maintenance","reserved","shortage")] for r in plan["depots"]]
            rows.extend([[a["source_depot_name"], "to", a["destination_depot_name"],
                          a["allocated_buses"], "buses", a["estimated_travel_mins"], "minutes", ""]
                         for a in plan["allocations"]])
            note = f"{start} network preview. Shortage after allocation {plan['shortage']}. Approval required."
        elif kind == "recommendations":
            if start != end:
                raise ValueError("Recommendations cover a single day")
            minutes, duration, turn = (int(params[k]) for k in ("minutes","duration","turnaround"))
            headers = ["Depot", "Schedule", "Demand", "Capacity", "Deficit", "Extra trips", "Extra buses"]
            rows = []
            for r in frame.sort_values("unserved", ascending=False).itertuples():
                calc = capacity(r.predicted, r.trips, r.seats, 0, minutes, duration, turn)
                rows.append([r.depot, r.schedule, r.predicted, r.capacity, r.unserved, r.extra,
                             calc["additional_buses"]])
            note = f"{start}. Ranked by deficit. Minutes open {minutes}, trip {duration}, turnaround {turn}. Check fleet before use."
        else:
            if kind in ("monthly","yearly"):
                frame = frame.copy()
                frame["period"] = frame.date.dt.strftime("%Y-%m" if kind == "monthly" else "%Y")
                keys = ["depot","period"]
            else:
                keys = ["depot","schedule","service"] if kind in ("routes","fleet") else ["depot"]
            headers = [*keys, "Demand", "Capacity", "Unserved", "Extra trips"]
            rows = frame.groupby(keys)[["predicted","capacity","unserved","extra"]].sum().reset_index().values.tolist()
    else:
        raise ValueError("Unknown report")
    # Never interpret a workbook label as an Excel formula or PDF markup.
    rows = [[("'" + x if x.startswith(("=", "+", "-", "@")) else x)
             if isinstance(x, str) else x for x in row] for row in rows]
    dataset = dict(report_type=kind, title=f"Daily {kind} (Synthetic)", subtitle=note,
                   generated_at=registry.now().isoformat(), headers=headers, rows=rows,
                   summary=[("Dataset prefix", info["dataset"][:16]), ("Version", info["version"]),
                            ("Coverage", info["start"]+" to "+info["end"]), ("Model", info["selected"])])
    fmt = params.get("export")
    if not fmt:
        return Response(dataset)
    if fmt not in ("pdf", "xlsx"):
        raise ValueError("Choose pdf or xlsx")
    if fmt == "pdf":
        dataset["rows"] = [[escape(x) if isinstance(x, str) else x for x in row] for row in rows]
    payload = generate_pdf_bytes(dataset) if fmt == "pdf" else generate_excel_bytes(dataset)
    return HttpResponse(payload, content_type="application/pdf" if fmt == "pdf" else
                        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                        headers={"Content-Disposition": f'attachment; filename="{kind}.{fmt}"'})


class DailyView(APIView):
    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        params = request.query_params
        if "status" in params:
            return Response(registry.read("status") if IsSuperAdmin().has_permission(request, self) else {})
        result = registry.summary()
        if not IsSuperAdmin().has_permission(request, self):
            result = {k: v for k, v in result.items() if k in ("active", "routes")}
            for key in ("user", "preview", "filename"):
                result.get("active", {}).pop(key, None)
        if params.get("report") in ("comparison", "validation") and not IsSuperAdmin().has_permission(request, self):
            return Response({"detail": "Administrator required"}, status=403)
        if "schedule" in params and "active" in result and params.get("report", "events") == "events":
            info = result["active"]
            data, events, _ = joblib.load(registry.ROOT / info["dataset"] / "parsed.joblib")
            statuses = {(e["depot"], e["id"]): e["status"] for e in info["events"]}
            info["events"] = analyze(data, events, params["schedule"])
            for e in info["events"]:
                e["status"] = statuses[e["depot"], e["id"]]
        if "report" in params:
            if "active" not in result:
                return Response({"detail": "Train a daily model first"}, status=409)
            try:
                return report(result["active"], params)
            except (ValueError, KeyError, OverflowError) as exc:
                return Response({"detail": str(exc)}, status=400)
        return Response(result)

    def post(self, request):
        body = request.data
        action = body.get("action")
        try:
            if action == "network":
                bundle = registry.load()
                plan = network(bundle, date.fromisoformat(str(body["date"])),
                               *(int(str(body[k])) for k in ("minutes","duration","turnaround","lead")))
                return Response(dict(plan, version=bundle["info"]["version"]))
            if action == "forecast":
                day = date.fromisoformat(str(body["date"]))
                bundle = registry.load()
                result = forecast(bundle, day, body["depot"], body["schedule"])
                result.update(version=bundle["info"]["version"], dataset=bundle["info"]["dataset"],
                              timestamp=registry.now().isoformat(), provenance="Predicted from synthetic data")
                if "trips" in body:
                    fields = ("trips", "seats", "available", "minutes", "duration", "turnaround")
                    result.update(capacity(result["passengers"], *(int(str(body[k])) for k in fields)))
                return Response(result)
            if not IsSuperAdmin().has_permission(request, self):
                return Response({"detail": "Administrator required"}, status=403)
            if action == "upload":
                file = request.FILES["file"]
                if not file.name.lower().endswith(".xlsx") or file.size > 16_000_000:
                    raise ValueError("Choose a daily XLSX pack up to 16 MB")
                return Response(registry.ingest(file.read(), file.name, request.user.pk), status=201)
            if action == "train":
                return Response(registry.retrain(body["dataset"], request.user.pk))
            if action == "rollback" and body.get("version"):
                with registry.exclusive():
                    return Response(registry.activate(body["version"]))
            raise ValueError("Unknown action")
        except BlockingIOError:
            return Response({"detail": "Another import or training run is active"}, status=409)
        except (KeyError, TypeError, BadZipFile, OverflowError):
            return Response({"detail": "Invalid workbook or missing input"}, status=400)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=400)
