# Fleet development checklist
- [x] Recover branch and inspect existing implementation (Phase 6 already committed as aaee9d3)
- [x] Verify backend, delivery and transfer safeguards
- [x] Verify dashboard, API integration and authentication
- [x] Verify map, simulation and manager workflows
- [x] Run scenarios, analysis, tests and builds
- [x] Document operation and limitations

## 2027 Event-Based Real-Time Intelligence Module (`feat/2027-demand-intelligence`)

### Completed Features
- [x] Isolated Django models `ManagedCalendarEvent` (soft-archive, date revision history `previous_dates_json`, optional attendance, audit fields) and `EventFeedSyncLog` (`CONNECTION_STATES`: `CONNECTED`, `UPDATING`, `DISCONNECTED`, `DATA_UNAVAILABLE`, `STALE_DATA`, `SIMULATION_MODE`) with safe migration `0004_event_intelligence_2027`.
- [x] Data-driven event intelligence engine (`backend/transport/event_intelligence.py`, zero hardcoded events): IST dynamic date classification (`Upcoming` / `Ongoing` / `Past`), fixed-date vs lunar/changing-date recurrence estimator, `Awaiting Announcement` fallback for single-year events, and zero fabricated confidence percentages.
- [x] External feed sync framework (`EVENT_FEED_JSON_URL`), Celery periodic task (`sync-external-event-feed` every 6 hours), stale-data warning (>24h), failure preservation, and protection preventing unverified updates from overwriting `CONFIRMED` events.
- [x] Manual event CRUD (`POST`/`PATCH`/`DELETE ?confirm=true`), soft-archive/restore, source citation + URL enforcement for `CONFIRMED` status, and `AuditLog` tracking.
- [x] Event-based AI demand prediction & capacity calculation service reusing the trained `Weekday` winner and non-event `normal_model` counterfactual, Shakthi/Non-Shakthi split, zero-safe capacity math, separate trip vs physical bus counts, OR-Tools inter-depot transfer preview, and formula-injection-safe PDF/Excel export.
- [x] 5 REST endpoints mounted under `/api/v2/event-intelligence/`: `calendar/`, `refresh/`, `manual-events/`, `manual-events/<id>/`, and `analysis/` (`?export=pdf|xlsx`).
- [x] Shared Flutter provenance widgets (`ProvenanceChip` for all 8 provenance classes, `KsrtcLimitationBanner`, `ConnectionStatusStrip` separating UI refresh timestamp vs source observation period).
- [x] New `EventAnalysisDetailScreen` with scenario controls, `fl_chart` Normal vs Event vs Capacity comparison chart, capacity/trips/buses breakdown, transfer preview, schedule table, provenance/uncertainty disclosures, and PDF/Excel downloads.
- [x] Upgraded 3-tab `UpcomingEventsScreen` (`Confirmed Upcoming`, `AI-Estimated 2027`, `Historical (2025–2026)`) with search, status/year/month/date-range/category/depot/route/verification/sort filters, manual CRUD/archive/restore/delete dialogs, exact required warning/empty-state copy, and `NestedScrollView` mobile responsiveness.
- [x] Compact `ConnectionStatusStrip`, `KsrtcLimitationBanner`, and provenance chips integrated into `HomeDashboardScreen`.

### Pending / Future External Integrations (Not Connected Live)
- [ ] Authorized KSRTC live passenger count / ridership API
- [ ] Live GPS / vehicle tracking integration
- [ ] Electronic Ticketing Machine (ETM) data feed
- [ ] Live depot fleet management & dispatch integration
- [ ] Live crew (driver/conductor) availability feed
- [ ] Authorized official event announcement JSON feed (`EVENT_FEED_JSON_URL`)

### Dataset & Historical Event Summary (`2_Event_Master`)
- **Total historical event rows (2025–2026):** `48` (preserved verbatim; never overwritten or deleted)
- **Distinct event names:** `29`
- **Recurring series (both 2025 & 2026):** `19`
  - **Fixed-date (`lunar=N`):** `2` (`Kannada Rajyotsava`, `New Year & Makara Sankranti`)
  - **Lunar / changing-date:** `17` (padded YoY shift date ranges; zero fabricated confidence %)
