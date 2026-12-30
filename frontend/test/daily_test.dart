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
          'test': {'mae': 1.0},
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
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(find.text('Test event'), findsOneWidget);
      expect(find.text('Save pdf'), findsOneWidget);
    },
  );
}
