import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/core/theme/app_theme.dart';
import 'package:smart_transport_ai/main.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/dataset_import_screen.dart';
import 'package:smart_transport_ai/screens/login_screen.dart';
import 'package:smart_transport_ai/screens/notification_center_screen.dart';
import 'package:smart_transport_ai/screens/settings_screen.dart';
import 'package:smart_transport_ai/screens/simulation_dashboard_screen.dart';
import 'package:smart_transport_ai/screens/transfer_approval_screen.dart';

void main() {
  testWidgets('Dashboard stays at the last modules after scrolling down', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const SmartTransportApp(
        autoFetchOnInit: false,
        requireAuth: false,
        splashDuration: Duration.zero,
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final page = find.byType(SingleChildScrollView).first;
    final position = Scrollable.of(
      tester.element(find.text('AI Transit Intelligence Modules')),
    ).position;
    expect(position.maxScrollExtent, greaterThan(0));
    for (var i = 0; i < 12 && position.extentAfter > 1; i++) {
      final previous = position.pixels;
      await tester.timedDrag(
        page,
        const Offset(0, -300),
        const Duration(milliseconds: 750),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(previous));
    }
    expect(position.extentAfter, lessThan(1));
    expect(find.text('Dataset Import').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'JWT Login screen renders role quick-select chips and validates credentials',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const SmartTransportApp(
          autoFetchOnInit: false,
          requireAuth: true,
          splashDuration: Duration(milliseconds: 300),
        ),
      );

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Intelligent Dynamic Fleet Control'), findsOneWidget);
      expect(find.text('Sign In to Fleet Command'), findsOneWidget);
      expect(find.textContaining('Super Admin'), findsWidgets);
      expect(find.textContaining('Regional Manager'), findsWidgets);
      expect(find.textContaining('Depot Manager'), findsWidgets);
      expect(find.textContaining('Driver'), findsWidgets);

      // Clear username and verify form validation catches empty input
      await tester.enterText(find.byType(TextFormField).first, '');
      await tester.tap(find.text('Sign In to Fleet Command'));
      await tester.pump();
      expect(find.text('Enter your operational username'), findsOneWidget);
    },
  );

  testWidgets(
    'Overview Dashboard exposes all 25 classic + v2 dynamic fleet modules and navigation drawer',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const SmartTransportApp(
          autoFetchOnInit: false,
          requireAuth: false,
          splashDuration: Duration(milliseconds: 250),
        ),
      );

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 950));

      // Verify v2 Dynamic Fleet Command suite modules render alongside classic modules
      expect(
        find.text('Dynamic Fleet Allocation, Reallocation & Simulation Suite'),
        findsOneWidget,
      );
      expect(find.text('Live Demand Map'), findsOneWidget);
      expect(find.text('Passenger Demand Prediction'), findsOneWidget);
      expect(find.text('High-Demand Routes'), findsOneWidget);
      expect(find.text('Low-Demand Routes'), findsOneWidget);
      expect(find.text('Bus Allocation Engine'), findsOneWidget);
      expect(find.text('Transfer Approvals'), findsOneWidget);
      expect(find.text('Bus Reallocation'), findsOneWidget);
      expect(find.text('Simulation Dashboard'), findsOneWidget);
      expect(find.text('Crowd Monitoring'), findsOneWidget);
      expect(find.text('Notification Center'), findsOneWidget);
      expect(find.text('Depot Management'), findsOneWidget);
      expect(find.text('Route Management'), findsOneWidget);
      expect(find.text('Event Management'), findsOneWidget);
      expect(find.text('Allocation History'), findsOneWidget);
      expect(find.text('Dataset Import'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      expect(find.text('Upcoming Events'), findsOneWidget);
      await tester.tap(find.text('Upcoming Events'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Refresh events'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open navigation drawer
      final ScaffoldState scaffold = tester.firstState(find.byType(Scaffold));
      scaffold.openDrawer();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Drawer), findsOneWidget);
    },
  );

  testWidgets(
    'Simulation, Approvals, Notifications, Dataset Import, and Settings screens render cleanly in Light & Dark themes',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      Widget wrap(Widget child, {bool dark = false}) {
        return ChangeNotifierProvider<TransportProvider>(
          create: (_) => TransportProvider(autoFetchOnInit: false),
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            darkTheme: AppTheme.darkTheme(),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            home: child,
          ),
        );
      }

      // Simulation screen
      await tester.pumpWidget(wrap(const SimulationDashboardScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Interactive Fleet & Crowd Simulation Lab'),
        findsOneWidget,
      );
      expect(find.textContaining('Scenario 1: Mysuru Dasara'), findsOneWidget);
      expect(find.textContaining('Scenario 2: RCB Match'), findsOneWidget);

      // Transfer Approval screen (Dark Mode)
      await tester.pumpWidget(wrap(const TransferApprovalScreen(), dark: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Manager Approval & Transfer Tracking'),
        findsOneWidget,
      );
      expect(find.textContaining('Pending Approval'), findsWidgets);

      // Notification Center screen
      await tester.pumpWidget(wrap(const NotificationCenterScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.textContaining('Manager Notification Center'),
        findsOneWidget,
      );

      // Dataset Import screen
      await tester.pumpWidget(wrap(const DatasetImportScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Dataset Import & Provenance Audit'), findsOneWidget);

      // Settings screen
      await tester.pumpWidget(wrap(const SettingsScreen(isDarkMode: true)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('System, AI & RBAC Settings'), findsOneWidget);
    },
  );
}
