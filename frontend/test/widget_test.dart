import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_transport_ai/core/widgets/bus_loading_widget.dart';
import 'package:smart_transport_ai/main.dart';

void main() {
  testWidgets(
    'Splash moving bus loading screen transitions smoothly into Smart Transport AI dashboard',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const SmartTransportApp(
          autoFetchOnInit: false,
          splashDuration: Duration(milliseconds: 600),
        ),
      );

      // Verify custom Moving Bus Loading Screen is displayed initially
      expect(find.byType(BusLoadingWidget), findsOneWidget);
      expect(find.text('Loading Smart Transport AI...'), findsOneWidget);

      // Advance past splash timer + fade transition + staggered entrance
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 950));

      expect(find.text('Smart Transport AI'), findsOneWidget);
      expect(find.text('All Depots'), findsWidgets);
      expect(find.text('Ramanagara'), findsOneWidget);
      expect(find.text('Harohalli'), findsOneWidget);

      expect(find.text('Demand Calendar'), findsOneWidget);
      expect(find.text('Events & Festivals'), findsOneWidget);
      expect(find.text('Route Analytics'), findsOneWidget);
      expect(find.text('Fleet Management'), findsOneWidget);
      expect(find.text('AI Recommendations'), findsOneWidget);
      expect(find.text('Live Occupancy'), findsOneWidget);
      expect(find.text('Alerts'), findsOneWidget);
      expect(find.text('Reports'), findsOneWidget);
    },
  );
}
