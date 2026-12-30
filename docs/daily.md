# Daily demand operations and evaluation

## Start and use

Follow the [project setup](../README.md) for Django, database migrations, demo depots and Flutter. Run Flutter dependency resolution with `flutter pub get`. No new database migration is needed. Use a private, persistent writable volume at `backend/machine_learning/artifacts/daily` on a single Unix host. This directory contains private source workbooks and executable model artifacts. Restrict write access to the application account. Never copy untrusted joblib files there.

1. Sign in as a super administrator. Open Dataset Import → Daily demand. Upload the synthetic XLSX pack (16 MB maximum, 120 MB expanded). Required tabs are 1_Daily_Schedule_Data and 2_Event_Master with headers on row five. The pack is private and excluded from Git.
2. Review the preview, row counts and dates. Choose Train Models. The server records each stage and serializes writes using a file lock. The request runs synchronously and can be polled from a second worker. Successful versions remain available under Version history → Restore.
3. Open Forecast a schedule. Search by schedule, service, depot or endpoint and choose a day beyond coverage. The last recorded trip and seat counts are editable scenario inputs. Enter spare buses, operating minutes, trip minutes and turnaround for capacity estimates.
4. Open Reports and fleet planning for date ranges, depot or schedule filters, network scenarios and PDF or Excel downloads. Open a calendar entry for a comparison. The calendar uses India time. Historical entries are never projected into another year.
5. Keep monthly files in the monthly CSV/XLSX importer. Use the worksheet selector and validation first. Existing keys are skipped and conflicting totals rejected. At least two of total, free and paid are required. Confirm a correction separately before any replacement.

## Daily API

Use existing JWT authentication. All paths below are relative to `/api/daily/`.

| Method | Inputs | Result |
|---|---|---|
| GET | optional schedule | Active model, route options, workbook events and evaluation. Admins also receive import and run history |
| GET | status=1 | Admin training steps and timestamps |
| POST multipart | action=upload, file | Validated daily snapshot, SHA-256 version and preview |
| POST JSON | action=train, dataset | Train the previewed version, validate, persist, reload and forecast before activation |
| POST JSON | action=rollback, version | Restore a completed run |
| POST JSON | action=forecast, date, depot, schedule | Baseline, estimated split and schedule-specific 90th percentile absolute test error |
| POST JSON | action=network, date, minutes, duration, turnaround, lead | Read-only two-depot OR-Tools preview |
| GET | report, optional export=pdf or xlsx | JSON preview or attachment |

Use ISO dates, string schedules and HRH or RMN. For capacity add trips, seats, available, minutes, duration and turnaround to the forecast body. The report names are events, training, backtest, validation, comparison, monthly, yearly, depot, routes, fleet, recommendations and transfers. Validation and comparison require admin access. Supply date and optional inclusive end for future reports (366 days maximum). Filter schedules with depot, schedule and service. Events support year and depot. Recommendations use a single date and minutes, duration, turnaround. Transfers also require lead and cover both depots. Existing bus utilization and monthly exports remain available at the original reporting endpoints.

## Training evidence

See the [52-sheet audit](../DATA_AUDIT.md). The daily series is synthetic throughout. Two monthly uploads reproduce the existing files exactly. Monthly totals overlap daily records and remain separate. Each daily upload is a complete snapshot. Exact duplicate rows are collapsed. Conflicting schedule days, changing route identity, inconsistent counts or missing required values block ingestion. Training requires at least 60 dates and full schedule coverage across dates.

Local run `5943064d508c422c82f2c05e8a0ef59b`, 30 Dec 2026 at 21:56 IST, dataset SHA-256 prefix `8eab67927323aca3`. Event analysis through refitting took 0.992 seconds, excluding workbook parsing. The same data on a different machine will produce a different run ID and duration.

| 2026 period | Schedule days | Purpose |
|---|---:|---|
| Jan 1 – Sep 12 | 36,465 | Fit candidates |
| Sep 13 – Nov 6 | 7,865 | Select by minimum RMSE |
| Nov 7 – Dec 31 | 7,865 | Test winner after fitting through Nov 6 |

| Model and split | MAE | MSE | RMSE | MAPE | R² |
|---|---:|---:|---:|---:|---:|
| Schedule mean, validation | 108.83 | 18,112.99 | 134.58 | 24.16% | 0.8061 |
| Schedule weekday mean, validation | 104.55 | 16,439.61 | 128.22 | 23.35% | 0.8240 |
| Random forest, validation | 100.06 | 16,912.86 | 130.05 | 21.07% | 0.8189 |
| Schedule weekday mean, test | 74.63 | 10,528.93 | 102.61 | 14.80% | 0.8871 |

The forest had lower validation MAE. The weekday mean had lower RMSE and won under the stated rule. The earlier daily run gave the same held-out results. The existing monthly model has different targets and periods, so a direct error ranking would be misleading. The deployed daily model refits all dates. Free ridership is estimated using each schedule's historical share. Paid ridership is the remainder. The error percentile is descriptive, without a guarantee of future coverage. Weather and observed trip outcomes are excluded from daily training.

## Event and fleet interpretation

Each depot's daily totals during a complete event interval are compared to matching weekdays within 42 days either side, excluding all listed events for that depot. Seven-day before and after means can include other events. The difference is event mean minus matched mean. Percentage change divides this difference by the matched mean, with no percentage for zero baselines. The 47 comparable 2026 event-depot pairs (23 HRH, 24 RMN) all increased in this simulation. Changes ranged from 3.29% to 79.57%. The other 46 pairs lack daily coverage. These associations cannot establish causality. One synthetic year provides insufficient evidence to learn repeatable adjustments. The forecast returns a null event adjustment. Legacy festival simulations are separate from the workbook.

Scheduled trips times seats gives service capacity. The positive deficit divided by seats, rounded up, gives extra trips. For operating minutes H, trip duration D and turnaround T, one bus can perform floor((H + T)/(D + T)) trips. Extra vehicles are the difference between rounded-up vehicle counts before and after adding trips. This assumes even spacing. Network previews protect operating service, check spare buses and available drivers, restrict travel to authorized corridors within the lead time and leave unmet needs visible. The seeded fleet is illustrative. Conductors use a driver-count proxy. Verify crew, timetable, peak concurrency, return timing and approval before dispatch. No preview writes a transfer.

## Verification

Run the backend suite with SQLite and a temporary model directory to avoid replacing local monthly artifacts. From backend with the virtual environment active use

```sh
DB_ENGINE=sqlite DJANGO_SETTINGS_MODULE=smart_transport.settings python - <<'PY'
from tempfile import TemporaryDirectory
from django.conf import settings
from django.core.management import execute_from_command_line
with TemporaryDirectory() as directory:
    settings.ML_ARTIFACTS_DIR = directory
    execute_from_command_line(["manage.py", "test"])
PY
STA_DAILY_PACK="/absolute/path/to/private-pack.xlsx" python verify_flutter.py
```

From frontend run `flutter analyze`, `flutter test` and `flutter build web`. The loopback test uses a disposable database and registry. It checks authenticated import, training, inference, network previews, report downloads and simulation isolation. The database row-lock test needs PostgreSQL.
