import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/bus_reallocation_screen.dart';

class _Routes extends ApiService {
  bool preview = false;
  int reads = 0;
  Map? submitted;
  final source = {
    'id': 1,
    'route': 'S1',
    'depot': 'North',
    'origin': 'Station',
    'destination': 'Park',
    'status': 'Underutilized',
    'demand': 20,
    'after_unmet': 0,
    'unmet': 0,
    'capacity': 100,
    'after_capacity': 50,
    'occupancy': 20,
    'after_occupancy': 40,
    'buses': 2,
    'after_buses': 1,
    'required': 1,
  };
  @override
  Future<Map<String, dynamic>> getJson(
    String endpoint, [
    Map<String, String>? params,
  ]) async {
    expect(endpoint, '/v2/reallocation/routes/');
    reads++;
    final target = {
      ...source,
      'id': 2,
      'route': 'D1',
      'status': 'Overcrowded',
      'demand': 90,
      'capacity': 50,
      'after_capacity': 100,
      'unmet': 40,
    };
    return {
      'routes': [source, target],
      'plan_id': 'reviewed',
      'history': [],
      'moves': [],
      'can_plan': true,
      'preview_only': preview,
      'duration': 90,
      'date': '2026-12-31',
      'allocations': [
        {
          'source': source,
          'destination': target,
          'count': 1,
          'minutes': 20,
          'cost': 200,
          'distance': 8,
          'reason': 'Spare capacity',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> postJson(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    submitted = body;
    return {
      'moves': [{}],
    };
  }
}

void main() {
  for (final width in [360.0, 1280.0]) {
    testWidgets('Review before route approval at $width', (tester) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Routes();
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) =>
              TransportProvider(apiService: api, autoFetchOnInit: false),
          child: const MaterialApp(home: BusReallocationScreen.smartRoutes()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(api.reads, 2);
      final details = find.text('View Allocation Details');
      await tester.scrollUntilVisible(
        details,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('Review full allocation plan'), findsOneWidget);
      expect(api.submitted, isNull);
      await tester.tap(find.text('Request Approval'));
      await tester.pumpAndSettle();
      expect(api.submitted?['plan_id'], 'reviewed');
      await tester.drag(find.byType(ListView).first, const Offset(0, 1400));
      await tester.pumpAndSettle();
      api.preview = true;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Preview only.'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        details,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('Review full allocation plan'), findsOneWidget);
      expect(find.text('Request Approval'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