- **Single-year series (`Awaiting Announcement`):** `10` (grouped naming differences between 2025 & 2026 such as Dasara, Christmas, and Varamahalakshmi are NOT auto-merged)
- **Confirmed upcoming 2027 events (by default):** `0` until verified with an official source citation + URL via `EventReview` or manual verification
- **Official verification sources connected:** None configured (`EVENT_FEED_JSON_URL` unset → `DATA_UNAVAILABLE`)

### Real Model Training & Evaluation Results (Synthetic 2026 Daily Schedule Data)
- Run ID: `530a969ad8b64b29b58f0438be724309` · Dataset SHA-256 prefix: `8eab67927323aca3` · Non-event rows: `35,035`
- **Validation RMSE:** `Weekday` **128.22** (selected) · `Ridge` 129.30 · `Forest` 130.05 · `Mean` 134.58
- **Held-out Test (7,865 schedule days):** `Weekday` (selected) MAE **74.63**, RMSE **102.61**, R² **0.8871** · `Forest` MAE 72.82, RMSE 102.47, R² 0.8875 · `Ridge` MAE 83.03, RMSE 106.89, R² 0.8775 · `Mean` MAE 85.41, RMSE 114.84, R² 0.8586
- All event-based forecasts with estimated dates are explicitly labeled scenario-based and synthetic-trained.

### Verification & Test Results
- **Backend Django tests (`backend/transport/test_event_intelligence.py` + full suite):** `System check identified no issues (0 silenced). Ran 40 tests in 40.833s — OK (skipped=1)` (PostgreSQL-only concurrency lock test skipped on SQLite).
- **Flutter static analysis (`flutter analyze frontend`):** `No issues found!`
- **Flutter widget tests (6 files):** `15/15 passed` (`widget_test.dart`, `daily_test.dart`, `event_intelligence_test.dart`, `smart_transport_v2_test.dart`, `api_session_test.dart`, `theme_contrast_test.dart`), including zero RenderFlex overflow at `360x800` and `1280x900`.
- **Loopback integration (`backend/verify_flutter.py` + `STA_DAILY_PACK=.../source.xlsx`):** `All tests passed!` (28s) — verified JWT refresh, daily train/forecast, `review_event`, `event_plan`, `/v2/event-intelligence/calendar/` (48 historical rows), `/refresh/` (`DATA_UNAVAILABLE`), manual create→edit (revision history)→archive→restore→delete, `/analysis/` JSON + binary PDF (`%P`) & Excel (`PK`), all 13 daily reports × 2 formats, and RCB simulation isolation.

### Individual File-by-File Commits Pushed (`origin/feat/2027-demand-intelligence`)
- `46d0c97` — `backend/transport/models.py`
- `bc60e00` — `backend/transport/migrations/0004_event_intelligence_2027.py`
- `18ffe83` — `backend/transport/event_intelligence.py`
- `cb82525` — `backend/transport/tasks.py`
- `8e30d05` — `backend/smart_transport/celery.py`
- `a3d1a05` — `backend/transport/event_intelligence_views.py`
- `24f64ff` — `backend/transport/urls.py`
- `830e14e` — `backend/transport/test_event_intelligence.py`
- `e001756` — `frontend/lib/core/widgets/provenance_banner.dart`
- `f7171ca` — `frontend/lib/data/services/api_service.dart`
- `129a590` — `frontend/lib/screens/event_analysis_detail_screen.dart`
- `efe4cc4` — `frontend/lib/screens/upcoming_events_screen.dart`
- `9ad2465` — `frontend/lib/screens/home_dashboard_screen.dart`
- `f025495` — `frontend/lib/core/widgets/provenance_banner.dart` (narrow overflow wrap fix)
- `0914719` — `frontend/lib/screens/upcoming_events_screen.dart` (`NestedScrollView` + scrollable empty state fix)
- `3fe46d3` — `frontend/test/event_intelligence_test.dart`
- `81fb21b` — `frontend/test/django_http.dart`
- `3d3ce07` — `PROGRESS.md`
- `ede741b` — `docs/daily.md`
- `6f12620` — `README.md`
- `b73294d` — `frontend/lib/core/theme/app_theme.dart` (chip contrast fix)
- `c4c7d63` — `frontend/test/theme_contrast_test.dart` (chip WCAG checks)

