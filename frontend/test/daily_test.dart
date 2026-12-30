import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/daily_screen.dart';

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
