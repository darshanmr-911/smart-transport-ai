import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'providers/transport_provider.dart';
import 'screens/ai_recommendations_screen.dart';
import 'screens/alerts_screen.dart';
import 'screens/demand_calendar_screen.dart';
import 'screens/events_festivals_screen.dart';
import 'screens/fleet_management_screen.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/live_occupancy_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/route_analytics_screen.dart';
import 'screens/splash_loading_screen.dart';

void main() {
  runApp(const SmartTransportApp());
}

class SmartTransportApp extends StatefulWidget {
  const SmartTransportApp({
    super.key,
    this.autoFetchOnInit = true,
    this.splashDuration = const Duration(milliseconds: 1850),
  });

  final bool autoFetchOnInit;
  final Duration splashDuration;

  @override
  State<SmartTransportApp> createState() => _SmartTransportAppState();
}

class _SmartTransportAppState extends State<SmartTransportApp> {
  bool _isDarkMode = false;

  Widget _buildModuleScreen(BuildContext context, String routeName) {
    switch (routeName) {
      case '/calendar':
        return const DemandCalendarScreen();
      case '/events':
        return const EventsFestivalsScreen();
      case '/routes':
        return const RouteAnalyticsScreen();
      case '/fleet':
        return const FleetManagementScreen();
      case '/recommendations':
        return const AiRecommendationsScreen();
      case '/occupancy':
        return const LiveOccupancyScreen();
      case '/alerts':
        return const AlertsScreen();
      case '/reports':
        return const ReportsScreen();
      default:
        return const DemandCalendarScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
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
          child: HomeDashboardScreen(
            moduleBuilder: _buildModuleScreen,
            isDarkMode: _isDarkMode,
            onToggleTheme: () => setState(() => _isDarkMode = !_isDarkMode),
          ),
        ),
      ),
    );
  }
}