## Annual Event Calendar (2025–2026) → 2027 Upcoming Events Conversion

### Audit Metrics (`Harohalli_Ramanagara_Annual_Calendar_and_Local_Information_Reference_2025_2026 (1).xlsx`)
- **Worksheets analyzed:** `2` (`Harohalli`, `Ramanagara`)
- **Monthly entries analyzed:** `48` (12 × 2 years × 2 depots)
- **Individual events extracted (slash-split, `&`/`and` compounds preserved):** `144`
- **Unique canonical events identified:** `49`
- **Duplicates / spelling variants resolved:** `95`
- **Recurring events (both 2025 & 2026):** `40`
- **Confirmed 2027 events (strictly statewide DPAR 12 HHL 2026):** `19`
- **Estimated 2027 events (local Jathres / temple festivals / district fairs):** `25`
- **Events awaiting official announcement (single-year, unconfirmed):** `5` (`Ashada Shukravara Gowdagere`, `Hanuma Jayanti`, `Local Maramma Jathres`, `Onam`, `Vaikuntha Ekadashi`)
- **Harohalli event count:** `37`
- **Ramanagara event count:** `39`
- **Shared cross-depot event count (`HRH` + `RMN`):** `27` (`37 + 39 - 27 = 49`)
- **Official verification source:** Government of Karnataka Notification No. **DPAR 12 HHL 2026** (21 Nov 2026, `https://dpar.karnataka.gov.in/`). Local Jathres and temple fairs (e.g., `Maha Shivaratri (M.M. Hills)`, `Mysuru Dasara`, `Channapatna Bombe Habba`, `Kabbalamma Festival`, `Harohalli Festival`) are deliberately NOT auto-confirmed from DPAR.
- **Dataset inconsistency flagged:** `1` — `Ramanagara` Row `29`: Excel stored `"Sep-25"` as `datetime(2026, 9, 25)` (`fmt: d-mmm`) inside the 2025 section. Preserved verbatim and validated as `2025-09`.
- **Idempotency check:** `import_annual_calendar` run twice on the real workbook → DB counts remained `1` import, `49` canonical events, `144` historical occurrences.

### Test & Verification Results
- **Backend (`manage.py test transport` on SQLite):** `System check identified no issues (0 silenced). Ran 45 tests in 44.236s — OK (skipped=1)` (PostgreSQL-only concurrency lock test skipped).
- **Flutter static analysis (`flutter analyze frontend`):** `No issues found!`
- **Flutter widget tests (6 files):** `15/15 passed` (including `Events Awaiting Official Announcement` subsection, Row 29 `Date Discrepancy Flagged` badge, `Pick Hypothetical Date`, `Scenario Estimate` badge, `Monthly Historical Demand Context`, and zero overflow at `360x800` & `1280x900`).
- **End-to-end loopback (`verify_flutter.py` with `STA_DAILY_PACK` + `STA_ANNUAL_CALENDAR`):** `00:13 +1: All tests passed!` — verified `POST /import-calendar/` (48/144/49/Row-29), `GET /calendar/?depot=BOTH`, canonical `POST /analysis/` (`monthly_historical_context` included), canonical PDF (`%P`) & XLSX (`PK`) exports, and `PATCH /canonical-events/<id>/` confirmation preserving `previous_dates`.

### Individual File-by-File Commits Pushed (`origin/feat/2027-demand-intelligence`)
- `19df02c` — `backend/transport/models.py`
- `f06bffa` — `backend/transport/migrations/0005_annual_calendar_events.py`
- `4bbb8cd` — `backend/transport/annual_calendar.py`
- `3d4038d` — `backend/transport/management/commands/import_annual_calendar.py`
- `0e4d9f7` — `backend/transport/event_intelligence.py`
- `3da8028` — `backend/transport/event_intelligence_views.py`
- `2020339` — `backend/transport/urls.py`
- `d0c8fd5` — `backend/transport/test_annual_calendar.py`
- `6899211` — `frontend/lib/data/services/api_service.dart`
- `e52992b` — `frontend/lib/screens/event_analysis_detail_screen.dart`
- `74bd4b4` — `frontend/lib/screens/upcoming_events_screen.dart`
- `b3d854b` — `frontend/test/event_intelligence_test.dart`
- `4fe1151` — `backend/transport/annual_calendar.py` (`PassengerRecord.month` field fix)
- `f06a257` — `frontend/test/django_http.dart`
- `e9b942c` — `PROGRESS.md`
- `31d3dbb` — `docs/daily.md`

