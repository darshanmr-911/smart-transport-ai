import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/daily_screen.dart';
import 'package:smart_transport_ai/screens/event_references.dart';

class _Admin extends TransportProvider {
  _Admin(ApiService api) : super(apiService: api, autoFetchOnInit: false);
  @override
  bool get isSuperAdmin => true;
}

class _Api extends ApiService {
  bool trained = false;
  @override
  Future<Map<String, dynamic>> getJson(
    String endpoint, [
    Map<String, String>? params,
  ]) async {
    if (params?['report'] == 'events') {
      return {
        'headers': ['Name'],
        'rows': [
          ['Test event'],
        ],
        'subtitle': 'Synthetic',
      };
    }
    return {
      'current': {'dataset': 'v', 'preview': []},
      if (trained) ...{
        'active': {
          'end': '2026-12-31',
          'test': {'mae': 1.0, 'rmse': 1.2, 'mape': 2.0, 'r2': 0.9},
          'validation': {
            'Mean': {'mae': 2.0, 'rmse': 2.5, 'mape': 5.0, 'r2': 0.7},
            'Weekday': {'mae': 1.0, 'rmse': 1.2, 'mape': 2.0, 'r2': 0.9},
            'Ridge': {'mae': 1.3, 'rmse': 1.5, 'mape': 3.0, 'r2': 0.85},
            'Forest': {'mae': 1.1, 'rmse': 1.4, 'mape': 2.5, 'r2': 0.87},
          },
          'test_candidates': {
            'Mean': {'mae': 2.1, 'rmse': 2.6, 'mape': 5.1, 'r2': 0.69},
            'Weekday': {'mae': 1.0, 'rmse': 1.2, 'mape': 2.0, 'r2': 0.9},
            'Ridge': {'mae': 1.2, 'rmse': 1.4, 'mape': 2.9, 'r2': 0.86},
            'Forest': {'mae': 1.15, 'rmse': 1.45, 'mape': 2.6, 'r2': 0.865},
          },
          'normal_rows': 1200,
          'coverage': {'schedules': 143, 'operations': 74},
          'seconds': 0.5,
          'events': [],
          'selected': 'Weekday',
        },
        'routes': [],
      },
    };
  }

  @override
  Future<Map<String, dynamic>> postJson(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    expect(body['action'], 'train');
    expect(body['dataset'], 'v');
    trained = true;
    return {};
  }
}

void main() {
  testWidgets('Only dated upcoming entries replace recurrence references', (
    tester,
  ) async {
    final events = <Map>[
      for (final year in [2025, 2026])
        for (final depot in ['HRH', 'RMN'])
          {
            'start': '$year-01-01',
            'end': '$year-01-02',
            'name': 'Example',
            'depot': depot,
            'status': 'Past',
          },
      {'start': '2027-01-01', 'name': 'Finished', 'status': 'Past'},
    ];
    Widget page() => MaterialApp(
      home: Scaffold(
        body: ListView(children: [EventReferences(events: events, year: 2027)]),
      ),
    );
    await tester.pumpWidget(page());
    expect(find.text('Finished'), findsNothing);
    await tester.tap(find.text('2027 planning references (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Example'), findsOneWidget);
    expect(find.textContaining('2026-01-01'), findsOneWidget);
    events.add({
      'id': 'A',
      'start': '2027-02-01',
      'end': '2027-02-02',
      'location': 'Test',
      'name': 'Example',
      'status': 'Upcoming',
    });
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.textContaining('planning references'), findsNothing);
    expect(find.textContaining('2027-02-01'), findsOneWidget);
  });

  testWidgets(
    'Admin training refreshes metrics and opens an event report preview',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 2100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Api();
      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          create: (_) => _Admin(api),
          child: const MaterialApp(home: DailyScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Train Models'));
      await tester.pumpAndSettle();
      expect(api.trained, isTrue);
      expect(find.textContaining('Test MAE'), findsOneWidget);
      await tester.tap(find.text('Reports and fleet planning'));
      await tester.pumpAndSettle();
      expect(find.text('event_evidence'), findsOneWidget);
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(find.text('Test event'), findsOneWidget);
      expect(find.text('Save pdf'), findsOneWidget);

      await tester.tap(find.textContaining('Test MAE'));
      await tester.pumpAndSettle();
      expect(find.text('Ridge'), findsNWidgets(2));
      expect(find.text('Data Transparency & Workbook Coverage'), findsOneWidget);
    },
  );

  testWidgets('Verified 2027 EventReview entries render separately with citations', (
    tester,
  ) async {
    final evidence = [
      {
        'series': 'abc123',
        'name': 'Karaga Festival',
        'location': 'Harohalli',
        'depots': ['HRH'],
        'latest_reviews': {
          '2027': {
            'year': 2027,
            'revision': 2,
            'verification': 'Confirmed',
            'start': '2027-04-12',
            'end': '2027-04-14',
            'source': 'District Gazette Notice',
            'url': 'https://example.gov.in/karaga-2027',
            'reviewer': 'superadmin',
          },
        },
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              EventReferences(
                events: const [],
                year: 2027,
                evidence: evidence,
                canVerify: true,
                onVerify: (_) {},
                onPlan: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Verified 2027 Calendar (1)'), findsOneWidget);
    expect(find.text('Confirmed · r2'), findsOneWidget);
    expect(find.textContaining('District Gazette Notice'), findsOneWidget);
    expect(find.text('Explainable Surge Plan'), findsOneWidget);
    expect(find.text('Add Revision'), findsOneWidget);
  });
}
