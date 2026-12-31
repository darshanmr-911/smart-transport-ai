# Dynamic fleet operation

## Apple Silicon setup

Verified toolchain on arm64 includes Python 3.14.0, Django 5.2.20, psycopg 3.3.11, Celery 5.7.0, XGBoost 3.5.0, OR-Tools 9.15.6755, Flutter 3.50.3, Dart 3.14.3, Homebrew 7.0.22 and Git 2.54.0. Use Xcode for macOS. The installed Android command-line toolchain can build the APK.

Run commands from the repository root unless a block changes the directory.

```sh
cd /Users/darshan911icloud.com/Projects/smart-transport-ai
# For a new checkout only
python3 -m venv backend/.venv
backend/.venv/bin/python -m pip install -r backend/requirements.txt
(cd frontend && flutter pub get)
```

### Single-user demo

The existing SQLite database contains 10 depots, 159 routes, 2,607 passenger records and nine profiles. Leave it in place. From the project root, run each line in its own terminal.

```sh
./dev.sh api
./dev.sh macos
```

The launcher selects SQLite unless the shell exports DB_ENGINE. It limits numerical library threads and disables Django's development reloader. Use Chrome instead with `./dev.sh chrome`. The local account selector in debug builds assumes the seed password. Default demo credentials are `superadmin` and `Transport@2026`. Never expose demo accounts to other networks. To test a fresh SQLite database, export `DB_ENGINE=sqlite` and use the database initialization block below.

### PostgreSQL, Redis and background monitoring

These commands assume a new Homebrew PostgreSQL 17 installation with the macOS user as the initial local administrator. Reuse an existing compatible cluster if present. Run the install and database creation commands once.

```sh
brew install postgresql@17 redis
brew services start postgresql@17
brew services start redis
"$(brew --prefix postgresql@17)/bin/createdb" smart_transport_ai
```

Run `./dev.sh services` to start both installed services. Export these variables in **each** terminal for the PostgreSQL stack. Supply the local database password if the server requires one. Django also loads backend/.env, then the root .env. Shell variables take precedence.

```sh
export DB_ENGINE=postgresql DB_FALLBACK_SQLITE=false
export POSTGRES_HOST=127.0.0.1 POSTGRES_PORT=5432
export POSTGRES_DB=smart_transport_ai POSTGRES_USER="$(id -un)"
export POSTGRES_PASSWORD=""
export CELERY_BROKER_URL=redis://127.0.0.1:6379/0
export CELERY_RESULT_BACKEND=redis://127.0.0.1:6379/0
export CELERY_TASK_ALWAYS_EAGER=false
```

**Fresh demo database only.** The workbook loader replaces legacy passenger and occupancy rows. Seeding provisions demo users and sample fleet data. Back up existing data first and use the incremental importer for additions.

```sh
backend/.venv/bin/python backend/manage.py migrate
backend/.venv/bin/python backend/manage.py load_depot_data
backend/.venv/bin/python backend/manage.py seed_transport_network
backend/.venv/bin/python backend/manage.py train_demand_models
```

Run these in separate terminals with the same environment. The worker uses a single process. Only one Beat scheduler should run.

```sh
./dev.sh api
./dev.sh worker
./dev.sh beat
./dev.sh macos
```

Equivalent backend commands from backend/ are given below.

```sh
.venv/bin/python manage.py runserver 127.0.0.1:8000 --noreload
.venv/bin/python -m celery -A smart_transport worker -P solo -c 1 -l info
.venv/bin/python -m celery -A smart_transport beat -l info --schedule .venv/celerybeat-schedule
```