## Month-Wise 2027 Event Calendar & Live Verification

### HTTP 404 Root Cause & Fix
- **Root cause:** A stale Django `runserver --noreload` process (`PID 60471`, started `22:09` before the new routes existed) was still listening on `127.0.0.1:8000`.
- **Fix:** Stopped `PID 60471` and started a fresh `./dev.sh api` daemon backed by migrated & freshly imported `backend/db.sqlite3`. Verified unauthenticated `GET /api/v2/event-intelligence/calendar/` returns **`HTTP 401`** and JWT-authenticated returns **`HTTP 200`**.

### Refreshed Signed DPAR 12 HHL 2026 Verification & DB Counts
- Verified against the signed 5-page PDF (`https://nkonehrsolutions.com/notifications/holidays/karnataka-2027.pdf`, Notification No. `DPAR 12 HHL 2026`, dated `21 Nov 2026`).
- **Idempotent DB counts (re-imported twice):** `1` import, `51` canonical events (`49` workbook unique + `2` derived statewide `Maha Shivaratri` & `Naraka Chaturdashi`), `144` historical occurrences.
- **Confirmed statewide common observances (`HRH` + `RMN`):** **`23`** (Jan: New Year, Makara Sankranti, Republic Day · Mar: Maha Shivaratri, Ramzan, Holi · Apr: Ugadi, Sri Rama Navami · May: Bakrid, Buddha Poornima · Aug: Varamahalakshmi Vrata, Independence Day, Eid-Milad, Krishna Janmashtami · Sep: Ganesha Chaturthi, Onam, Mahalaya Amavasye · Oct: Ayudha Pooja, Vijayadashami, Naraka Chaturdashi, Deepavali · Nov: Kannada Rajyotsava · Dec: Christmas).
- **Estimated local events (`AI-Estimated Date — Not Officially Confirmed`):** **`24`** (including `Kengal Anjaneya Swamy Festival` Est. 14–20 Jan, `Harohalli Festival` & `SRS Hills Jathre` Est. 10–15 Mar, `M.M. Hills Shivaratri Jathre` Around 6 Mar, `Melukote Vairamudi Jathre` Mar–Apr, `Jagannath Rath Yatra` Jun–Jul, `ISKCON Janmashtami` Aug–Sep, `Mysuru Dasara` Early Oct).
- **Awaiting Official Announcement:** **`4`** (`Ashada Shukravara Gowdagere`, `Hanuma Jayanti`, `Local Maramma Jathres`, `Vaikuntha Ekadashi`).
- **Month-wise 2027 counts (`month_counts`):** Jan `6`, Feb `3`, Mar `7`, Apr `6`, May `3`, Jun `2`, Jul `3`, Aug `6`, Sep `5`, Oct `8`, Nov `3`, Dec `3`.
- **Depot counts (`depot_counts`):** `ALL: 51`, `HRH: 39`, `RMN: 48`, `BOTH: 36`.

### Dual-Depot Predictions & UI Enhancements
- `UpcomingEventsScreen`: added prominent `All Depots` / `Harohalli Depot` / `Ramanagara Depot` filter bar with counts, scrollable `Jan`–`Dec` month selector bar with counts, and month-grouped event headers.
- `EventAnalysisDetailScreen`: added `Available Buses` metric tile and `Depot-Wise Prediction Breakdown (Harohalli vs Ramanagara)` card for shared-depot events.

