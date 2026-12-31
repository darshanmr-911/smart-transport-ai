# Daily demand operations and evaluation

## Start and use

Follow the [project setup](../README.md) for Django, database migrations, demo depots and Flutter. Run Flutter dependency resolution with `flutter pub get`. Apply migration `0003_event_evidence` to create the isolated `WorkbookEvent` and `EventReview` tables (no existing dispatch tables are altered). Use a private, persistent writable volume at `backend/machine_learning/artifacts/daily` on a single Unix host. This directory contains private source workbooks and executable model artifacts. Restrict write access to the application account. Never copy untrusted joblib files there.

1. Sign in as a super administrator. Open Dataset Import → Daily demand. Upload the synthetic XLSX pack (16 MB maximum, 120 MB expanded). Required tabs are 1_Daily_Schedule_Data and 2_Event_Master with headers on row five. Optional auxiliary tabs (`3_Special_Ops_Log`, `4_Schedule_Master`, `5_Fleet_Master`, `6_Depot_Daily_Fleet`, `7_Depot_Distance`, `8_Daily_Context`, `9_Data_Audit`) are joined into immutable `WorkbookEvent` evidence records without adding to passenger sums. The pack is private and excluded from Git.
2. Review the preview, row counts and dates. Choose Train Models. The server records each stage and serializes writes using a file lock. The request runs synchronously and can be polled from a second worker. Successful versions remain available under Version history → Restore.
3. Open Forecast a schedule. Search by schedule, service, depot or endpoint and choose a day beyond coverage. The last recorded trip and seat counts are editable scenario inputs. Enter spare buses, operating minutes, trip minutes and turnaround for capacity estimates.
4. Open **Upcoming Events** to search the workbook calendar, record append-only `EventReview` verification revisions for 2027 (Super Admin only), and run read-only **Explainable Surge Plans** combining the non-event counterfactual baseline (`normal_model`), historical synthetic event associations, smart bus capacity recommendations, and two-depot OR-Tools transfer previews.
5. Open Reports and fleet planning for date ranges, depot or schedule filters, network scenarios, `event_evidence`, and PDF or Excel downloads. Open a calendar entry for a comparison. The calendar uses India time. Historical entries are never projected into another year.
6. Keep monthly files in the monthly CSV/XLSX importer. Use the worksheet selector and validation first. Existing keys are skipped and conflicting totals rejected. At least two of total, free and paid are required. Confirm a correction separately before any replacement.

## Daily API

Use existing JWT authentication. All paths below are relative to `/api/daily/`.

| Method | Inputs | Result |
|---|---|---|
| GET | optional schedule | Active model, route options, workbook events, `evidence` (with `EventReview` revisions) and evaluation. Admins also receive import and run history |
| GET | status=1 | Admin training steps and timestamps |
| POST multipart | action=upload, file | Validated daily snapshot, SHA-256 version, `WorkbookEvent` extraction and preview |
| POST JSON | action=train, dataset | Benchmark `Mean`, `Weekday`, `Ridge`, and `Forest`; fit non-event `normal_model`; validate, persist, reload and forecast before activation |
| POST JSON | action=rollback, version | Restore a completed run |
| POST JSON | action=forecast, date, depot, schedule | Baseline, estimated split and schedule-specific 90th percentile absolute test error |
| POST JSON | action=network, date, minutes, duration, turnaround, lead | Read-only two-depot OR-Tools preview |
| POST JSON | action=event_plan, series, depot, start, end, optional minutes, duration, turnaround, lead | Read-only explainable surge plan using `normal_model`, historical workbook evidence, capacity math, and OR-Tools transfer preview |
| POST JSON | action=review_event, series, year, verification, start, end, source, url (Admin only) | Append-only `EventReview` revision (`Confirmed`, `Tentative`, `Unconfirmed`, `Cancelled`) with `AuditLog` entry |
| GET | report, optional export=pdf or xlsx | JSON preview or attachment |

Use ISO dates, string schedules and HRH or RMN. For capacity add trips, seats, available, minutes, duration and turnaround to the forecast body. The report names are `events`, `event_evidence`, `training`, `backtest`, `validation`, `comparison`, `monthly`, `yearly`, `depot`, `routes`, `fleet`, `recommendations` and `transfers`. Validation and comparison require admin access. Supply date and optional inclusive end for future reports (366 days maximum). Filter schedules with depot, schedule and service. Events and `event_evidence` support year and depot. Recommendations use a single date and minutes, duration, turnaround. Transfers also require lead and cover both depots. Existing bus utilization and monthly exports remain available at the original reporting endpoints.

## Training evidence

