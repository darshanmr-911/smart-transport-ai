# Smart Transport AI

## Smart Route Reallocation

Open **Smart Route Reallocation** in the Flutter web or mobile dashboard to compare all configured active routes. **Overcrowded Routes** and **Underutilized Routes** show demand and capacity. **Recommended Transfers** groups proposed buses by source and destination. Open **View Allocation Details** to check the full network plan before requesting approval. **Before and After Analysis**, **Active Reallocations** and **Reallocation History** show projected effects and execution progress.

The screen refreshes every 30 seconds while visible. Counts depend on available source records. The sample network uses modeled demand and configured fleet data. See the [route API, assumptions and approval workflow](docs/fleet.md#smart-route-reallocation). Existing Bus Reallocation, corridor optimization and manager notifications remain available.

## Intelligent Bus Reallocation

Open **Bus Reallocation** on Flutter web or mobile to compare Harohalli and Ramanagara routes. Select a date and service window, review unmet demand and proposed moves, then submit today's network plan for depot approval. The depot, route and demand status filters narrow the display. Submission recalculates the entire authorized network. **Post-peak monitor & home return** opens the existing monitor.

Run `backend/.venv/bin/python backend/manage.py migrate` before starting the API and restart Celery worker and Beat for return checks. See the [fleet balancing API and assumptions](docs/fleet.md#intelligent-bus-reallocation) before using the estimates. The sample fleet and modeled demand do not establish real-time service availability.

## Daily demand, 2027 event intelligence, and planning

Open **Dataset Import → Daily demand** for administrator upload, 4-model training (`Mean`, `Weekday`, `Ridge`, `Forest`) and rollback. Open **Upcoming Events** to browse the **3-tab IST Event Calendar** (**Confirmed Upcoming**, **AI-Estimated 2027**, **Historical 2025–2026**), filter by search/status/year/month/date-range/category/depot/route/verification/sort, manage manual events (add/edit with date revision history, soft-archive/restore, and Admin-only delete), record append-only `EventReview` 2027 date verifications, and open the **Event Analysis & Forecast** screen (`EventAnalysisDetailScreen`) with a Normal vs Event vs Capacity `fl_chart` comparison, separate trip vs physical bus counts, OR-Tools inter-depot transfer preview, provenance badges, and PDF/Excel report exports.

All screens clearly distinguish **Historical**, **Official**, **Source-Derived**, **Synthetic**, **Estimated**, **AI Prediction**, **Simulated**, and **Live** data. Live KSRTC passenger counts, GPS tracking, ETM ticketing, live fleet/dispatch, live crew availability, and external official event feeds (`EVENT_FEED_JSON_URL`) are **not currently connected live**; the dashboard displays explicit unavailable/simulation banners and separates UI refresh timestamps from source observation periods.

The daily workflow uses Django, pandas, scikit-learn, OR-Tools, Celery, and Flutter, reusing existing JWT roles and report generators (including `event_evidence` and `event_analysis` PDF/Excel exports).

The [dataset audit](DATA_AUDIT.md) covers 52 worksheets. Both monthly uploads duplicate the repository history. Keep the 2,607 monthly observations separate from the private pack of 52,195 synthetic schedule days. Auxiliary workbook tabs (`3_Special_Ops_Log`, `4_Schedule_Master`, `5_Fleet_Master`, `6_Depot_Daily_Fleet`, `7_Depot_Distance`, `8_Daily_Context`, `9_Data_Audit`) are joined into immutable `WorkbookEvent` evidence records without inflating passenger totals. Its 48 event intervals end in 2026; unconfirmed 2027 recurrence references stay separated from verified `EventReview` dates.

The schedule weekday average won on validation RMSE (`128.22`). On 7,865 held-out synthetic schedule days it achieved MAE `74.63`, RMSE `102.61`, and R² `0.8871` (compared alongside `Mean`, `Ridge`, and `Forest` on the frozen validation split). These errors describe simulated demand. Baseline daily forecasts omit unvalidated festival adjustments, while read-only surge plans clearly label synthetic historical event associations. See the [training evidence, API and setup](docs/daily.md) for the full 4-model comparison, event analysis, capacity formulas, verification workflow, and test commands.

## Dynamic fleet optimization

The Flutter client includes the original eight modules and sixteen fleet, demand and administration modules. Django serves forecasts, simulation, approval requests and notification history. See [the operator and developer guide](docs/fleet.md) for setup, architecture, ER diagram, API examples, deployment, test results and limitations.

After setting up and seeding a local SQLite database, use the development launcher. Open two terminals in the project root.

```sh
# Terminal 1
./dev.sh api
# Terminal 2
./dev.sh macos
```

Use the debug login selector on a local demo database only. Start with Simulation to explore a crowd change without writing operational transfers.

## Original analytics modules

Smart Transport AI is a full-stack public transit intelligence platform built for **Ramanagara** and **Harohalli** KSRTC depots. It combines a **Django + Django REST Framework + Scikit-Learn** backend with a responsive **Flutter (Material 3, Android & Web)** frontend to forecast route-level ridership (Shakthi vs Non-Shakthi), model festival and weather surges, simulate bus occupancy, generate automatic operational alerts, recommend extra bus allocations and inter-depot bus transfers, and export formatted **PDF** and **Excel** reports.

---

## Workspace Structure

```text
smart-transport-ai/
├── data/
│   ├── Ramanagara_Depot_Monthly_Passenger_Data_Apr2025_Oct2026.xlsx   # 19 months, 88 routes, 1,672 rows
│   └── Harohalli_Depot_Monthly_Passenger_Data_Apr2025_Aug2026.xlsx    # 17 months, 55 routes,   935 rows
├── backend/                                                           # Django + DRF backend
│   ├── manage.py
│   ├── requirements.txt
│   ├── smart_transport/                                               # Django project settings & root URLs
│   ├── machine_learning/                                              # Demand forecasts, event surge & fleet allocation engine
│   └── transport/                                                     # Models, API views, PDF/Excel reports
└── frontend/                                                          # Flutter Material 3 App (Android & Web)
    ├── pubspec.yaml
    ├── lib/
    │   ├── core/                                                      # Theme, formatters, reusable badges & filters
    │   ├── data/services/                                             # REST API client
    │   ├── providers/                                                 # Global depot, weather & period state
    │   └── screens/                                                   # Home dashboard + 8 transit intelligence modules
    └── test/
```

---

## Datasets Overview (2,607 Total Records)

| Depot | Time Span | Scheduled Routes | Total Rows | Service Types |
| :--- | :--- | :---: | :---: | :--- |
| **Ramanagara** | Apr 2025 – Oct 2026 (19 months) | 88 | 1,672 | Express, Ordinary, City, Ashwamedha |
| **Harohalli** | Apr 2025 – Aug 2026 (17 months) | 55 | 935 | Express, Ordinary |
| **Combined** | **Apr 2025 – Oct 2026** | **143** | **2,607** | **Intra-State & Inter-State** |

Each row captures `Month`, `Year`, `Month_No`, `SI_NO`, `SCCH_NO`, `From`, `To`, `Route`, `Service_Type`, `Inter_Intra`, `Shakthi` (women free-travel scheme ridership), `Non_Shakthi` (paid ridership), `Total`, `Route_Group` / `Event_Group`, `Festivals_Events`, and `Data_Type`.

---

## Core Capabilities

1. **Monthly Passenger Demand Calendar:** 12-month forecast grid with interactive month selection, `fl_chart` daily demand bars (peak days highlighted), **Shakthi vs Non-Shakthi** pie distribution, available depot buses, and additional buses needed.
2. **Legacy festival scenarios:** Simulates ridership surge %, affected routes, and extra bus requirements for **Mysuru Dasara & Bombe Habba**, **Deepavali**, **Ugadi**, **Makara Sankranti**, **Christmas**, **New Year**, **Bengaluru & Ramanagara Karaga**, **Harohalli & Kanakapura Maramma Jathre**, and **University/Inter-College Sports Events**.
3. **Route-Wise Demand Prediction:** Per-route AI forecasts classified with `Low`, `Medium`, `High`, and `Very High` badges, filterable by depot, service type, demand level, and route search.
4. **Depot Fleet Management:** Tracks `Total`, `Operating`, `Available`, `Maintenance`, `Breakdown`, and `Reserved` buses alongside a visual chart comparing deployable fleet capacity against AI-predicted peak bus requirements.
5. **AI Allocation & Inter-Depot Transfers:** Prioritized extra-bus route recommendations (`Priority 1 - Critical` to `Priority 3 - Moderate`) plus tactical inter-depot bus transfer plans between **Harohalli** and **Ramanagara**.
6. **Live Crowd & Occupancy Monitoring:** Simulated 50-seat capacity tracking (`Normal`, `High`, `Overloaded`) with a one-click **Simulate Live Crowd** telemetry refresh endpoint.
7. **Weather-Based Demand Adjustment:** Global weather selector (`Normal`, `Heavy Rain`, `Extreme Heat`, `Bad Weather`) dynamically adjusting ridership predictions, turnaround penalties, and expected route delay warnings.
8. **Automatic Operational Alerts:** Auto-generated alerts when predicted demand exceeds operating capacity, live buses exceed 50-passenger capacity, major festivals approach, or severe weather is active.
9. **Downloadable PDF & Excel Reports:** Export **Monthly**, **Yearly**, **Peak-Day**, **Route-Wise**, and **Bus Utilization** reports as styled **PDF** (`reportlab`) and **Excel `.xlsx`** (`openpyxl`) files with live in-app preview tables.

---

## Prerequisites

- **Python** 3.11+ (tested with Python 3.14)
- **Flutter SDK** 3.x+ (with Web / Chrome and/or Android SDK)

---

## 1. Backend Setup & Run Instructions (`backend/`)

From the repository root:

```bash
# 1. Create and activate the virtual environment inside backend/.venv
python3 -m venv backend/.venv
source backend/.venv/bin/activate

# 2. Install Python dependencies
pip install -r backend/requirements.txt

# 3. Use SQLite for a single-user demo
export DB_ENGINE=sqlite
# Apply migrations
python backend/manage.py migrate

# 4. Fresh demo database only. Loading replaces passenger and occupancy rows.
python backend/manage.py load_depot_data
python backend/manage.py seed_transport_network
python backend/manage.py train_demand_models

# 5. Start the Django REST API server on port 8000
python backend/manage.py runserver 127.0.0.1:8000
```

### Verify Backend Health & Unit Tests

```bash
python backend/manage.py check
python backend/manage.py test transport
curl http://127.0.0.1:8000/api/health/
```

---

## 2. REST API Endpoints Reference

Base URL: `http://127.0.0.1:8000/api` (or `http://10.0.2.2:8000/api` from Android Emulator)

| Method | Endpoint | Description |
| :---: | :--- | :--- |
| `GET` | `/api/health/` | Service health check |
| `GET` | `/api/dashboard/?depot=All&weather=Normal&year=2026&month=10` | Executive KPIs & weather advisory |
| `GET` | `/api/calendar/?depot=All&weather=Normal&year=2026&month=10` | 12-month grid + selected month daily & Shakthi breakdown |
| `GET` | `/api/events/?depot=All&weather=Normal&year=2026` | Festival & event surge % + extra bus recommendations |
| `GET` | `/api/routes/?depot=All&service_type=All&weather=Normal&search=` | Route-wise AI demand predictions & badges |
| `GET` | `/api/fleet/?depot=All&weather=Normal&year=2026&month=10` | Depot fleet breakdown vs AI required peak buses |
| `PATCH` | `/api/fleet/<Ramanagara\|Harohalli>/` | Update depot fleet counts |
| `GET` | `/api/recommendations/?depot=All&weather=Normal&year=2026&month=10` | Extra bus priority list & inter-depot transfer plans |
| `GET` | `/api/occupancy/?depot=All&status=All` | Live 50-seat bus occupancy list & summary |
| `POST` | `/api/occupancy/simulate/` | Simulate live passenger crowd fluctuations |
| `GET` | `/api/alerts/?depot=All&weather=Normal&year=2026&month=10` | Auto-generated capacity, crowd, festival & weather alerts |
| `GET` | `/api/reports/?report_type=monthly&depot=All&year=2026&month=10` | JSON summary & row preview for any report type |
| `GET` | `/api/reports/export/?report_type=monthly&format=pdf` | Download report (`report_type`: `monthly`, `yearly`, `peak_day`, `route_wise`, `bus_utilization`; `format`: `pdf` or `excel`) |
| `GET` | `/api/v2/event-intelligence/calendar/` | 3-category IST event calendar (`confirmed_upcoming`, `ai_estimated`, `historical`) + filters, provenance & feed status |
| `POST` | `/api/v2/event-intelligence/refresh/` | Trigger external event feed refresh (`EVENT_FEED_JSON_URL`; logs `DATA_UNAVAILABLE` if unconfigured) |
| `GET/POST` | `/api/v2/event-intelligence/manual-events/` | List or create manual calendar events (`CONFIRMED` requires citation, valid URL, and start date) |
| `PATCH/DELETE` | `/api/v2/event-intelligence/manual-events/<id>/` | Edit (tracks `previous_dates_json`), soft-archive/restore, or delete manual event (`?confirm=true`, Super Admin only) |
| `GET/POST` | `/api/v2/event-intelligence/analysis/` | Event analysis & AI demand forecast with capacity math, OR-Tools preview, and `?export=pdf\|xlsx` |

---

## 3. Frontend Setup & Run Instructions (`frontend/`)

Open a second terminal while the Django backend is running on port `8000`:

```bash
cd frontend

# 1. Fetch Flutter packages
flutter pub get

# 2. Run static analysis & widget tests
flutter analyze
flutter test

# 3. Run on Web (Chrome)
flutter run -d chrome

# 4. Or run on an Android Emulator / Connected Device
flutter run -d android
```

> **Tip for Physical Android Devices:** Tap the **API Endpoint icon** (top-right of the **Smart Transport AI** AppBar) to enter your machine's LAN IP (e.g. `http://192.168.1.10:8000/api`). Web defaults automatically to `http://127.0.0.1:8000/api` and Android Emulator defaults to `http://10.0.2.2:8000/api`.

---

## 4. End-to-End Demo Walkthrough

1. **Home Dashboard & Depot/Weather Switching:**
   - Launch the app to view the **Smart Transport AI** dashboard.
   - Switch between **All Depots**, **Ramanagara**, and **Harohalli** at the top and toggle **Weather Demand Adjustment** from `Normal` to `Heavy Rain` or `Bad Weather`—watch the predicted ridership, required peak buses, and delay advisory banner update dynamically.
2. **Demand Calendar:**
   - Open **Demand Calendar** to browse the 12-month forecast grid (including AI-extrapolated future months like Nov–Dec 2026). Tap **Oct 2026** or **Jun 2026** to inspect the **Shakthi vs Non-Shakthi** pie chart, daily ridership bar chart with highlighted crimson peak days, and extra buses needed.
3. **Events & Festivals:**
   - Open **Events & Festivals** to compare surge percentages across **Mysuru Dasara**, **Deepavali**, **Harohalli Maramma Jathre**, **Karaga**, **Ugadi**, **Sankranti**, and **University Sports** events, along with affected schedules (`SCCH_NO`) and extra bus allocations.
4. **Route Analytics:**
   - Open **Route Analytics**, filter by `Express` or `Ordinary`, filter by `Very High` demand badges, or search `MYSURU` / `BANASHANKARI` / `KANAKAPURA`.
5. **Fleet Management & AI Recommendations:**
   - Inspect **Fleet Management** to compare operating and deployable buses against AI-predicted demand, then open **AI Recommendations** to review ranked route headways and **Harohalli ↔ Ramanagara** inter-depot bus transfer recommendations.
6. **Live Occupancy Simulation & Alerts:**
   - Open **Live Occupancy** and click **Simulate Live Crowd** to trigger real-time passenger updates across 50-seat buses (`Normal`, `High`, `Overloaded`), then check **Alerts** to review automatically generated overcrowding, capacity deficit, festival, and weather warnings.
7. **Download PDF & Excel Reports:**
   - Open **Reports**, switch across **Monthly Demand**, **Yearly Summary**, **Peak-Day & Surges**, **Route-Wise Forecast**, and **Bus Utilization**, preview the live data table, and click **Download PDF Report** or **Download Excel (.xlsx)**.
