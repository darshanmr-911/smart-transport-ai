"""Daily model, schedule planning and dataset-derived event API."""
from datetime import date
from hashlib import sha256
from zipfile import BadZipFile
from xml.sax.saxutils import escape

from django.core.exceptions import ValidationError
from django.http import HttpResponse
from rest_framework.response import Response
from rest_framework.views import APIView

import joblib
from machine_learning.daily import analyze, capacity, forecast
from .daily_plans import event_plan, network, schedule_days
from . import daily_registry as registry
from . import event_evidence
from .permissions import IsSuperAdmin, IsAuthenticatedRole
from .reports import generate_excel_bytes, generate_pdf_bytes


def _series_key(name):
    return sha256(" ".join(str(name).casefold().split()).encode()).hexdigest()


def report(info, params):
    kind = params["report"]
    if kind == "events":
        evidence_rows = {
            item["series"]: item
            for item in event_evidence.evidence_snapshot(info["dataset"])
        }
        next_year = str(int(info["end"][:4]) + 1)
        headers = [
            "Event", "Depot", "Start", "End", "Normal/day", "Event/day",
            "Change %", "Overlaps", "Source Ref", f"{next_year} Verification",
        ]
        rows = []
        for e in info["events"]:
            if params.get("depot", e["depot"]) != e["depot"]:
                continue
            if params.get("year", e["start"][:4]) != e["start"][:4]:
                continue
            s_key = _series_key(e["name"])
            ev_item = evidence_rows.get(s_key, {})
            rev = (ev_item.get("latest_reviews") or {}).get(next_year)
            ver_label = (
                f"{rev['verification']} ({rev['start']} to {rev['end']})"
                if rev and rev.get("start") and rev.get("end")
                else (rev["verification"] if rev else "Unconfirmed")
            )
            source_ref = ""
            overlaps_text = ""
            for occ in ev_item.get("occurrences") or []:
                if occ.get("source_id") == e.get("id"):
                    source_ref = occ.get("source") or ""
                    for det in occ.get("details") or []:
                        if det.get("depot") == e["depot"]:
                            overlaps_text = ", ".join(det.get("overlaps") or [])
                            break
                    break
            rows.append([
                e["name"],
                e["depot"],
                e["start"],
                e["end"],
                *[round(e[k], 2) if e.get(k) is not None else "Unavailable"
                  for k in ("normal", "observed", "percent")],
                overlaps_text or "None",
                source_ref or "2_Event_Master",
                ver_label,
            ])
        note = "Matched non-event weekdays within six weeks. Overlapping events may confound changes."
    elif kind == "event_evidence":
        snapshot = event_evidence.evidence_snapshot(info["dataset"])
        headers = [
            "Event", "Depot", "Start", "End", "Source Ref", "Change %",
            "Overlaps", "Special Ops", "Min Spares", "Transfer Min",
            "Review Year", "Verification", "Review Source",
        ]
        rows = []
        for item in snapshot:
            latest_reviews = item.get("latest_reviews") or {}
            rev_years = sorted(latest_reviews.keys())
            latest_yr = rev_years[-1] if rev_years else ""
            latest_rev = latest_reviews.get(latest_yr) if latest_yr else None
            for occ in item.get("occurrences") or []:
                for det in occ.get("details") or []:
                    if params.get("depot") and det.get("depot") != params["depot"]:
                        continue
                    if params.get("year") and str(occ.get("start", ""))[:4] != params["year"]:
                        continue
                    rows.append([
                        item.get("name") or "",
                        det.get("depot") or "",
                        occ.get("start") or "",
                        occ.get("end") or "",
                        occ.get("source") or "",
                        round(det["percent"], 2) if det.get("percent") is not None else "Unavailable",
                        ", ".join(det.get("overlaps") or []) or "None",
                        len(det.get("operations") or []),
                        det["min_spares"] if det.get("min_spares") is not None else "—",
                        det["transfer_minutes"] if det.get("transfer_minutes") is not None else "—",
                        latest_yr or "—",
                        (
                            f"{latest_rev['verification']} r{latest_rev['revision']} "
                            f"({latest_rev['start']}–{latest_rev['end']})"
                            if latest_rev and latest_rev.get("start")
                            else (f"{latest_rev['verification']} r{latest_rev['revision']}" if latest_rev else "Unconfirmed")
                        ),
                        latest_rev["source"] if latest_rev else "—",
                    ])
        note = "Immutable workbook event evidence joined with auxiliary tabs (never summed as passengers) and append-only EventReview decisions."
    elif kind == "training":
        headers = ["Model", "Split", "MAE", "MSE", "RMSE", "MAPE %", "R squared"]
        rows = [[name, "Validation", *[metrics[k] for k in ("mae", "mse", "rmse", "mape", "r2")]]
                for name, metrics in info["validation"].items()]
        test_candidates = info.get("test_candidates")
        if test_candidates:
            for name, metrics in test_candidates.items():
                rows.append([name, "Test", *[metrics[k] for k in ("mae", "mse", "rmse", "mape", "r2")]])
        else:
            rows.append([info["selected"], "Test", *[info["test"][k] for k in ("mae", "mse", "rmse", "mape", "r2")]])
        note = (
            f"Lowest validation RMSE wins. Test metrics apply only to synthetic schedule days. "
            f"Non-event planning rows: {info.get('normal_rows', 0)}."
        )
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
                            ("Coverage", info["start"]+" to "+info["end"]), ("Model", info["selected"]),
                            ("Non-event rows", str(info.get("normal_rows", 0)))])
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
            result = {k: v for k, v in result.items() if k in ("active", "routes", "evidence")}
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
            if action == "event_plan":
                bundle = registry.load()
                start_d = date.fromisoformat(str(body["start"]))
                end_d = date.fromisoformat(str(body.get("end") or body["start"]))
                plan = event_plan(
                    bundle,
                    series=body["series"],
                    depot=body["depot"],
                    start=start_d,
                    end=end_d,
                    minutes=int(str(body.get("minutes", 840))),
                    duration=int(str(body.get("duration", 90))),
                    turnaround=int(str(body.get("turnaround", 10))),
                    lead=int(str(body.get("lead", 60))),
                )
                return Response(plan)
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
            if action == "review_event":
                active_info = registry.summary().get("active") or registry.read("current")
                dataset_id = body.get("dataset") or active_info.get("dataset")
                if not dataset_id:
                    raise ValueError("No active daily dataset available for event review")
                review = event_evidence.record_review(
                    dataset=dataset_id,
                    series=body["series"],
                    year=body["year"],
                    verification=body["verification"],
                    start=body.get("start"),
                    end=body.get("end"),
                    source=body["source"],
                    url=body["url"],
                    reviewer=getattr(request.user, "username", None) or "admin",
                )
                return Response(review, status=201)
            raise ValueError("Unknown action")
        except BlockingIOError:
            return Response({"detail": "Another import or training run is active"}, status=409)
        except ValidationError as exc:
            msg = "; ".join(exc.messages) if hasattr(exc, "messages") else str(exc)
            return Response({"detail": msg}, status=400)
        except (KeyError, TypeError, BadZipFile, OverflowError):
            return Response({"detail": "Invalid workbook or missing input"}, status=400)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=400)
