import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/bus_reallocation_screen.dart';

class _Api extends ApiService {
  @override
  Future<Map<String, dynamic>> getJson(
    String endpoint, [
    Map<String, String>? params,
  ]) async => {
    'date': '2026-12-31',
    'moves': [],
    'history': [],
    'routes': [
      {
        'id': 1,
        'route': 'S1',
        'depot': 'Harohalli',
        'status': 'Overcrowded',
        'capacity': 50,
        'demand': 80,
        'predicted': 80,
        'after_capacity': 50,
        'unmet': 30,
        'after_unmet': 30,
        'model': 'Test',
      },
    ],
  };
}

void main() {
  for (final width in [360.0, 1280.0]) {
    testWidgets('Balance preview on $width', (tester) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) =>
              TransportProvider(apiService: _Api(), autoFetchOnInit: false),
          child: const MaterialApp(home: BusReallocationScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unmet demand 30 → 30'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Overcrowded'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Observed • Unavailable'), findsOneWidget);
      expect(find.text('Overcrowded'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