### Real Test & iOS Simulator Verification
- **Backend (`manage.py test transport`):** `Ran 45 tests in 43.394s — OK (skipped=1)`.
- **Flutter analysis (`flutter analyze frontend`):** `No issues found!`
- **Flutter widget tests (6 files):** `00:05 +15: All tests passed!`
- **Loopback (`verify_flutter.py` with `STA_DAILY_PACK` + `STA_ANNUAL_CALENDAR`):** `00:13 +1: All tests passed!` (`month_counts` len 12, `depot_counts`, `available_buses`, dual-depot `depot_breakdown`).
- **Live API (`curl`):** `Unauth HTTP 401`, `Auth HTTP 200` on `/api/v2/event-intelligence/calendar/`.
- **iOS Simulator (`iPhone 18 Pro`, `31AA55E7-124B-4BBC-AC7E-0E40A17D52D8`):** `✓ Built build/ios/iphonesimulator/Runner.app` (45.5s), installed, launched (`com.example.smartTransportAi`), verified live rendering via screenshot (`UI refreshed: 2026-12-31 00:26`, `Source period: Oct-2026`, crisp chip contrast, provenance badges, zero crash).

### Individual Commits Pushed (`origin/feat/2027-demand-intelligence`)
- `1a761f6` — `backend/transport/annual_calendar.py`
- `a08cd38` — `backend/transport/event_intelligence.py`
- `dfe55dc` — `backend/transport/test_annual_calendar.py`
- `592566b` — `frontend/lib/screens/event_analysis_detail_screen.dart`
- `e33c5e3` — `frontend/lib/screens/upcoming_events_screen.dart`
- `100b6be` — `frontend/test/event_intelligence_test.dart`
- `62d6c87` — `frontend/test/django_http.dart`
- `9e8afaa` — `dev.sh`

## UI Overflow, Theme Contrast, Filters & Event Data Status Fixes

### Root Causes Fixed
1. **RenderFlex Overflows (`234px` & narrow-screen overflows):**
   - `HomeDashboardScreen`: wrapped `Dynamic Fleet Allocation, Reallocation & Simulation Suite`, `AI Transit Intelligence Modules`, and `AI Forecast Snapshot` headers in `Expanded`, constrained `_ModuleGridCard` `chipText` with `Flexible`, compacted `AppBar` logo/actions (`titleSpacing: 4`, 34×34 compact buttons) to eliminate the 12px right overflow at `360x800`, and adjusted narrow-screen grid aspect ratio & padding to eliminate 26 card bottom overflows at `360x800`.
   - `FilterHeaderBar` & `FleetManagementScreen`: replaced `Spacer()` with `Expanded`, stacked the fleet chart title above a `Wrap` of legend dots, and constrained `StatusBadge` safely.
2. **Invisible Chip Labels (`material_ui-1.14.0`):**
   - `RawChip` calls `chipTheme.labelStyle.merge(widget.labelStyle)`, which drops `WidgetStateTextStyle.color` (`null` → invisible white text on unselected chips), while `_ChoiceChipDefaultsM3.color` overrode `selectedColor` with `secondaryContainer` (light pink) when `chipTheme.color` was null, AND `FilterChip` reads `chipTheme.labelStyle` directly when selected instead of `secondaryLabelStyle`.
   - Fixed in `AppTheme` (`lightTheme()` & `darkTheme()`) with explicit `WidgetStateProperty` `color` & `side`, `WidgetStateColor` inside a plain `TextStyle` for `labelStyle`, concrete `secondaryLabelStyle`, and centralized theme-aware chip helpers (`chipBackground`, `chipForeground`, `chipBorder`, `chipLabelStyle`).
3. **Incorrect Event Data Availability & Stale Classification:**
   - `get_feed_status()` (`backend/transport/event_intelligence.py`) now separates `local_database_available`, `local_event_count`, `imported_workbook_available`, `backend_api_connected`, `external_verification_available`, and `live_ksrtc_connected`.
   - Unconfigured `EVENT_FEED_JSON_URL` with local DB events now returns **`LOCAL_AVAILABLE`**, **`stale_warning: false`**, clean user-facing message **`"Event calendar available — external verification unavailable."`**, and puts technical `EVENT_FEED_JSON_URL` details strictly inside `technical_detail`.
   - Added separated `timestamps` (`historical_observation_period`, `dataset_imported_at`, `model_trained_at`, `last_event_verified_at`, `last_external_sync_at`, `ui_refreshed_at`) and exposed `annual_calendar_imports` (with preserved Row 29 discrepancy) in `/api/datasets/provenance/`.
