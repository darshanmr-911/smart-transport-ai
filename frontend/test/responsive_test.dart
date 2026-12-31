import 'package:smart_transport_ai/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/core/theme/app_theme.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/bus_allocation_screen.dart';
import 'package:smart_transport_ai/screens/crowd_monitoring_screen.dart';
import 'package:smart_transport_ai/screens/live_occupancy_screen.dart';
import 'package:smart_transport_ai/screens/demand_prediction_screen.dart';

const longName =
    'Example stadium — West gate and central bus terminal, Ramanagara';

class _Api extends ApiService {
  @override
  Future<Map<String, dynamic>> getJson(
    String endpoint, [
    Map<String, String>? params,
  ]) async => switch (endpoint) {
    '/occupancy/' => {
      'buses': [
        {
          'capacity': 50,
          'current_passengers': 62,
          'bus_number': 'KA-1234-EXPRESS-123456',
          'route': longName,
          'depot': longName,
          'status': 'Overloaded',
        },
      ],
    },
    '/v2/depots/' => {
      'depots': [
        {'id': 1, 'name': longName},
      ],
    },
    '/v2/crowd/' => {
      'sources_supported': [
        {'source': 'SIMULATED_REALTIME', 'status': 'ACTIVE_SIMULATION_MODE'},
        {
          'source': 'GPS_OPTIONAL',
          'status': 'OPTIONAL_CONNECTOR_NOT_CONNECTED',
        },
      ],
    },
    '/v2/events/' => {
      'events': [
        {'id': 1, 'name': longName, 'current_crowd_estimate': 12345},
      ],
    },
    _ => {},
  };
  @override
  Future<Map<String, dynamic>> postJson(
    String endpoint,
    Map<String, dynamic> body,
  ) async => {};
}

class _Admin extends TransportProvider {
  _Admin() : super(autoFetchOnInit: false, apiService: _Api());
  @override
  String get userRole => 'SUPER_ADMIN';
}

void main() {
  testWidgets('Navigate all dashboard modules', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      const SmartTransportApp(
        autoFetchOnInit: false,
        splashDuration: Duration(milliseconds: 10),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    for (final name in [
      "Live Demand Map",
      "Passenger Demand Prediction",
      "High-Demand Routes",
      "Low-Demand Routes",
      "Bus Allocation Engine",
      "Transfer Approvals",
      "Bus Reallocation",
      "Smart Route Reallocation",
      "Simulation Dashboard",
      "Crowd Monitoring",
      "Notification Center",
      "Depot Management",
      "Route Management",
      "Event Management",
      "Allocation History",
      "Dataset Import",
      "Settings",
      "Demand Calendar",
      "Upcoming Events",
      "Events & Festivals",
      "Route Analytics",
      "Fleet Management",
      "AI Recommendations",
      "Live Occupancy",
      "Alerts",
      "Reports",
    ]) {
      final f = find.text(name).first;
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      if (name == 'Upcoming Events') {
        await tester.tap(find.byTooltip('More actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        expect(find.text('Plan Year'), findsOneWidget);
      }
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  });

  for (final screen in const [
    LiveOccupancyScreen(),
    DemandPredictionScreen(),
    BusAllocationScreen(),
    CrowdMonitoringScreen(),
  ]) {
    testWidgets('Resize ${screen.runtimeType} in both themes', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final dark in [false, true]) {
        for (final scale in [1.0, 1.5]) {
          for (final width in [
            320,
            360,
            375,
            390,
            430,
            600,
            768,
            1024,
            1280,
            1440,
            1920,
          ]) {
            tester.view.physicalSize = Size(
              width.toDouble(),
              width < 600
                  ? 800
                  : width == 600
                  ? 320
                  : 720,
            );
            await tester.pumpWidget(
              ChangeNotifierProvider<TransportProvider>(
                create: (_) => _Admin(),
                child: MaterialApp(
                  theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
                  builder: (c, child) => MediaQuery(
                    data: MediaQuery.of(c)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: screen,
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
            expect(
              tester.takeException(),
              isNull,
              reason: '$width scale $scale dark $dark',
            );
          }
        }
      }
      if (screen is LiveOccupancyScreen) {
        expect(find.text('124% Full'), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          1,
        );
        expect(find.text('Overloaded'), findsWidgets);
        expect(find.text('Depot Scope'), findsOneWidget);
        final filter = find.widgetWithText(ChoiceChip, 'Overloaded');
        await tester.ensureVisible(filter);
        await tester.pump();
        await tester.tap(filter);
        await tester.pump();
        expect(tester.widget<ChoiceChip>(filter).selected, isTrue);
      }
      if (screen is DemandPredictionScreen) {
        final slot = find.text('Evening Peak');
        await tester.ensureVisible(slot);
        await tester.pumpAndSettle();
        await tester.tap(slot);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Morning Peak'));
        await tester.pumpAndSettle();
        expect(find.text('Morning Peak'), findsOneWidget);
      }
      if (screen is BusAllocationScreen) {
        await tester.tap(find.textContaining(longName));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'West gate');
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining(longName).last);
        await tester.pumpAndSettle();
        expect(find.text('Solve & Recommend Transfers'), findsOneWidget);
      }
      if (screen is CrowdMonitoringScreen) {
        expect(find.text('Submit Crowd'), findsOneWidget);
        expect(find.text('GPS Not Connected'), findsOneWidget);
        expect(find.text('Simulation Mode Active'), findsOneWidget);
      }
    });
  }
}