See the [52-sheet audit](../DATA_AUDIT.md). The daily series is synthetic throughout. Two monthly uploads reproduce the existing files exactly. Monthly totals overlap daily records and remain separate. Each daily upload is a complete snapshot. Exact duplicate rows are collapsed. Conflicting schedule days, changing route identity, inconsistent counts or missing required values block ingestion. Training requires at least 60 dates and full schedule coverage across dates.

Local run `530a969ad8b64b29b58f0438be724309`, 30 Dec 2026 at 22:41 IST, dataset SHA-256 prefix `8eab67927323aca3`. Event analysis through refitting took 2.121 seconds, excluding workbook parsing. Non-event counterfactual fit used `35,035` schedule-day rows (all event intervals excluded for affected depots). The same data on a different machine will produce a different run ID and duration.

| 2026 period | Schedule days | Purpose |
|---|---:|---|
| Jan 1 – Sep 12 | 36,465 | Fit candidates |
| Sep 13 – Nov 6 | 7,865 | Select by minimum RMSE |
| Nov 7 – Dec 31 | 7,865 | Evaluate all frozen candidates on unseen future block |

| Model and split | MAE | MSE | RMSE | MAPE | R² |
|---|---:|---:|---:|---:|---:|
| Schedule mean, validation | 108.83 | 18,112.99 | 134.58 | 24.16% | 0.8061 |
| Schedule weekday mean, validation | 104.55 | 16,439.61 | 128.22 | 23.35% | 0.8240 |
| Ridge regression, validation | 105.69 | 16,718.42 | 129.30 | 23.83% | 0.8210 |
| Random forest, validation | 100.06 | 16,912.86 | 130.05 | 21.07% | 0.8189 |
| Schedule mean, test | 85.41 | 13,188.01 | 114.84 | 16.67% | 0.8586 |
| Schedule weekday mean (selected), test | 74.63 | 10,528.93 | 102.61 | 14.80% | 0.8871 |
| Ridge regression, test | 83.03 | 11,425.83 | 106.89 | 18.62% | 0.8775 |
| Random forest, test | 72.82 | 10,500.58 | 102.47 | 13.57% | 0.8875 |

The schedule weekday mean had the lowest validation RMSE (`128.22`) and won under the pre-registered selection rule (test RMSE `102.61`, MAE `74.63`, R² `0.8871`). On the held-out test block, Random Forest achieved marginally lower RMSE (`102.47`) and MAE (`72.82`), showing why keeping selection strictly frozen on validation avoids test-set peeking. The deployed daily model refits all dates. Free ridership is estimated using each schedule's historical share. Paid ridership is the remainder. The error percentile is descriptive, without a guarantee of future coverage. Weather and observed trip outcomes are excluded from daily training.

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

## 2027 Event-Based Real-Time Intelligence

Apply migration `0004_event_intelligence_2027` to create the isolated `ManagedCalendarEvent` and `EventFeedSyncLog` tables without altering existing workbook or dispatch records.

### Event Intelligence API (`/api/v2/event-intelligence/`)

| Method | Path | Access | Purpose |
|---|---|---|---|
| `GET` | `/api/v2/event-intelligence/calendar/` | Authenticated | 3-category IST calendar (`confirmed_upcoming`, `ai_estimated`, `historical`) + `archived_manual`, filters (`year`, `historical_year`, `month`, `start_date`, `end_date`, `category`, `depot`, `route`, `verification`, `status`, `search`, `sort`), provenance definitions, and feed connection status |
| `POST` | `/api/v2/event-intelligence/refresh/` | Manager / Admin | Trigger manual refresh against optional `EVENT_FEED_JSON_URL` (logs `DATA_UNAVAILABLE` when unconfigured; preserves last verified records on network failure) |
| `GET` / `POST` | `/api/v2/event-intelligence/manual-events/` | Auth (`GET`) / Manager (`POST`) | List or create manual calendar events (`CONFIRMED` requires `information_source`, valid `source_url`, and `start_date`; defaults to `UNCONFIRMED`) |
| `PATCH` / `DELETE` | `/api/v2/event-intelligence/manual-events/<id>/` | Manager (`PATCH`) / Super Admin (`DELETE ?confirm=true`) | Edit (appending `previous_dates_json` revision snapshot), soft-archive/restore (`is_archived`), or permanently delete manually created events only (immutable workbook records are protected) |
| `GET` / `POST` | `/api/v2/event-intelligence/analysis/` | Authenticated | Full event analysis & AI forecast reusing the trained `Weekday` winner and non-event `normal_model`, Shakthi/Non-Shakthi split, zero-safe capacity math, separate trip vs physical bus counts, OR-Tools inter-depot preview, disclosures, and `?export=pdf\|xlsx` |

