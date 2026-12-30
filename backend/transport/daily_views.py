"""Daily model, schedule planning and dataset-derived event API."""
from datetime import date
from zipfile import BadZipFile
from xml.sax.saxutils import escape

from django.http import HttpResponse
from rest_framework.response import Response
from rest_framework.views import APIView

from machine_learning.daily import capacity, forecast
from . import daily_registry as registry
from .permissions import IsSuperAdmin, IsAuthenticatedRole
from .reports import generate_excel_bytes, generate_pdf_bytes


def report(info, params):
    kind = params["report"]
    if kind == "events":
        headers = ["Event", "Depot", "Start", "End", "Normal/day", "Event/day", "Change %"]
        rows = [[escape(e["name"]).lstrip("=+-@"), e["depot"], e["start"], e["end"],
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
    else:
        raise ValueError("Unknown report")
    dataset = dict(report_type=kind, title=f"Daily {kind} (Synthetic)", subtitle=note,
                   generated_at=registry.now().isoformat(), headers=headers, rows=rows,
                   summary=[("Dataset prefix", info["dataset"][:16]), ("Version", info["version"]),
                            ("Coverage", info["start"]+" to "+info["end"]), ("Model", info["selected"])])
    fmt = params.get("export")
    if not fmt:
        return Response(dataset)
    if fmt not in ("pdf", "xlsx"):
        raise ValueError("Choose pdf or xlsx")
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
        if "report" in params:
            if "active" not in result:
                return Response({"detail": "Train a daily model first"}, status=409)
            try:
                return report(result["active"], params)
            except ValueError as exc:
                return Response({"detail": str(exc)}, status=400)
        return Response(result)

    def post(self, request):
        body = request.data
        action = body.get("action")
        try:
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
