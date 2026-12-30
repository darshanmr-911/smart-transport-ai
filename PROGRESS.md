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
