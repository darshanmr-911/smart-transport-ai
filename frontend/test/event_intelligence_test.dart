import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/core/widgets/provenance_banner.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/event_analysis_detail_screen.dart';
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
      'connection_status': {
        'connection_status': 'DATA_UNAVAILABLE',
        'stale_warning': true,
        'message': 'Automatic external verification is unavailable.',
      },
      'available_filters': {
        'categories': ['Festival', 'National'],
        'historical_years': [2026, 2025],
        'planning_years': [2027, 2028],
        'depots': ['RMN', 'HRH'],
        'routes': ['101'],
      },
      'confirmed_upcoming': const <Map<String, dynamic>>[],
      'ai_estimated': [
        {
          'record_kind': 'workbook_estimated',
          'series': 'series-rajyotsava',
          'name': 'Kannada Rajyotsava',
          'event_type': 'National',
          'location_name': 'Ramanagara & Harohalli',
          'depots': ['RMN', 'HRH'],
          'start_date': '2027-11-01',
          'end_date': '2027-11-01',
          'estimated_start': '2027-11-01',
          'estimated_end': '2027-11-01',
          'chronological_status': 'Upcoming',
          'days_remaining': 306,
          'estimation_status': 'AI-Estimated',
          'historical_dates': ['2025-11-01', '2026-11-01'],
          'estimation_methodology': 'Fixed Gregorian calendar date.',
          'estimation_limitations': 'Not officially confirmed for 2027 yet.',
        },
        {
          'record_kind': 'workbook_estimated',
          'series': 'series-single-year',
          'name': 'Krishna Janmashtami',
          'event_type': 'Festival',
          'location_name': 'Harohalli',
          'depots': ['HRH'],
          'start_date': null,
          'end_date': null,
          'estimated_start': null,
          'estimated_end': null,
          'chronological_status': 'Unknown',
          'estimation_status': 'Awaiting Announcement',
          'historical_dates': ['2026-09-04'],
          'estimation_methodology': 'Single-year historical record.',
          'estimation_limitations': 'Insufficient multi-year evidence.',
        },
      ],
      'historical': [
        {
          'record_kind': 'workbook_historical',
          'series': 'series-rajyotsava',
          'name': 'Kannada Rajyotsava',
          'event_type': 'National',
          'location_name': 'Ramanagara & Harohalli',
          'start_date': '2026-11-01',
          'end_date': '2026-11-01',
          'year': 2026,
          'depots': ['RMN', 'HRH'],
          'normal_daily_demand': 1200,
          'event_daily_demand': 1680,
          'demand_surge_pct': 40.0,
          'special_ops_count': 4,
          'dataset_source': '2_Event_Master',
          'dataset_version': '8eab67927323aca3',
          'provenance': 'SYNTHETIC_DATA',
        },
      ],
      'archived_manual': const <Map<String, dynamic>>[],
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
      'estimated_passenger_shortage': 280,
      'recommended_additional_trips': 6,
      'recommended_additional_buses': 1,
      'inter_depot_transfers': {'allocations': [], 'shortage': 0},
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
    'UpcomingEventsScreen shows 3 tabs, exact warnings, filters, Add Event, and no overflow at 360x800 & 1280x900',
    (tester) async {
      for (final size in [const Size(360, 800), const Size(1280, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final api = _StubEventApi();
        await tester.pumpWidget(
          ChangeNotifierProvider<TransportProvider>(
            key: ValueKey(size),
            create: (_) => _AdminProvider(api),
            child: const MaterialApp(home: UpcomingEventsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Confirmed Upcoming (0)'), findsOneWidget);
        expect(find.text('AI-Estimated 2027 (2)'), findsOneWidget);
        expect(find.text('Historical (2025–2026) (1)'), findsOneWidget);
        expect(find.text(kEmptyConfirmedEventsMessage), findsOneWidget);
        expect(find.text(kLiveKsrtcUnavailableMessage), findsOneWidget);
        expect(find.text('Add Event'), findsOneWidget);

        // Switch to AI-Estimated tab (scroll tab bar into view on 360px phones)
        final estTab = find.text('AI-Estimated 2027 (2)');
        await tester.ensureVisible(estTab);
        await tester.tap(estTab);
        await tester.pumpAndSettle();
        // On 360x800, scroll NestedScrollView down so cards below the header are built
        await tester.drag(find.byType(NestedScrollView), const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.text(kAiEstimatedDisclaimer), findsWidgets);
        expect(find.text('Kannada Rajyotsava'), findsOneWidget);
        if (find.text('Awaiting Announcement').evaluate().isEmpty) {
          await tester.drag(find.byType(NestedScrollView), const Offset(0, -600));
          await tester.pumpAndSettle();
        }
        expect(find.text('Awaiting Announcement'), findsOneWidget);

        // Switch to Historical tab
        final histTab = find.text('Historical (2025–2026) (1)');
        await tester.ensureVisible(histTab);
        await tester.tap(histTab);
        await tester.pumpAndSettle();
        expect(find.text('Synthetic Data'), findsOneWidget);
        expect(find.text('Historical Data'), findsOneWidget);
        expect(find.text('2026'), findsWidgets);

        // Scroll back to header if needed, then verify sort triggers backend query
        if (find.text('Sort: Date').evaluate().isEmpty) {
          await tester.drag(find.byType(NestedScrollView), const Offset(0, 800));
          await tester.pumpAndSettle();
        }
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
      expect(find.text('Normal vs Event-Day Demand Comparison'), findsOneWidget);
      expect(find.text('Extra Trips'), findsOneWidget);
      expect(find.text('+6'), findsOneWidget);
      expect(find.text('Extra Physical Buses'), findsOneWidget);
      expect(find.text('+1'), findsWidgets);
      expect(find.text('Generate Prediction'), findsOneWidget);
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
