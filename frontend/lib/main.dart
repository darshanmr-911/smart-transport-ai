import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'providers/transport_provider.dart';
import 'screens/demand_calendar_screen.dart';
import 'screens/events_festivals_screen.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/module_placeholder_screen.dart';
import 'screens/route_analytics_screen.dart';

void main() {
  runApp(const SmartTransportApp());
}

class SmartTransportApp extends StatelessWidget {
  const SmartTransportApp({super.key, this.autoFetchOnInit = true});

  final bool autoFetchOnInit;

  Widget _buildModuleScreen(BuildContext context, String routeName) {
    switch (routeName) {
      case '/calendar':
        return const DemandCalendarScreen();
      case '/events':
        return const EventsFestivalsScreen();
      case '/routes':
        return const RouteAnalyticsScreen();
      default:
        final item = HomeDashboardScreen.modules.firstWhere(
          (m) => m.routeName == routeName,
          orElse: () => HomeDashboardScreen.modules.first,
        );
        return ModulePlaceholderScreen(
          title: item.title,
          subtitle: item.subtitle,
          icon: item.icon,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<TransportProvider>(
      create: (_) => TransportProvider(autoFetchOnInit: autoFetchOnInit),
      child: MaterialApp(
        title: 'Smart Transport AI',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(),
        home: HomeDashboardScreen(moduleBuilder: _buildModuleScreen),
      ),
    );
  }
}
