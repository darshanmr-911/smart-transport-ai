import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/core/theme/app_theme.dart';
import 'package:smart_transport_ai/core/widgets/provenance_banner.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/event_analysis_detail_screen.dart';
import 'package:smart_transport_ai/screens/home_dashboard_screen.dart';
import 'package:smart_transport_ai/screens/upcoming_events_screen.dart';

class _AdminProvider extends TransportProvider {
  _AdminProvider(ApiService api) : super(apiService: api, autoFetchOnInit: false);

  @override
  bool get isSuperAdmin => true;

  @override
  bool get isManagerOrAdmin => true;
}

class _StubEventApi extends ApiService {
  _StubEventApi({this.sufficientData = true});

  final bool sufficientData;
  final List<Map<String, String>> calendarQueries = [];

  @override
  Future<Map<String, dynamic>> fetchEventIntelligenceCalendar([
    Map<String, String>? params,
  ]) async {
    calendarQueries.add(Map<String, String>.from(params ?? const {}));
    return {
      'as_of_date_ist': '2026-12-30',
      'dashboard_refreshed_at': '2026-12-30T18:00:00+05:30',
      'source_observation_period': '2025-04-01 to 2026-12-31',
      'target_year': 2027,
      'empty_confirmed_message': kEmptyConfirmedEventsMessage,
      'estimated_disclaimer': kAiEstimatedDisclaimer,
      'ksrtc_unavailable_message': kLiveKsrtcUnavailableMessage,
      'timestamps': {
        'historical_observation_period': '2025-04-01 to 2026-12-31',
        'dataset_imported_at': '2026-12-30T17:45:00+05:30',
        'model_trained_at': '2026-12-30T17:50:00+05:30',
        'last_event_verified_at': '2026-11-21T10:00:00+05:30',
        'last_external_sync_at': null,
        'ui_refreshed_at': '2026-12-30T18:00:00+05:30',
      },
      'connection_status': {
        'connection_status': 'LOCAL_AVAILABLE',
        'local_database_available': true,
        'local_event_count': 2,
        'imported_workbook_available': true,
        'backend_api_connected': true,
        'external_verification_available': false,
        'live_ksrtc_connected': false,
        'stale_warning': false,
        'message': 'Event calendar available — external verification unavailable.',
        'technical_detail':
            'External verification feed (EVENT_FEED_JSON_URL) is not configured.',
        'recent_history': const <Map<String, dynamic>>[],
      },
      'available_filters': {
        'categories': ['Festival', 'National'],
        'historical_years': [2026, 2025],
        'planning_years': [2027, 2028],
        'depots': ['RMN', 'HRH'],
        'routes': ['101'],
      },
      'confirmed_upcoming': const <Map<String, dynamic>>[],
      'depot_counts': {'ALL': 2, 'HRH': 2, 'RMN': 1, 'BOTH': 1},
      'month_counts': {
        for (var m = 1; m <= 12; m++)
          '$m': {'total': m == 11 ? 1 : 0, 'confirmed': 0, 'estimated': m == 11 ? 1 : 0, 'hrh': m == 11 ? 1 : 0, 'rmn': m == 11 ? 1 : 0},
      },
      'annual_calendar_summary': {
        'monthly_entries_count': 48,
        'extracted_events_count': 144,
        'unique_events_count': 49,
        'discrepancies': [
          {
            'worksheet': 'Ramanagara',
            'row_number': 29,
            'raw_value': 'datetime(2026, 9, 25) [fmt: d-mmm]',
          },
        ],
      },
      'ai_estimated': [
        {
          'record_kind': 'canonical_event',
          'id': 11,
          'slug': 'kannada-rajyotsava',
          'name': 'Kannada Rajyotsava',
          'event_type': 'Fixed-Date Observance',
          'location_name': 'Ramanagara & Harohalli',
          'depots': ['HRH', 'RMN'],
          'start_date': '2027-11-01',
          'end_date': '2027-11-01',
          'estimated_start': '2027-11-01',
          'estimated_end': '2027-11-01',
          'estimated_period_label': 'November 2027',
          'month_names_observed': ['November'],
          'years_observed': [2025, 2026],
          'chronological_status': 'Upcoming',
          'days_remaining': 306,
          'verification_status': 'ESTIMATED',
          'estimation_status': 'AI-Estimated',
          'estimation_methodology': 'Fixed Gregorian calendar date.',
          'estimation_limitations': 'Not officially confirmed for 2027 yet.',
        },
      ],
      'awaiting_announcement': [
        {
          'record_kind': 'canonical_event',
          'id': 12,
          'slug': 'onam',
          'name': 'Onam',
          'event_type': 'Regional Celebration',
          'location_name': 'Harohalli',
          'depots': ['HRH'],
          'start_date': null,
          'end_date': null,
          'estimated_start': null,
          'estimated_end': null,
          'estimated_period_label': 'Awaiting Official Announcement',
          'month_names_observed': ['September'],
          'years_observed': [2025],
          'chronological_status': 'Unscheduled',
          'verification_status': 'AWAITING_ANNOUNCEMENT',
          'estimation_status': 'Awaiting Official Announcement',
          'estimation_methodology': 'Single-year historical record.',
          'estimation_limitations': 'Insufficient multi-year evidence.',
        },
      ],
      'historical': [
        {
          'record_kind': 'annual_calendar_historical',
          'canonical_event_id': 13,
          'name': 'Sharada Navaratri & Vijayadashami Gowdagere',
          'event_type': 'Temple Festival',
          'location_name': 'Gowdagere (Channapatna)',
          'start_date': '2025-09-01',
          'end_date': '2025-09-01',
          'year': 2025,
          'month': 9,
          'month_name': 'September',
          'depots': ['RMN'],
          'depot_name': 'Ramanagara',
          'raw_month_cell': 'datetime(2026, 9, 25) [fmt: d-mmm]',
          'date_discrepancy': true,
          'discrepancy_note': 'Excel stored month label as 2026-09-25 inside 2025 section.',
          'dataset_source': 'Ramanagara (Row 29)',
          'provenance': 'HISTORICAL_DATA',
        },
      ],
      'archived_manual': const <Map<String, dynamic>>[],
      'archived_canonical': const <Map<String, dynamic>>[],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchEventAnalysis(
    Map<String, dynamic> payload,
  ) async {
    if (!sufficientData) {
      return {
        'sufficient_data': false,
        'event_name': 'Manual Festival',
        'depot': payload['depot'] ?? 'HRH',
        'is_scenario_based': true,
        'disclaimer': kAiEstimatedDisclaimer,
        'message': kInsufficientEventDataMessage,
        'explanation': 'No matching historical event window.',
        'model_selected': 'Weekday',
        'model_version': 'v1-test',
        'dataset_version': '8eab67927323aca3',
        'prediction_timestamp': '2026-12-30T18:00:00+05:30',
        'provenance': ['ESTIMATED_DATA', 'DATA_UNAVAILABLE'],
        'ksrtc_unavailable_message': kLiveKsrtcUnavailableMessage,
      };
    }
    return {
      'sufficient_data': true,
      'series': payload['series'],
      'event_name': 'Kannada Rajyotsava',
      'event_category': 'National',
      'location_name': 'Ramanagara & Harohalli',
      'depot': payload['depot'] ?? 'HRH',
      'target_start_date': '2027-11-01',
      'target_end_date': '2027-11-01',
      'is_confirmed_date': false,
      'is_scenario_based': true,
      'verification_status': 'AI-Estimated',
      'disclaimer': kAiEstimatedDisclaimer,
      'normal_daily_demand': 1200,
      'predicted_event_daily_demand': 1680,
      'additional_expected_passengers': 480,
      'demand_surge_pct': 40.0,
      'expected_peak_period': '08:00-11:00 & 16:00-20:30 IST',
      'predicted_shakthi_passengers': 900,
      'predicted_non_shakthi_passengers': 780,
      'existing_service_capacity': 1400,
      'available_buses': 18,
      'estimated_passenger_shortage': 280,
      'recommended_additional_trips': 6,
      'recommended_additional_buses': 1,
      'depot_breakdown': {
        'HRH': {
          'depot': 'HRH',
          'depot_name': 'Harohalli',
          'normal_daily_demand': 1200,
          'predicted_event_daily_demand': 1680,
          'demand_surge_pct': 40.0,
          'available_buses': 18,
          'existing_service_capacity': 1400,
          'estimated_passenger_shortage': 280,
          'recommended_additional_trips': 6,
          'recommended_additional_buses': 1,
        },
        'RMN': {
          'depot': 'RMN',
          'depot_name': 'Ramanagara',
          'normal_daily_demand': 2100,
          'predicted_event_daily_demand': 2730,
          'demand_surge_pct': 30.0,
          'available_buses': 25,
          'existing_service_capacity': 2400,
          'estimated_passenger_shortage': 330,
          'recommended_additional_trips': 7,
          'recommended_additional_buses': 2,
        },
      },
      'inter_depot_transfers': {'allocations': [], 'shortage': 0},
      'monthly_historical_context': [
        {
          'depot': 'Harohalli',
          'year': 2025,
          'month_name': 'November',
          'total_passengers': 42000,
          'shakthi_passengers': 24000,
          'non_shakthi_passengers': 18000,
        },
      ],
      'schedule_recommendations': [
        {
          'schedule': 'HRH-101',
          'origin': 'Harohalli',
          'destination': 'Bengaluru',
          'service': 'Ordinary',
          'baseline_demand': 120,
          'scenario_demand': 168,
          'capacity': 140,
          'unserved': 28,
          'additional_trips': 1,
          'additional_buses': 1,
        },
      ],
      'historical_evidence': [],
      'explanation': 'Historical average event multiplier applied to Weekday baseline.',
      'prediction_uncertainty': '±45.0 pax/day (synthetic held-out p90).',
      'model_selected': 'Weekday',
      'model_version': 'v1-test',
      'dataset_version': '8eab67927323aca3',
      'prediction_timestamp': '2026-12-30T18:00:00+05:30',
      'provenance': ['AI_PREDICTION', 'SYNTHETIC_DATA', 'ESTIMATED_DATA'],
      'disclosures': ['Synthetic daily schedule data used for demonstration.'],
      'ksrtc_unavailable_message': kLiveKsrtcUnavailableMessage,
    };
  }
}

void main() {
  testWidgets(
    'UpcomingEventsScreen shows 3 tabs, LOCAL_AVAILABLE compact bar, Data Info & Audit dialog, readable chips, filters, and no overflow in Light & Dark',
    (tester) async {
      final matrix = [
        (const Size(360, 800), AppTheme.lightTheme()),
        (const Size(390, 844), AppTheme.darkTheme()),
        (const Size(1280, 900), AppTheme.lightTheme()),
      ];
      for (final (size, theme) in matrix) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final api = _StubEventApi();
        await tester.pumpWidget(
          ChangeNotifierProvider<TransportProvider>(
            key: ValueKey('${size.width}-${theme.brightness}'),
            create: (_) => _AdminProvider(api),
            child: MaterialApp(
              theme: theme,
              home: const UpcomingEventsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Confirmed Upcoming (0)'), findsOneWidget);
        expect(find.text('AI-Estimated 2027 (2)'), findsOneWidget);
        expect(find.text('Historical (2025–2026) (1)'), findsOneWidget);
        expect(find.text('All Depots (2)'), findsOneWidget);
        expect(find.text('Harohalli (2)'), findsOneWidget);
        expect(find.text('Ramanagara (1)'), findsOneWidget);
        expect(find.text('All Months'), findsOneWidget);
        expect(find.text('January (0)'), findsOneWidget);
        expect(
          find.text('Event calendar available — external verification unavailable.'),
          findsOneWidget,
        );
        expect(find.text('Data unavailable'), findsNothing);
        expect(find.text('Stale source'), findsNothing);
        expect(find.textContaining('EVENT_FEED_JSON_URL'), findsNothing);
        expect(find.textContaining('Ramanagara Row 29'), findsNothing);
        expect(find.text('Add Event'), findsOneWidget);
        if (find.text(kEmptyConfirmedEventsMessage).evaluate().isEmpty) {
          await tester.drag(find.byType(NestedScrollView), const Offset(0, -450));
          await tester.pumpAndSettle();
        }
        expect(find.text(kEmptyConfirmedEventsMessage), findsOneWidget);

        // Open Data Info & Audit dialog and verify expandable Row 29 & technical diagnostics
        final infoBtn = find.text('Data Info & Audit (1)');
        await tester.ensureVisible(infoBtn);
        await tester.tap(infoBtn);
        await tester.pumpAndSettle();
        expect(find.text('Data Status & Provenance'), findsOneWidget);
        expect(find.text(kLiveKsrtcUnavailableMessage), findsOneWidget);
        expect(find.text('Local Database'), findsOneWidget);
        expect(find.text('External Verification'), findsOneWidget);
        final discTile = find.text('Data Audit Discrepancies (1)');
        await tester.ensureVisible(discTile);
        await tester.tap(discTile);
        await tester.pumpAndSettle();
        expect(find.textContaining('Ramanagara · Row 29'), findsOneWidget);
        final diagTile = find.text('Administrator Technical Diagnostics');
        await tester.ensureVisible(diagTile);
        await tester.tap(diagTile);
        await tester.pumpAndSettle();
        expect(find.textContaining('EVENT_FEED_JSON_URL'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Switch to AI-Estimated tab (scroll tab bar into view on narrow phones)
        final estTab = find.text('AI-Estimated 2027 (2)');
        await tester.ensureVisible(estTab);
        await tester.tap(estTab);
        await tester.pumpAndSettle();
        if (find.text('November 2027 (1)').evaluate().isEmpty) {
          await tester.drag(find.byType(NestedScrollView), const Offset(0, -300));
          await tester.pumpAndSettle();
        }
        expect(find.text('November 2027 (1)'), findsOneWidget);
        expect(find.text(kAiEstimatedDisclaimer), findsWidgets);
        expect(find.text('Kannada Rajyotsava'), findsOneWidget);
        if (find.text('Events Awaiting Official Announcement (1)').evaluate().isEmpty) {
          await tester.drag(find.byType(NestedScrollView), const Offset(0, -600));
          await tester.pumpAndSettle();
        }
        expect(find.text('Events Awaiting Official Announcement (1)'), findsOneWidget);
        expect(find.text('Awaiting Official Announcement'), findsWidgets);

        // Switch to Historical tab (Row 29 discrepancy remains preserved on card)
        final histTab = find.text('Historical (2025–2026) (1)');
        await tester.ensureVisible(histTab);
        await tester.tap(histTab);
        await tester.pumpAndSettle();
        expect(find.text('Historical Data'), findsOneWidget);
        expect(find.text('Date Discrepancy Flagged'), findsOneWidget);
        expect(find.textContaining('Ramanagara (Row 29)'), findsOneWidget);
        expect(find.text('2025'), findsWidgets);

        // Verify depot filter & sort trigger backend queries
        if (find.text('Harohalli (2)').evaluate().isEmpty) {
          await tester.drag(find.byType(NestedScrollView), const Offset(0, 800));
          await tester.pumpAndSettle();
        }
        final hrhChip = find.text('Harohalli (2)');
        await tester.ensureVisible(hrhChip);
        await tester.tap(hrhChip);
        await tester.pumpAndSettle();
        expect(api.calendarQueries.last['depot'], 'HRH');

        final sortBtn = find.text('Sort: Date');
        await tester.ensureVisible(sortBtn);
        await tester.tap(sortBtn);
        await tester.pumpAndSettle();
        expect(api.calendarQueries.last['sort'], 'demand');
        expect(tester.takeException(), isNull);
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  testWidgets(
    'HomeDashboardScreen has zero RenderFlex overflow at 360x800 and 390x844 in Light & Dark modes',
    (tester) async {
      for (final (size, theme) in [
        (const Size(360, 800), AppTheme.lightTheme()),
        (const Size(390, 844), AppTheme.darkTheme()),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          ChangeNotifierProvider<TransportProvider>(
            key: ValueKey('dash-${size.width}-${theme.brightness}'),
            create: (_) => _AdminProvider(_StubEventApi()),
            child: MaterialApp(
              theme: theme,
              home: const HomeDashboardScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('Simulation Mode'), findsOneWidget);
        expect(find.text('View Data Information'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  testWidgets(
    'EventAnalysisDetailScreen renders comparison chart, capacity vs buses, disclaimer, and export buttons',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          create: (_) => _AdminProvider(_StubEventApi(sufficientData: true)),
          child: const MaterialApp(
            home: EventAnalysisDetailScreen(
              series: 'series-rajyotsava',
              eventName: 'Kannada Rajyotsava',
              initialDepot: 'HRH',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(kAiEstimatedDisclaimer), findsOneWidget);
      expect(find.text('Scenario Estimate'), findsOneWidget);
      expect(find.text('Pick Hypothetical Date'), findsOneWidget);
      expect(find.text('Normal vs Event-Day Demand Comparison'), findsOneWidget);
      expect(find.text('Available Buses'), findsWidgets);
      expect(find.text('Extra Trips'), findsOneWidget);
      expect(find.text('+6'), findsOneWidget);
      expect(find.text('Extra Physical Buses'), findsOneWidget);
      expect(find.text('+1'), findsWidgets);
      expect(
        find.text('Depot-Wise Prediction Breakdown (Harohalli vs Ramanagara)'),
        findsOneWidget,
      );
      expect(find.text('Harohalli Depot (HRH)'), findsOneWidget);
      expect(find.text('Ramanagara Depot (RMN)'), findsOneWidget);
      expect(find.text('Generate Prediction'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Monthly Historical Demand Context'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Monthly Historical Demand Context'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Export PDF'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Export PDF'), findsOneWidget);
      expect(find.text('Export Excel'), findsOneWidget);
    },
  );

  testWidgets(
    'EventAnalysisDetailScreen shows insufficient data warning without fabricating numbers',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          create: (_) => _AdminProvider(_StubEventApi(sufficientData: false)),
          child: const MaterialApp(
            home: EventAnalysisDetailScreen(
              manualEventId: 99,
              eventName: 'Manual Festival',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(kInsufficientEventDataMessage), findsOneWidget);
      expect(find.text('Normal vs Event-Day Demand Comparison'), findsNothing);
    },
  );

  testWidgets(
    'ConnectionStatusStrip and KsrtcLimitationBanner show stale badge and distinct timestamps',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ConnectionStatusStrip(
                  connectionState: 'STALE_DATA',
                  dashboardRefreshedAt: '2026-12-30T18:05:00+05:30',
                  sourceObservationPeriod: '2025-04-01 to 2026-12-31',
                  staleWarning: true,
                ),
                KsrtcLimitationBanner(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stale data'), findsOneWidget);
      expect(find.text('Stale source'), findsOneWidget);
      expect(find.text('UI refreshed: 2026-12-30 18:05'), findsOneWidget);
      expect(
        find.text('Source period: 2025-04-01 to 2026-12-31'),
        findsOneWidget,
      );
      expect(find.text(kLiveKsrtcUnavailableMessage), findsOneWidget);
    },
  );
}