### Recurrence Estimation & Verification Policy
- **Dynamic IST classification:** `Upcoming`, `Ongoing`, and `Past` are computed dynamically against current Indian Standard Time.
- **Historical `2_Event_Master` analysis (48 rows, 29 distinct names):**
  - 19 recurring series (both 2025 & 2026): 2 fixed-date (`lunar=N`) projected on identical Gregorian dates, and 17 lunar/changing-date projected as padded YoY-shift date ranges.
  - 10 single-year series labeled **`Awaiting Announcement`** (no fabricated dates or confidence percentages).
- **Mandatory disclaimers:** Unverified estimated dates always display `"AI-Estimated Date — Not Officially Confirmed"`. Unconfigured or unreachable external feeds preserve previously verified data and never overwrite `CONFIRMED` records with unverified estimates.
- **Periodic updates:** Celery task `sync_external_event_feed_task` is scheduled every 6 hours (`crontab(minute=0, hour="*/6")`). Records older than 24 hours without a successful sync are marked `STALE_DATA`.

### Data Provenance Labels & Live Integration Status
All screens expose explicit provenance badges distinguishing: `LIVE_DATA`, `OFFICIAL_DATA`, `HISTORICAL_DATA`, `SOURCE_DERIVED`, `SYNTHETIC_DATA`, `ESTIMATED_DATA`, `AI_PREDICTION`, and `SIMULATED_DATA`. Connection states distinguish `CONNECTED`, `UPDATING`, `DISCONNECTED`, `DATA_UNAVAILABLE`, `STALE_DATA`, and `SIMULATION_MODE`, and the UI refresh timestamp is always separated from the source observation period.

**Implemented vs Proposed Live KSRTC Integrations:**
- *Implemented:* Workbook ingestion, 4-model ML benchmark & forecast, non-event counterfactual surge planner, OR-Tools read-only transfer preview, manual event CRUD/archive/revision workflow, PDF/Excel exports, and clearly labeled simulation mode.
- *Proposed (not currently connected live):* Authorized KSRTC live passenger API, GPS/vehicle tracking, ETM ticketing feed, live depot fleet/dispatch API, live crew availability feed, and an authorized official event announcement JSON feed (`EVENT_FEED_JSON_URL`).

## Annual Event Calendar (2025–2026) Importer & 2027 Conversion

Apply migration `0005_annual_calendar_events` to create `AnnualCalendarImport`, `CanonicalCalendarEvent`, and `HistoricalCalendarOccurrence` without altering existing workbook or dispatch tables.

### Import Command & API Endpoints
- **CLI (idempotent):** `python backend/manage.py import_annual_calendar <path-to-workbook.xlsx> [--actor username] [--target-year 2027]`
- **`GET / POST /api/v2/event-intelligence/import-calendar/`:** List import audits & flagged discrepancies (`GET`), or upload an `.xlsx` annual calendar workbook (`POST` multipart `file`, Manager/Admin).
- **`PATCH /api/v2/event-intelligence/canonical-events/<id>/`:** Confirm, update dates/depots/category/location, archive, or restore a canonical event (Manager/Admin). Setting `CONFIRMED` requires `confirmed_start_date`, `verification_source`, and a valid http/https `verification_url`; prior states are appended to `previous_dates_json` and `verification_history_json`, and subsequent workbook re-imports preserve administrator confirmations.
- **`GET / POST /api/v2/event-intelligence/analysis/`:** Now accepts `canonical_event_id` (alongside `series` and `manual_event_id`) and returns `monthly_historical_context` from `PassengerRecord` (separately labeled `HISTORICAL_DATA` to prevent double counting).

### Normalization, Discrepancy Flagging & DPAR 2027 Verification Policy
- Splits slash-separated monthly cells while preserving single named celebrations containing `&` or `and`.
- Normalizes spelling/capitalization variants across both worksheets (`Harohalli` / `HRH` and `Ramanagara` / `RMN`) into shared canonical identities while keeping distinct local observances separate (e.g., `Hanuma Jayanti` vs `Hanuman Jayanthi`, `Local Maramma Jathres` vs `Kanakapura and Harohalli Maramma Festival`).
- Flags Excel auto-converted date anomalies without discarding the raw value (`Ramanagara` Row `29`: `"Sep-25"` stored as `datetime(2026, 9, 25)` with format `d-mmm` inside the 2025 section, validated as `2025-09`).
- Applies **Government of Karnataka Notification No. DPAR 12 HHL 2026 (21 Nov 2026)** strictly to statewide observances (`19` confirmed). Local Jathres, temple festivals, and district fairs (`25` estimated) are never auto-confirmed from a state holiday list; unconfirmed single-year records (`5`) are grouped under **`Events Awaiting Official Announcement`**.
