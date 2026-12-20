import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'providers/transport_provider.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/module_placeholder_screen.dart';

void main() {
  runApp(const SmartTransportApp());
}

class SmartTransportApp extends StatelessWidget {
  const SmartTransportApp({super.key, this.autoFetchOnInit = true});

  final bool autoFetchOnInit;

  Widget _buildModuleScreen(BuildContext context, String routeName) {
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
