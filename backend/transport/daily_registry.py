"""Atomic single-host registry for the daily simulation, shared by Django workers."""
import fcntl
import json
import re
from contextlib import contextmanager
from datetime import date, datetime, timedelta
from pathlib import Path
from uuid import uuid4
from zoneinfo import ZoneInfo

import joblib

from machine_learning import daily
from . import event_evidence
from .models import WorkbookEvent

ROOT = Path(daily.__file__).parent / "artifacts" / "daily"


def now():
    return datetime.now(ZoneInfo("Asia/Kolkata"))


@contextmanager
def exclusive():
    ROOT.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (ROOT / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def write(name, value):
    temp = ROOT / "pending"
    temp.write_text(json.dumps(value, allow_nan=False))
    temp.replace(ROOT / name)


def read(name):
    path = ROOT / name
    return json.loads(path.read_text()) if path.exists() else {}


def ingest(raw, filename, user):
    with exclusive():
        data, events, info = daily.parse(raw)
        info.update(filename=filename, imported=now().isoformat(), user=user,
                    event_count=len(events))
        event_evidence.extract(raw, data, events, info)
        version = info["dataset"]
        folder = ROOT / version
        folder.mkdir(exist_ok=True)
        (folder / "source.xlsx").write_bytes(raw)
        data.to_csv(folder / "clean.csv", index=False)
        joblib.dump((data, events, info), folder / "parsed.tmp")
        (folder / "parsed.tmp").replace(folder / "parsed.joblib")
        write(f"import-{uuid4().hex}.json", info)
        write("current", info)
        return info


def load(version=None):
    version = version or read("active").get("version")
    if not version or not re.fullmatch("[a-f0-9]{32}", str(version)):
        raise ValueError("No validated daily model selected")
    path = ROOT / f"{version}.joblib"
    if not path.is_file() or read(f"run-{version}.json").get("state") != "Completed":
        raise ValueError("Version unavailable")
    return joblib.load(path)


def activate(version):
    bundle = load(version)
    write("active", {"version": bundle["info"]["version"]})
    return bundle["info"]


def retrain(dataset, user):
    with exclusive():
        current = read("current")
        if not dataset or dataset != current.get("dataset"):
            raise ValueError("Refresh the dataset preview before training")
        version = uuid4().hex
        run = dict(version=version, dataset=dataset, user=user, started=now().isoformat(),
                   steps=[])

        def progress(state):
            run["state"] = state
            run["steps"].append([state, now().isoformat()])
            write(f"run-{version}.json", run)
            write("status", run)

        progress("Pending")
        try:
            progress("Loading datasets")
            data, events, info = joblib.load(ROOT / dataset / "parsed.joblib")
            progress("Validating datasets")
            if info["dataset"] != dataset or len(data) != info["rows"]:
                raise ValueError("Import metadata mismatch")
            progress("Preprocessing")
            data = data.sort_values(["date", *daily.KEY])
            source_path = ROOT / dataset / "source.xlsx"
            if (
                source_path.is_file()
                and (
                    not WorkbookEvent.objects.filter(dataset=dataset).exists()
                    or "coverage" not in info
                )
            ):
                event_evidence.extract(source_path.read_bytes(), data, events, info)
            info["version"] = version
            bundle = daily.train(data, events, info, progress)
            progress("Saving model")
            path = ROOT / f"{version}.joblib"
            joblib.dump(bundle, path)
            restored = joblib.load(path)
            route = restored["routes"].iloc[0]
            daily.forecast(restored, date.fromisoformat(info["end"]) + timedelta(days=1),
                           route.depot, route.schedule)
            run.update(selected=info["selected"], test=info["test"], periods=info["periods"])
            progress("Completed")
            return activate(version)
        except Exception:
            progress("Failed")
            raise


def summary():
    result = dict(current=read("current"), status=read("status"),
                  history=[read(p.name) for p in sorted(ROOT.glob("run-*.json"),
                           key=lambda p: p.stat().st_mtime, reverse=True)[:20]],
                  imports=[read(p.name) for p in sorted(ROOT.glob("import-*.json"),
                           key=lambda p: p.stat().st_mtime, reverse=True)[:20]])
    if read("active"):
        bundle = load()
        result["active"] = bundle["info"]
        dataset_id = bundle["info"]["dataset"]
        source_path = ROOT / dataset_id / "source.xlsx"
        if not WorkbookEvent.objects.filter(dataset=dataset_id).exists() and source_path.is_file():
            try:
                parsed_path = ROOT / dataset_id / "parsed.joblib"
                if parsed_path.is_file():
                    data, events, _ = joblib.load(parsed_path)
                    event_evidence.extract(source_path.read_bytes(), data, events, result["active"])
            except Exception:
                pass
        today = now().date().isoformat()
        for e in result["active"]["events"]:
            e["status"] = ("Past" if e["end"] < today else
                           "Upcoming" if e["start"] > today else "Ongoing")
        cols = [*daily.KEY, "origin", "destination", "service", "seats", "trips"]
        result["routes"] = bundle["routes"][cols].to_dict("records")
        result["evidence"] = event_evidence.evidence_snapshot(dataset_id)
    return result