4. **Compact Data Status & Audit UX:**
   - Added `CompactDataStatusBar` (`provenance_banner.dart`) replacing stacked banners on both `HomeDashboardScreen` and `UpcomingEventsScreen`; detailed KSRTC limitations, separated availability indicators, timestamps, expandable **Data Audit Discrepancies** (Ramanagara Row 29 verbatim), and expandable **Administrator Technical Diagnostics** live in the `View Data Information` / `Data Info & Audit` dialog.
   - Reorganized `UpcomingEventsScreen` with an AppBar year selector, `CompactDataStatusBar`, theme-aware horizontally scrollable depot (`All Depots`, `Harohalli`, `Ramanagara`) & month (`All Months`, `January`–`December`) filters, full-width search bar, chronological status chips, and dark-mode badge contrast.

### Verification Results
- **Backend (`manage.py test transport`):** `System check identified no issues (0 silenced). Ran 45 tests in 43.981s — OK (skipped=1)`.
- **Live API (`http://127.0.0.1:8000`):** Verified `GET /api/v2/event-intelligence/calendar/` returns HTTP 200 with `"connection_status": "LOCAL_AVAILABLE"`, `"stale_warning": false`, `"local_event_count": 51`, separated `"timestamps"`, and `depot_counts: {'ALL': 51, 'HRH': 39, 'RMN': 48, 'BOTH': 36}`; verified `GET /api/datasets/provenance/` returns HTTP 200 with `annual_calendar_imports: 1` and `discrepancies: 1`.
- **Flutter static analysis (`flutter analyze frontend`):** `No issues found!`
- **Flutter full test suite (`flutter test`):** **`18/18 All tests passed!`** — includes real rendered `ChoiceChip` & `FilterChip` WCAG ≥ 4.5:1 contrast tests in Light & Dark modes, `LOCAL_AVAILABLE` / `Data Info & Audit` dialog tests, and zero RenderFlex overflow tests on `UpcomingEventsScreen` (`360x800` Light, `390x844` Dark, `1280x900` Light) and `HomeDashboardScreen` (`360x800` Light, `390x844` Dark).
- **iOS Simulator (`iPhone 18 Pro`):** Rebuilt `Runner.app` (26.8s), installed, launched, and visually verified live screenshot — zero overflow stripes, crisp chip contrast, and clean compact `Simulation Mode` card (`Source: Oct-2026`). (Note: app theme switching is controlled by the in-app moon/sun toggle button; Dark mode contrast is verified via widget tests.)

### Individual Commits Pushed (`origin/feat/2027-demand-intelligence`)
- `75de30a` — `backend/transport/event_intelligence.py`
- `5f31637` — `backend/transport/dataset_importer.py`
- `d5abdde` — `backend/transport/test_event_intelligence.py`
- `89d110f` — `frontend/lib/core/theme/app_theme.dart`
- `2015345` — `frontend/lib/core/widgets/provenance_banner.dart`
- `cf54f7d` — `frontend/lib/screens/home_dashboard_screen.dart`
- `68dd9f6` — `frontend/lib/core/widgets/filter_header_bar.dart`
- `610faa4` — `frontend/lib/screens/fleet_management_screen.dart`
- `a20891d` — `frontend/lib/screens/upcoming_events_screen.dart`
- `9b7f593` — `frontend/lib/screens/dataset_import_screen.dart`
- `3aada4e` — `frontend/lib/core/theme/app_theme.dart` (`WidgetStateColor` `FilterChip` contrast fix)
- `f10257f` — `frontend/test/theme_contrast_test.dart`
- `bb383a8` — `frontend/lib/screens/home_dashboard_screen.dart` (compact AppBar & card sizing)
- `26dd055` — `frontend/test/event_intelligence_test.dart`

## Manager Approval & Transfer Tracking Fixes (`feat/2027-demand-intelligence`)