Check [health](http://127.0.0.1:8000/api/health/), [Swagger](http://127.0.0.1:8000/api/docs/) and [OpenAPI](http://127.0.0.1:8000/api/schema/). The default desktop and web base is `http://127.0.0.1:8000/api`. Android emulators use `http://10.0.2.2:8000/api`. Use the following for a USB device with debugging enabled.

```sh
flutter devices
adb reverse tcp:8000 tcp:8000
API_BASE_URL=http://127.0.0.1:8000/api ./dev.sh android DEVICE_ID
```

## Architecture

```mermaid
flowchart LR
  UI[Flutter dashboards] -->|JWT and REST| API[Django REST]
  UI -->|tiles| OSM[OpenStreetMap]
  Files[CSV and Excel] --> Import[Dataset importer]
  Import --> DB[(PostgreSQL)]
  API --> DB
  API --> ML[Demand models]
  ML --> DB
  API --> Solver[OR-Tools SCIP]
  Solver --> Workflow[Transfers and approvals]
  Workflow --> DB
  Workflow --> Inbox[Manager notifications]
  Inbox --> DB
  Inbox -. optional .-> FCM[Firebase HTTP v1]
  Beat[Celery Beat] --> Redis --> Worker[Celery worker]
  Worker --> Solver
  Worker --> Inbox
```

## Entity relationships

```mermaid
erDiagram
  TransportOperator ||--o{ Depot : owns
  Depot ||--o{ DepotDistance : connects
  Depot ||--o{ Route : operates
  Depot ||--o{ Bus : holds
  Depot ||--o{ Driver : assigns
  User ||--o| UserProfile : authorizes
  Depot o|--o{ UserProfile : scopes
  Route ||--o{ BusSchedule : schedules
  Bus o|--o{ BusSchedule : serves
  Driver o|--o{ BusSchedule : operates
  Route ||--o{ PassengerDemand : records
  Route ||--o{ DemandPrediction : forecasts
  Depot o|--o{ Event : hosts
  Event o|--o{ CrowdObservation : contextualizes
  Depot ||--o{ FleetAvailability : snapshots
  Depot ||--o{ BusTransfer : sends
  Depot ||--o{ BusTransfer : receives
  AllocationRecommendation o|--o{ BusTransfer : proposes
  Bus }o--o{ BusTransfer : assigned
  BusTransfer ||--o{ TransferApproval : requires
  BusTransfer o|--o{ AllocationHistory : records
  BusTransfer o|--o{ Notification : triggers
  User ||--o{ Notification : receives
  Notification ||--o{ NotificationDeliveryAttempt : logs
```

The diagram shows key relationships. DatasetImportLog, AuditLog, ModelTrainingHistory and SystemOptimizationSetting store provenance, changes, benchmarks and thresholds. PassengerRecord, DepotFleet and LiveBusOccupancy support the older analytics views.

## API guide

Use JSON under `/api/` and include `Authorization: Bearer <access>` for operational calls. The schema lists 47 paths. Some hand-built response objects have limited schema detail. The examples below use relative URLs with trailing slashes.

| Method and path | Behavior |
| --- | --- |
| POST auth/login/ | Send username and password. Returns user, access and refresh. An optional fcm_device_token registers an externally obtained device token. |
| POST auth/refresh/ | Send refresh. Flutter retries once after a 401 and shares refresh work across simultaneous requests. |
| GET auth/me/ | Current identity, role and assigned depot. |
| GET dashboard/ | Legacy summary with depot, weather, year and month filters. |
| GET or POST v2/depots/, v2/buses/, v2/routes/, v2/events/ | Read inventory or create authorized records. Use PATCH on the individual ID URL for edits. |
| GET v2/map-overview/ | Active routes, depot fleet counts, transfer states and events. |
| GET ml/models/ and POST ml/retrain/ | Inspect results or request manager-authorized training. |
| POST ml/predict/ | Supply route_id, target_date in YYYY-MM-DD format, time_slot, weather and traffic. Set persist to false for a preview. |
| GET routes/demand-band/ | Set band to high or low. |
| POST v2/crowd/ | Submit depot_id, observed_crowd_count, existing_buses, bus_capacity and source. MANUAL_MANAGER can create requests. SIMULATED_REALTIME previews only. |
| POST v2/allocations/optimize/ | Send demands with depot_id, predicted_passengers, bus_capacity, trips_per_bus and existing_buses. Set materialize to false to preview. |
| GET v2/transfers/ and POST v2/transfers/{id}/action/ | Inspect requests or send action, stage and comments. |
| GET v2/notifications/ | Optional unread_only=true. Returns unread_count and up to 60 recent entries. |
| POST v2/notifications/{id}/decision/ | Send APPROVE or REJECT as action on a linked inbox item. Also supports REQUEST_MODIFICATION with modified_buses_count. |
| POST v2/notifications/{id}/read/ or retry/ | Mark a personal item read or retry a failed push. Use v2/notifications/read-all/ for bulk reading. |
| GET v2/allocation-history/ | Recent transfers and audits. |
| POST v2/reallocation/evaluate/ | Evaluate active assignments and return or onward transfer opportunities. |
| GET or POST v2/simulation/ | List depot codes and presets or compute an isolated scenario. |
| GET v2/settings/ | Read configuration. Changes require administrator rights. |
| GET reports/ and reports/export/ | Preview and download legacy PDF or Excel analytics. |

### Simulated match and simultaneous event

Use this POST body with v2/simulation/. Remove parallel_events for the standalone match. The primary event's destination weights are relative. Each extra event uses its own passenger and on-site bus counts and shares the primary service window, capacity, drop rate and donor pool. Times are local, with an earlier end interpreted as the next day.

```json
{
  "preset": "rcb_match",
  "target_depot_code": "CSH",
  "event_location": "Stadium",
  "event_type": "SPORTS_MATCH",
  "event_start_time": "18:00",
  "event_end_time": "23:00",
  "crowd_size": 3000,
  "bus_capacity": 50,
  "available_buses": 35,
  "surplus_buses_override": 25,
  "destination_weights": {"Majestic": 3, "Silk Board": 2, "Banashankari": 1},
  "parallel_events": [
    {"depot_code": "MYS", "label": "Fair", "passengers": 500, "existing_buses": 4}
  ],
  "demand_drop_pct": 65
}
```

The simulator treats crowd size as a scenario input. The four stages model forecast, dispatch, dispersal and post-peak demand. Dispatch deadlines subtract corridor travel time from dispersal. Approval planning adds 15 minutes. The simulator suggests pre-positioning when the lead time exceeds the available window. It sends no operational notifications. Use the manager workflow on a separate demo database to exercise actual transitions.

## Dataset and training

The source workbooks in data/ contain 1,672 Ramanagara and 935 Harohalli monthly rows. Check the provenance response at datasets/provenance/ before interpreting synthetic or reconciled records as measured observations. An accepted CSV header is shown below.

```csv
Division,Travel Date,Schedule,Source,Dest,Bus Type,Women,Paid,Total Passengers,Provenance
Kanakapura,15/11/2026,KKP-901,Kanakapura,Mysuru,Express,1200,800,2000,Actual
```

The importer normalizes column names and dates, derives missing totals when possible, checks duplicates and reports invalid rows. The Flutter screen accepts pasted CSV. POST multipart field file to datasets/import/ for Excel or CSV, or send csv_content and file_name as JSON. Review a dry run before removing the flag.

```sh
backend/.venv/bin/python backend/manage.py import_transport_dataset path/to/data.xlsx --dry-run
backend/.venv/bin/python backend/manage.py train_demand_models
```

Training compares Ridge, Random Forest and XGBoost on chronological periods. Route history, lag features and seasonality inform the baseline. The interval layer applies slot shares, traffic, weather, event and holiday adjustments. Training writes model history and backend/machine_learning/artifacts/best_demand_model.joblib. Only use trusted artifacts. Tests train in temporary storage.

The isolated benchmark trained on April 2025 through June 2026 and evaluated July through October 2026. These errors measure monthly passenger counts. They do not validate event attendance forecasts.

| Model | MAE | RMSE | R² |
| --- | ---: | ---: | ---: |
| XGBoost, selected | 994.69 | 1461.13 | 0.9634 |
| Ridge | 1102.23 | 1476.31 | 0.9626 |
| Random Forest | 1043.93 | 1541.55 | 0.9593 |

## Fleet decisions and manager workflow

Compute required buses separately for each destination by rounding passengers divided by capacity and trips upward. Subtract existing buses with a floor of zero. The SCIP integer solver assigns buses from eligible donors, protects minimum service, considers crew and operator restrictions and penalizes unmet demand by priority. Arc costs incorporate distance, travel time and operating cost. A recommendation is a plan. Operational materialization locks source depots in order, reads reservations and locks eligible physical buses. A concurrent change can reduce the actual assigned quantity.

1. Review the proposed source, receiving location, demand, capacity gap, count, reason and travel estimate. A source depot manager authorizes release and a destination manager accepts intake.
2. Regional approval applies at the configured bus threshold or across regions or operators. Authorized regional and super-admin users can approve all stages. Rejections can trigger an alternative donor plan.
3. After approval use DISPATCH, IN_TRANSIT, ARRIVE and ACTIVATE in order. The workflow records history, bus state changes and notifications.
4. An observation triggers recalculation. Beat evaluates post-peak assignments every 15 minutes. Demand-drop, minimum-duration and cooldown checks protect against repeated moves. Return and onward transfer recommendations require review.

The notification service stores an inbox record and delivery attempts per recipient. A recipient lock serializes deduplication in PostgreSQL. Flutter polls the foreground inbox and dashboard badge every 30 seconds. The map refresh interval is 60 seconds. Beat checks retryable push failures every five minutes. A named HTTP v1 response means Firebase accepted the message. Device receipt remains a separate check.

## Verification on 27 December 2026

```sh
backend/.venv/bin/python backend/manage.py check
backend/.venv/bin/python backend/manage.py makemigrations --check --dry-run
backend/.venv/bin/python backend/manage.py migrate --check
backend/.venv/bin/python backend/manage.py spectacular --validate --file /tmp/transport-schema.yml
(cd backend && .venv/bin/python manage.py test)
backend/.venv/bin/python backend/verify_flutter.py
```

| Check | Result |
| --- | --- |
| Django checks, migrations and OpenAPI validation | Passed. No migration drift. |
| PostgreSQL | 30 tests passed on an isolated PostgreSQL 19 beta instance. Includes two simultaneous allocators. SQLite lacks row locking and skips this test. |
| Flutter | Analyzer clean, five automated tests passed and one live Flutter HTTP client test passed against temporary Django data. |
| Builds | Android debug APK, macOS debug app and web debug bundle built successfully. |
| Mysuru | The optimizer fixture used 10 Kanakapura and 5 Harohalli buses with no remaining shortage. The workflow test exercised approval, dispatch, arrival and post-event evaluation. |
| Stadium | 1,500, 1,000 and 500 passengers require 30, 20 and 10 buses. With 35 present, 25 additional buses covered the preview. A separate operational test approved linked inbox requests. |
| Simultaneous demand | Combined demand required 70 buses with 35 on site. Seven shared transfers left 1,400 passengers waiting. |
| Sudden crowd | 2,000 passengers and 20 buses at 50 seats produced a 20-bus shortage. Preview left records unchanged. A manager report produced notifications and transfers. |

### Build and deploy

```sh
cd frontend
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build macos --debug
flutter build web --debug
```

Outputs relative to frontend/ are build/app/outputs/flutter-apk/app-debug.apk, build/macos/Build/Products/Debug/smart_transport_ai.app and build/web/. For a release configure signing, an HTTPS API and platform permissions first. Pass `--dart-define=API_BASE_URL=https://your-host.example/api` when building. Review Android cleartext settings and use a signed Keychain-capable macOS app. Flutter uses secure storage with a memory-only fallback if the platform rejects persistence. Existing plaintext preference tokens are removed and a fresh sign-in may be required.

For server deployment provision PostgreSQL and Redis with credentials, set DB_FALLBACK_SQLITE=false, DJANGO_DEBUG=false, DJANGO_SECRET_KEY, DJANGO_ALLOWED_HOSTS and DJANGO_CORS_ORIGINS. Set the database and Celery variables from setup. Install backend requirements, run migrate, create a real administrator using createsuperuser and import authorized data. Run manage.py check --deploy and resolve environment warnings. Serve smart_transport.wsgi:application with a production WSGI server behind HTTPS. Use a persistent, restricted model directory shared between API and worker processes. Run one Beat scheduler and the worker separately. Back up the database and model history. Restrict legacy unauthenticated analytics and report reads at the gateway before exposing the service.

### External dependencies and limits

- The desktop, web and Android builds were compiled. Interactive device behavior, production signing and Keychain persistence were not verified.
- Map markers use registered coordinates, predictions and database transfer states. Lines are estimated corridors. No live GPS, CCTV or ticketing feed was verified. OSM tiles require connectivity.
- Redis worker and Beat operation was not verified against a running broker. Celery task logic was tested directly.
- Firebase was tested with mocked transport only. Set FCM_ENABLED=true, FCM_PROJECT_ID and GOOGLE_APPLICATION_CREDENTIALS to a private server-side credential file. Register valid device tokens. Native Flutter Firebase registration and device receipt remain unverified. No credential belongs in the app or Git.
- The calculator uses one shared event window and a post-peak drop. Separate schedules per simultaneous event, live dispatch telemetry and automatic physical bus movement are outside this simulation. The legacy analytics screens retain historical sample periods.

## Intelligent Bus Reallocation

The shared Flutter web and mobile screen uses the JWT-authenticated Django API. Apply migration `0006_route_balance` and use the PostgreSQL, Redis, worker and Beat setup above for coordinated reservations and periodic return checks. SQLite is suitable for a single-user preview. It lacks PostgreSQL row locking.

### Preview and submit

```sh
base=http://127.0.0.1:8000/api/v2
curl -H "Authorization: Bearer $TOKEN" "$base/reallocation/balance/?slot=MORNING_PEAK"
```

`GET /api/v2/reallocation/balance/` accepts optional `date` (YYYY-MM-DD, default server local date), `slot` (FULL_DAY, MORNING_PEAK, MIDDAY, EVENING_PEAK or NIGHT) and `duration` (deployment minutes, default 90, capped at 540 and subject to the configured minimum). Dates outside today use the current fleet for what-if comparisons. Select depot, route and demand status in the client. History spans dates and slots for the selected routes.

`POST /api/v2/reallocation/balance/` accepts the same fields as JSON, for example `{"slot":"EVENING_PEAK","duration":120}`. Managers submit today's entire authorized plan. The server locks depots, recalculates, reserves individual vehicles and drivers, creates pending transfers and notifies managers. A preview reserves nothing. Check the returned plan since demand and fleet availability can change.

- `routes` includes observed counts and provenance, predicted counts and model, event, planning demand, buses, trips, required buses, shortage, surplus, status, capacity, occupancy, unmet passengers and estimated wait. Compare `capacity`, `buses`, `occupancy`, `unmet` and `wait` with their `after_` counterparts. Null occupancy or wait means there is no service capacity to estimate it from.
- `moves` links source and destination route IDs with estimated travel minutes and cost in INR per bus. An empty list can mean no route has safely releasable capacity. Check `after_unmet` even when moves exist.
- `history` lists saved transfers, including approval flags, route names, reason, forecast, travel time, cost, duration and destination occupancy for each individual move. Aggregate route comparisons reflect all moves in that calculation. Pending movements are orange. In subsequent previews reserved outbound vehicles are unavailable and pending inbound buses receive no operational capacity credit until activation.

### Decisions and restoration

Send JSON to `POST /api/v2/transfers/{id}/action/` with the relevant manager's token.

| Body | Effect |
|---|---|
| `{"action":"APPROVE"}` | Record the caller's approval stage. Each involved depot manager must approve. The same depot requires one decision. Regional approval also applies for cross-region moves or when the plan reaches the configured threshold. |
| `{"action":"REJECT"}` | Release the reservation. Refresh the preview for alternatives. |
| `{"action":"REQUEST_MODIFICATION","duration":120}` | Adjust temporary deployment minutes within the shift and restart approvals. Each transfer represents one bus. Reject individual proposals to reduce quantity. |
| `{"action":"DISPATCH"}` | Recheck date, source capacity, route, crew, cooldown and corridor. |
| `{"action":"ARRIVE"}` then `{"action":"ACTIVATE"}` | Record arrival and start the assignment. An intermediate IN_TRANSIT update is optional. |
| `{"action":"CANCEL"}` | Cancel before dispatch. |

Invalid planning windows and unsafe actions return 400. Unauthorized stages return 403. The existing Celery demand monitor expires prior-day pending and approved reservations. After deployment and cooldown, it checks demand again in the original slot. When the receiving route can release the bus and a return crew and corridor are available, it proposes the reverse journey. Approve and execute that transfer to restore the original route. The legacy post-peak evaluator skips these assignments.

### Reading the estimates

- The interval pipeline uses historical workbook models where available and a labeled scheduled-capacity baseline otherwise. Non-simulation upcoming or active events linked to affected routes adjust forecasts by service date. This includes festivals, cricket and public events. The event adjustment is date-based and may extend beyond event hours.
- The latest matching daily or slot observation from historical, ticketing or manual records is shown separately. Monthly totals, simulation and synthetic records cannot populate that field. Planning uses the larger of observation and prediction.
- Capacity uses serviceable assigned vehicles and the lowest active weekday or weekend scheduled trip count, falling back to route trips. The slot share estimates trips with a one-trip minimum. Additional trips are capped by deployment minutes divided by estimated trip minutes. Dispatchers should check departure times and crew rosters. The model does not reschedule individual departures.
- Overcrowded (red) means demand exceeds capacity. Underutilized (green) means demand is at most 70% of positive capacity. Other routes are balanced (blue). The service floor uses the maximum of one bus, route and system minima, and the operator's minimum fraction of scheduled buses. A green route may have no transferable surplus.
- OR-Tools CP-SAT considers shortage, demand, estimated wait, time and cost. Transfers require compatible service and operator, depot reserves, an authorized inter-depot corridor, a driver with remaining shift and a conductor. The wait estimate starts at half the base headway, scales with overload and adjusts for changes in bus count. These projections are planning estimates without live dispatch or queue measurements.

Run `cd backend && .venv/bin/python manage.py test transport.test_balancing`. From `frontend`, run `flutter test test/balance_test.dart` and `flutter test --platform chrome test/balance_test.dart`.

## Smart Route Reallocation

The new dashboard uses `/smart-route-reallocation` in Flutter and a separate authenticated endpoint, `/api/v2/reallocation/routes/`. It shares fleet reservations, the approval and execution API, notifications and the Celery return monitor with Bus Reallocation. Smart route history is selected by the plan ID stored in the existing transfer JSON. No new migration is needed after `0006_route_balance`.

### Review a plan

```sh
base=http://127.0.0.1:8000/api/v2
curl -H "Authorization: Bearer $TOKEN" "$base/reallocation/routes/?slot=MORNING_PEAK&duration=90"
```

GET accepts the same date, slot and duration as the [balance preview](#preview-and-submit). It analyzes active routes across configured depots. Depot and regional managers see proposed moves involving their authorized depots. Depot and route selectors filter the dashboard locally. The review dialog includes the entire authorized plan even when the list is filtered.

| Field | Meaning |
|---|---|
| `as_of` | Calculation time. The client polls every 30 seconds while visible. It does not establish when passengers were observed. |
| `routes` | Demand, capacity, service and comparison fields from the balance preview, plus endpoints, minimum buses, base interval, estimated maximum headway and the next demand check when applicable. |
| `allocations` | One entry per route pair, including nested source and destination summaries, bus count, distance in km, minutes, estimated total cost in INR and reason. Where multiple sources feed one route, its after values already reflect all sources. |
| `moves` | Individual proposed bus movements. |
| `plan_id` | Identity of this preview including underlying bus and driver selections. |
| `history` | Smart route transfers and returns. Each outbound transfer includes its original route comparison in `detail`. Modified duration and individual projections are on the transfer itself. |

### Request approvals

After reviewing the full GET response, POST the same parameters and returned `plan_id` to the same endpoint. Only today's service can be submitted. This example requests reservations and notifies managers.

```sh
curl -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d "{\"slot\":\"MORNING_PEAK\",\"duration\":90,\"plan_id\":\"$PLAN_ID\"}" \
  "$base/reallocation/routes/"
```

The server locks depots in ID order and recomputes the plan. HTTP 409 means the review ID is absent, the plan changed or no moves remain. Refresh and review again. Each bus receives a pending transfer. No bus changes route on submission. Use the existing [transfer actions](#decisions-and-restoration) for approval, rejection, duration modification and dispatch. Inter-depot moves require both depot managers. Celery checks temporary assignments after their duration and cooldown and recommends a separately approved return when capacity allows.

### Planning assumptions

Smart routes classify positive capacity at or below 80% occupancy as underutilized. Above 100% is overcrowded. Other routes are balanced. A safe release must preserve the configured service floor, observed or predicted demand and a forecast for the next service window. Night and full-day plans look ahead to the following morning using that day's weekday or weekend schedule. The estimated maximum headway scales the base interval by scheduled buses divided by the protected fleet, with a lower bound of the base interval. This estimate does not guarantee individual departures.

CP-SAT favors larger surpluses, shorter transfers and lower costs alongside destination urgency. Origin separation provides a distance floor when greater than the depot corridor distance. Actual dispatch times, vehicle positions and driver shifts depend on local records. A missing matching observation stays unavailable. The existing prediction pipeline uses a scheduled-capacity estimate for routes without historical model coverage. Temporary assignments and return recommendations still require human execution.

Run `cd backend && .venv/bin/python manage.py test transport.test_balancing`. In `frontend`, run `flutter test` and `flutter test --platform chrome test/smart_routes_test.dart test/notification_heading_test.dart`.
