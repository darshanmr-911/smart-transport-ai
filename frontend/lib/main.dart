import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'providers/transport_provider.dart';
import 'screens/ai_recommendations_screen.dart';
import 'screens/alerts_screen.dart';
import 'screens/allocation_history_screen.dart';
import 'screens/bus_allocation_screen.dart';
import 'screens/bus_reallocation_screen.dart';
import 'screens/crowd_monitoring_screen.dart';
import 'screens/dataset_import_screen.dart';
import 'screens/demand_band_routes_screen.dart';
import 'screens/demand_calendar_screen.dart';
import 'screens/demand_prediction_screen.dart';
import 'screens/depot_management_screen.dart';
import 'screens/event_management_screen.dart';
import 'screens/events_festivals_screen.dart';
import 'screens/upcoming_events_screen.dart';
import 'screens/fleet_management_screen.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/live_demand_map_screen.dart';
import 'screens/live_occupancy_screen.dart';
import 'screens/login_screen.dart';
import 'screens/notification_center_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/route_analytics_screen.dart';
import 'screens/route_management_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/simulation_dashboard_screen.dart';
import 'screens/splash_loading_screen.dart';
import 'screens/transfer_approval_screen.dart';

void main() {
  runApp(const SmartTransportApp());
}

class SmartTransportApp extends StatefulWidget {
  const SmartTransportApp({
    super.key,
    this.autoFetchOnInit = true,
    this.requireAuth,
    this.splashDuration = const Duration(milliseconds: 1850),
  });

  final bool autoFetchOnInit;
  final bool? requireAuth;
  final Duration splashDuration;

  @override
  State<SmartTransportApp> createState() => _SmartTransportAppState();
}

class _SmartTransportAppState extends State<SmartTransportApp> {
  bool _isDarkMode = false;

  void _toggleTheme() => setState(() => _isDarkMode = !_isDarkMode);

  Widget _buildModuleScreen(BuildContext context, String routeName) {
    switch (routeName) {
      case '/login':
        return LoginScreen(
          isDarkMode: _isDarkMode,
          onToggleTheme: _toggleTheme,
          onLoginSuccess: () => Navigator.of(context).maybePop(),
        );
      case '/live-map':
        return const LiveDemandMapScreen();
      case '/demand-prediction':
        return const DemandPredictionScreen();
      case '/calendar':
        return const DemandCalendarScreen();
      case '/high-demand-routes':
        return const HighDemandRoutesScreen();
      case '/low-demand-routes':
        return const LowDemandRoutesScreen();
      case '/depot-management':
        return const DepotManagementScreen();
      case '/fleet':
        return const FleetManagementScreen();
      case '/route-management':
        return const RouteManagementScreen();
      case '/routes':
        return const RouteAnalyticsScreen();
      case '/event-management':
        return const EventManagementScreen();
      case '/upcoming-events':
        return const UpcomingEventsScreen();
      case '/events':
        return const EventsFestivalsScreen();
      case '/crowd-monitoring':
        return const CrowdMonitoringScreen();
      case '/occupancy':
        return const LiveOccupancyScreen();
      case '/bus-allocation':
        return const BusAllocationScreen();
      case '/recommendations':
        return const AiRecommendationsScreen();
      case '/transfer-approvals':
        return const TransferApprovalScreen();
      case '/smart-route-reallocation':
        return const BusReallocationScreen.smartRoutes();
      case '/bus-reallocation':
        return const BusReallocationScreen();
      case '/notifications':
        return const NotificationCenterScreen();
      case '/alerts':
        return const AlertsScreen();
      case '/allocation-history':
        return const AllocationHistoryScreen();
      case '/reports':
        return const ReportsScreen();
      case '/dataset-import':
        return const DatasetImportScreen();
      case '/simulation':
        return const SimulationDashboardScreen();
      case '/settings':
        return SettingsScreen(
          isDarkMode: _isDarkMode,
          onToggleTheme: _toggleTheme,
          onOpenLogin: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (ctx) => _buildModuleScreen(ctx, '/login'),
            ),
          ),
        );
      default:
        return const DemandCalendarScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final enforceAuth = widget.requireAuth ?? widget.autoFetchOnInit;

    return ChangeNotifierProvider<TransportProvider>(
      create: (_) => TransportProvider(autoFetchOnInit: widget.autoFetchOnInit),
      child: MaterialApp(
        title: 'Smart Transport AI',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
        home: SplashLoadingScreen(
          splashDuration: widget.splashDuration,
          child: Consumer<TransportProvider>(
            builder: (context, provider, _) {
              if (enforceAuth && !provider.isAuthenticated) {
                return LoginScreen(
                  isDarkMode: _isDarkMode,
                  onToggleTheme: _toggleTheme,
                );
              }
              return HomeDashboardScreen(
                moduleBuilder: _buildModuleScreen,
                isDarkMode: _isDarkMode,
                onToggleTheme: _toggleTheme,
                onOpenLogin: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (ctx) => _buildModuleScreen(ctx, '/login'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