### Root Causes Fixed & Features Added
1. **Excessive Blank Space Below AppBar (Fixed):**
   - Root cause: `TransferApprovalScreen` wrapped `ConstrainedBox` + `SingleChildScrollView` in `Center`, vertically centering the short filter/empty view in the middle of the screen.
   - Fix: Replaced `Center` with `Align(alignment: Alignment.topCenter, ...)` + `RefreshIndicator` + `SingleChildScrollView(physics: AlwaysScrollableScrollPhysics())` so summary counts and lifecycle filters sit immediately below the AppBar.
2. **Responsive AppBar Title & Summary Strip:**
   - Preserved `adaptiveBar(context, ...)` (`bbcd3dc`) with `'Transfer Approvals'` on compact screens (`< 600px`) and `'Manager Approval & Transfer Tracking'` on desktop/web (`>= 600px`).
   - Added real DB `status_counts` and `total_count` in `GET /api/v2/transfers/` (`PENDING_APPROVAL` includes `PROPOSED`) and interactive compact summary cards + horizontally scrollable theme-aware `ChoiceChip` filters for all 9 lifecycle states with matching DB counts beside each label.
3. **Distinct States & All-15-Field Transfer Cards:**
   - Distinct UI states: Loading (`BusLoadingWidget`), Permission error (401/403), Backend connection failure + Retry, Empty DB (`"No transfer proposals available. Run fleet optimization or report a crowd surge to generate transfer recommendations."` + **Run Allocation Engine**, **Report Crowd Surge**, **Refresh Transfers**), and Filter-specific empty (**Show All Transfers** + **Refresh Transfers**).
   - Enriched `serialize_transfer()` with `buses_requested`, `buses_approved`, `capacity_shortage_buses`, `capacity_shortage_pax`, `provenance`, and `provenance_label` (zero migration required). Cards render 1-column on mobile and 2-column on wide web/desktop with expandable **Approval History**.
4. **2027 Event Calendar → OR-Tools Transfer Proposals:**
   - Added `propose_event_transfer()` (`POST /api/v2/event-intelligence/propose-transfer/`, `IsManagerOrAdmin`) linking eligible Harohalli/Ramanagara event forecasts to OR-Tools optimization and `PENDING_APPROVAL` manager approvals (never auto-approved/auto-dispatched, never fabricates proposals on zero shortage, clearly labeled as `AI-Estimated Scenario · Synthetic-Trained Forecast` when estimated).
   - Added `proposeEventTransfer` in `ApiService` and **Submit Transfer Proposal for Approval** + **Open Transfer Approvals** controls on `EventAnalysisDetailScreen`.

### Verification Results
- **Backend Django tests (`manage.py test transport`):** Full suite ran 47 tests (`46` passed before the `depot_code` fix; `transport.test_event_intelligence` re-ran **`6/6 OK in 1.899s`** after the fix; 1 PostgreSQL-only concurrency lock test skipped on SQLite). Covers empty/populated `status_counts`, enriched fields, filtered count preservation, HTTP 400 on invalid `DISPATCH` before approval, RBAC 403 for drivers, zero-shortage handling, and `PENDING_APPROVAL` scenario-labeled OR-Tools proposals.
- **Live API (`http://127.0.0.1:8000`):** Fresh `./dev.sh api` restarted; verified `GET /api/v2/transfers/` returns **`HTTP 200`** with `total_count: 0` and real zero `status_counts`; unauth `POST /api/v2/event-intelligence/propose-transfer/` returns **`HTTP 401`**.
- **Flutter analysis (`flutter analyze frontend`):** `No issues found!`
- **Flutter full test suite (`flutter test`):** **`27/27 All tests passed!`** (including new `transfer_approval_screen_test.dart`: top alignment `< 140px`, responsive titles, empty DB & 3 buttons, filter-specific empty, 403 & connection failures, populated 15-field cards, approval history expansion, Light & Dark mode zero overflow at `360x800`, `390x844`, `1280x900`).
- **Flutter Web build (`flutter build web`):** **`✓ Built build/web`** (43.0s, Wasm dry run succeeded); temporary HTTP server returned `HTTP/1.0 200 OK` (stopped cleanly after check). *Note:* Interactive Chrome DevTools verification could not connect because Chrome remote debugging (`DevToolsActivePort`) is not enabled on this machine.
- **iOS Simulator (`iPhone 18 Pro`):** Rebuilt `Runner.app` (24.3s), installed, launched, and verified live screenshot (untruncated `Smart Transport AI` AppBar, crisp chips, compact `Simulation Mode` card, zero overflow).

### Individual Commits Pushed (`origin/feat/2027-demand-intelligence`)
- `b725964` — `backend/transport/workflow_service.py`
- `dd60ac8` — `backend/transport/operational_views.py`
- `65b852b` — `backend/transport/event_intelligence.py`
- `cf22d10` — `backend/transport/event_intelligence_views.py`
- `6bc5d11` — `backend/transport/urls.py`
- `b435d80` — `backend/transport/event_intelligence.py` (`depot_code` fix)
- `0280690` — `backend/transport/test_workflow_notifications_simulation.py`
- `2d25412` — `backend/transport/test_event_intelligence.py`
- `cf06ef5` — `frontend/lib/data/services/api_service.dart`
- `ec9a92b` — `frontend/lib/screens/transfer_approval_screen.dart`
- `ca64915` — `frontend/lib/screens/event_analysis_detail_screen.dart`
- `3b83918` — `frontend/test/smart_transport_v2_test.dart`
- `cdbd543` — `frontend/test/transfer_approval_screen_test.dart`

## 2026-12-31 — Flutter responsive layout audit

The audit covered 30 screen variants in 29 files. Fixed horizontal rows, rigid card heights, narrow dropdowns, crowded toolbars and controls that consumed the available height in landscape. Dashboard cards grow with content. Filters and results scroll together on short screens. The occupancy display retains 124% for 62 of 50 passengers and caps only the progress bar. Forecast and crowd choices display readable labels and keep API values. Transfer event selection supports search. Crowd connection details remain available in diagnostics.

### Files and scope

- Added `frontend/lib/core/widgets/responsive.dart` with FormColumns, ChoiceField, displayLabel, adaptiveBar and BarAction. Updated bus_loading_widget.dart, filter_header_bar.dart and status_badge.dart in that directory.
- Added `frontend/test/responsive_test.dart` with resize, filter, event search, time selection, dashboard navigation, occupancy and simulation status checks.
- Updated the following files in `frontend/lib/screens` (each name ends in `_screen.dart`). Both high and low demand routes share demand_band_routes.
  - home_dashboard, splash_loading, login, settings, daily, dataset_import, reports
  - demand_prediction, demand_calendar, demand_band_routes, route_analytics, ai_recommendations
  - live_occupancy, live_demand_map, crowd_monitoring, simulation_dashboard, alerts, notification_center
  - fleet_management, depot_management, route_management, bus_allocation, bus_reallocation, allocation_history, transfer_approval
  - upcoming_events, event_analysis_detail, events_festivals, event_management

### Verification through 96592d0

- Flutter dependency resolution succeeded. Analysis reported no issues. All 23 repository tests passed. The phone navigation test opened and returned from 25 dashboard destinations.
- A temporary widget harness replayed local Django responses across 30 screens at widths 320, 360, 375, 390, 430, 600, 768, 1024, 1280, 1440 and 1920. Phone portraits used height 800, the short landscape used 600 × 320 and larger windows used height 720. Both themes and 100% and 150% text gave 1,320 configurations. All 30 tests passed without RenderFlex exceptions after correcting a 10 px overflow in event analysis. The local data snapshot stays outside Git.
- The Flutter HTTP integration test passed against disposable Django data. The iPhone 18 Pro simulator launched and displayed the dashboard. The release web build succeeded with local web resources. Chromium rendered sign-in at widths 320, 390, 600 and 1280. Tested the compact menu, theme toggle, keyboard input, Tab focus and mouse wheel.
- The full navigation pass ran in widget tests. Device and browser checks were smoke tests. Android, native macOS, every role and dialog, live dispatches and production writes remain unverified. No original screenshot files were available for comparison.
- Published 39 individual one-file frontend commits on feat/2027-demand-intelligence from 42fa70f through 96592d0. Concurrent backend changes on this branch are separate from this UI work. No merge to main.
