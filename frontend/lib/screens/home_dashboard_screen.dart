import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/animated_counter_text.dart';
import '../core/widgets/app_logo.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/provenance_banner.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class DashboardModuleItem {
  const DashboardModuleItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.routeName,
    this.badgeExtractor,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final String routeName;
  final String? Function(Map<String, dynamic> kpis)? badgeExtractor;
}

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({
    super.key,
    this.moduleBuilder,
    this.isDarkMode = false,
    this.onToggleTheme,
    this.onOpenLogin,
  });

  final Widget Function(BuildContext context, String routeName)? moduleBuilder;
  final bool isDarkMode;
  final VoidCallback? onToggleTheme;
  final VoidCallback? onOpenLogin;

  static final List<DashboardModuleItem> dynamicCommandModules = [
    const DashboardModuleItem(
      title: 'Live Demand Map',
      subtitle: 'OSM depots, surplus & transfer vectors',
      icon: Icons.map_rounded,
      accentColor: Color(0xFF00695C),
      routeName: '/live-map',
    ),
    const DashboardModuleItem(
      title: 'Passenger Demand Prediction',
      subtitle: 'XGBoost vs RF vs Ridge & interval ML',
      icon: Icons.psychology_alt_rounded,
      accentColor: Color(0xFF1565C0),
      routeName: '/demand-prediction',
    ),
    const DashboardModuleItem(
      title: 'High-Demand Routes',
      subtitle: 'Critical shortage & peak load corridors',
      icon: Icons.trending_up_rounded,
      accentColor: Color(0xFFC62828),
      routeName: '/high-demand-routes',
    ),
    const DashboardModuleItem(
      title: 'Low-Demand Routes',
      subtitle: 'Protected-floor surplus donor routes',
      icon: Icons.volunteer_activism_rounded,
      accentColor: Color(0xFF2E7D32),
      routeName: '/low-demand-routes',
    ),
    const DashboardModuleItem(
      title: 'Bus Allocation Engine',
      subtitle: 'Google OR-Tools min-cost MILP solver',
      icon: Icons.hub_rounded,
      accentColor: Color(0xFF6A1B9A),
      routeName: '/bus-allocation',
    ),
    const DashboardModuleItem(
      title: 'Transfer Approvals',
      subtitle: '10-stage manager sign-off & dispatch',
      icon: Icons.fact_check_rounded,
      accentColor: Color(0xFFE65100),
      routeName: '/transfer-approvals',
    ),
    const DashboardModuleItem(
      title: 'Bus Reallocation',
      subtitle: 'Post-peak return & cooldown guards',
      icon: Icons.autorenew_rounded,
      accentColor: Color(0xFF0277BD),
      routeName: '/bus-reallocation',
    ),
    const DashboardModuleItem(
      title: 'Simulation Dashboard',
      subtitle: 'Dasara, RCB Stadium & crowd timeline',
      icon: Icons.science_rounded,
      accentColor: Color(0xFFAD1457),
      routeName: '/simulation',
    ),
    const DashboardModuleItem(
      title: 'Crowd Monitoring',
      subtitle: 'Manual, schedule & live surge sliders',
      icon: Icons.sensors_rounded,
      accentColor: Color(0xFFD84315),
      routeName: '/crowd-monitoring',
    ),
    const DashboardModuleItem(
      title: 'Notification Center',
      subtitle: '13-field manager alerts & inline actions',
      icon: Icons.mark_email_unread_rounded,
      accentColor: Color(0xFFB71C1C),
      routeName: '/notifications',
    ),
    const DashboardModuleItem(
      title: 'Depot Management',
      subtitle: '10 KSRTC/BMTC hubs & reserve floors',
      icon: Icons.apartment_rounded,
      accentColor: Color(0xFF37474F),
      routeName: '/depot-management',
    ),
    const DashboardModuleItem(
      title: 'Route Management',
      subtitle: '159 routes & minimum service protection',
      icon: Icons.signpost_rounded,
      accentColor: Color(0xFF00838F),
      routeName: '/route-management',
    ),
    const DashboardModuleItem(
      title: 'Event Management',
      subtitle: 'Festivals, stadium crowds & completion',
      icon: Icons.stadium_rounded,
      accentColor: Color(0xFF880E4F),
      routeName: '/event-management',
    ),
    const DashboardModuleItem(
      title: 'Allocation History',
      subtitle: 'Movement ledger & security audit logs',
      icon: Icons.history_edu_rounded,
      accentColor: Color(0xFF4527A0),
      routeName: '/allocation-history',
    ),
    const DashboardModuleItem(
      title: 'Dataset Import',
      subtitle: 'Excel/CSV cleaner & provenance audit',
      icon: Icons.upload_file_rounded,
      accentColor: Color(0xFF1B5E20),
      routeName: '/dataset-import',
    ),
    const DashboardModuleItem(
      title: 'Settings',
      subtitle: 'RBAC users, AI thresholds & theme',
      icon: Icons.tune_rounded,
      accentColor: Color(0xFF455A64),
      routeName: '/settings',
    ),
  ];

  static final List<DashboardModuleItem> modules = [
    DashboardModuleItem(
      title: 'Demand Calendar',
      subtitle: 'Monthly estimates and Shakthi share',
      icon: Icons.calendar_month_rounded,
      accentColor: const Color(0xFF1565C0),
      routeName: '/calendar',
      badgeExtractor: (kpis) =>
          '${AppFormatters.compact(kpis['predicted_monthly_passengers'] as num?)} pax',
    ),
    const DashboardModuleItem(
      title: 'Upcoming Events',
      subtitle: 'Scheduled dates and planning references',
      icon: Icons.event_available_rounded,
      accentColor: Color(0xFF00695C),
      routeName: '/upcoming-events',
    ),
    const DashboardModuleItem(
      title: 'Events & Festivals',
      subtitle: 'Workbook calendar and simulations',
      icon: Icons.festival_rounded,
      accentColor: Color(0xFFAD1457),
      routeName: '/events',
    ),
    DashboardModuleItem(
      title: 'Route Analytics',
      subtitle: 'Per-route AI predictions & demand badges',
      icon: Icons.alt_route_rounded,
      accentColor: const Color(0xFF00796B),
      routeName: '/routes',
      badgeExtractor: (kpis) => '${kpis['total_routes'] ?? '—'} routes',
    ),
    DashboardModuleItem(
      title: 'Fleet Management',
      subtitle: 'Operating, available & maintenance buses',
      icon: Icons.directions_bus_filled_rounded,
      accentColor: const Color(0xFF283593),
      routeName: '/fleet',
      badgeExtractor: (kpis) => '${kpis['operating_buses'] ?? '—'} active',
    ),
    DashboardModuleItem(
      title: 'AI Recommendations',
      subtitle: 'Extra buses, priority & depot transfers',
      icon: Icons.auto_awesome_rounded,
      accentColor: const Color(0xFF6A1B9A),
      routeName: '/recommendations',
      badgeExtractor: (kpis) =>
          '+${kpis['additional_buses_needed'] ?? '—'} buses',
    ),
    DashboardModuleItem(
      title: 'Live Occupancy',
      subtitle: 'Simulated crowd and seat capacity',
      icon: Icons.groups_rounded,
      accentColor: const Color(0xFFEF6C00),
      routeName: '/occupancy',
      badgeExtractor: (kpis) =>
          '${kpis['overloaded_live_buses'] ?? '—'} overloaded',
    ),
    DashboardModuleItem(
      title: 'Alerts',
      subtitle: 'Capacity, crowd, festival & weather warnings',
      icon: Icons.notifications_active_rounded,
      accentColor: const Color(0xFFC62828),
      routeName: '/alerts',
      badgeExtractor: (kpis) => '${kpis['active_alerts_count'] ?? '—'} active',
    ),
    DashboardModuleItem(
      title: 'Reports',
      subtitle: 'Download PDF & Excel operational reports',
      icon: Icons.picture_as_pdf_rounded,
      accentColor: const Color(0xFF2E7D32),
      routeName: '/reports',
      badgeExtractor: (_) => 'PDF / XLSX',
    ),
  ];

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _staggerController;
  Timer? _poll;
  String? _lastRefreshedAt;
  Object? _lastDashboardRef;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        context.read<TransportProvider>().refreshUnreadNotifications();
      }
    });
    _staggerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _staggerController.dispose();
    super.dispose();
  }

  void _openApiConfigDialog(BuildContext context, TransportProvider provider) {
    final controller = TextEditingController(text: provider.api.baseUrl);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backend API Endpoint'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Django REST API Base URL',
            hintText: 'http://127.0.0.1:8000/api',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              provider.updateApiBaseUrl(controller.text);
              Navigator.pop(ctx);
            },
            child: const Text('Save & Reconnect'),
          ),
        ],
      ),
    );
  }

  void _navigateToModule(BuildContext context, DashboardModuleItem item) {
    if (widget.moduleBuilder == null) return;
    final destination = widget.moduleBuilder!(context, item.routeName);
    Navigator.of(context).push(SmoothSlideFadeRoute<void>(page: destination));
  }

  void _navigateToRouteName(BuildContext context, String routeName) {
    if (widget.moduleBuilder == null) return;
    final destination = widget.moduleBuilder!(context, routeName);
    Navigator.of(context).push(SmoothSlideFadeRoute<void>(page: destination));
  }

  List<DashboardModuleItem> _visible(
    TransportProvider provider,
    List<DashboardModuleItem> items,
  ) {
    if (!provider.isAuthenticated || provider.isManagerOrAdmin) return items;
    const allowed = {
      '/live-map',
      '/crowd-monitoring',
      '/notifications',
      '/simulation',
      '/settings',
      '/calendar',
      '/routes',
      '/events',
      '/upcoming-events',
    };
    return items.where((item) => allowed.contains(item.routeName)).toList();
  }

  Widget _buildNavigationDrawer(
    BuildContext context,
    TransportProvider provider,
  ) {
    final allItems = [
      ..._visible(provider, HomeDashboardScreen.dynamicCommandModules),
      ..._visible(provider, HomeDashboardScreen.modules),
    ];
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF8E1414), Color(0xFFC62828)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      AppLogo(size: 38, borderWidth: 1),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Smart Transport AI',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    provider.isAuthenticated
                        ? '${provider.fullName} · ${provider.userRoleDisplay}'
                        : 'Guest View (Tap Sign In for RBAC)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  ...allItems.map(
                    (item) => ListTile(
                      dense: true,
                      leading: Icon(
                        item.icon,
                        color: AppTheme.accentText(
                          Theme.of(context),
                          item.accentColor,
                        ),
                        size: 20,
                      ),
                      title: Text(
                        item.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        _navigateToModule(context, item);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                provider.isAuthenticated
                    ? Icons.logout_rounded
                    : Icons.login_rounded,
              ),
              title: Text(
                provider.isAuthenticated ? 'Sign Out / Switch Role' : 'Sign In',
              ),
              onTap: () async {
                Navigator.of(context).pop();
                if (provider.isAuthenticated) {
                  await provider.logout();
                } else {
                  widget.onOpenLogin?.call();
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final theme = Theme.of(context);
    final dashboard = provider.dashboardData;
    final kpis = (dashboard?['kpis'] as Map<String, dynamic>?) ?? {};
    final weatherInfo = (dashboard?['weather'] as Map<String, dynamic>?) ?? {};
    final modules = _visible(provider, HomeDashboardScreen.modules);
    final dynamicModules = _visible(
      provider,
      HomeDashboardScreen.dynamicCommandModules,
    );

    return Scaffold(
      drawer: _buildNavigationDrawer(context, provider),
      appBar: AppBar(
        titleSpacing: 4,
        title: const Row(
          children: [
            AppLogo(size: 30, borderWidth: 1),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Smart Transport AI',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Manager Notification Center',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            onPressed: () => _navigateToRouteName(context, '/notifications'),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_outlined),
                if (provider.unreadNotificationsCount > 0)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFC107),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${provider.unreadNotificationsCount}',
                        style: const TextStyle(
                          color: Colors.black,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: provider.isAuthenticated
                ? '${provider.userRoleDisplay} — Settings'
                : 'Sign In',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: Icon(
              provider.isAuthenticated
                  ? Icons.manage_accounts_rounded
                  : Icons.login_rounded,
            ),
            onPressed: () => provider.isAuthenticated
                ? _navigateToRouteName(context, '/settings')
                : widget.onOpenLogin?.call(),
          ),
          IconButton(
            tooltip: widget.isDarkMode
                ? 'Switch to light mode'
                : 'Switch to dark mode',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, animation) => RotationTransition(
                turns: Tween<double>(begin: 0.78, end: 1).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                widget.isDarkMode
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                key: ValueKey(widget.isDarkMode),
              ),
            ),
            onPressed: widget.onToggleTheme,
          ),
          IconButton(
            tooltip: 'Configure API Endpoint',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: const Icon(Icons.settings_ethernet_rounded),
            onPressed: () => _openApiConfigDialog(context, provider),
          ),
          IconButton(
            tooltip: 'Refresh Predictions',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: provider.isLoadingDashboard
                ? null
                : provider.refreshDashboard,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),
            child: RefreshIndicator(
              onRefresh: provider.refreshDashboard,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DashboardWelcomeCard(
                      depot: provider.selectedDepotLabel,
                      isLoading: provider.isLoadingDashboard,
                    ),
                    const SizedBox(height: 14),
                    const FilterHeaderBar(showWeather: true, showPeriod: true),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: _WeatherAdvisoryBanner(
                        key: ValueKey(provider.selectedWeather),
                        condition: provider.selectedWeather,
                        advisory: weatherInfo['advisory'] as String?,
                        delayMins:
                            (weatherInfo['expected_delay_mins'] as num?)
                                ?.toInt() ??
                            0,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Builder(
                      builder: (_) {
                        if (dashboard != null &&
                            !identical(dashboard, _lastDashboardRef)) {
                          _lastDashboardRef = dashboard;
                          _lastRefreshedAt = DateTime.now().toIso8601String();
                        }
                        final connState = provider.isLoadingDashboard
                            ? 'UPDATING'
                            : (provider.dashboardError != null &&
                                    dashboard == null
                                ? 'DISCONNECTED'
                                : (provider.dashboardError != null
                                    ? 'STALE_DATA'
                                    : 'SIMULATION_MODE'));
                        return CompactDataStatusBar(
                          connectionState: connState,
                          provenanceTags: const [
                            'HISTORICAL_DATA',
                            'AI_PREDICTION',
                            'SIMULATED_DATA',
                          ],
                          dashboardRefreshedAt: _lastRefreshedAt,
                          sourceObservationPeriod:
                              dashboard?['month_label'] as String?,
                          staleWarning: provider.dashboardError != null &&
                              dashboard != null,
                          onRefresh: provider.isLoadingDashboard
                              ? null
                              : provider.refreshDashboard,
                          infoButtonLabel: 'View Data Information',
                          statusBreakdown: {
                            'Backend API': provider.dashboardError == null,
                            'Historical Dataset': dashboard != null,
                            'Live KSRTC Feed': false,
                          },
                          requiredIntegrations: const [
                            'Authorized KSRTC passenger data API',
                            'GPS or vehicle tracking integration',
                            'Electronic ticketing machine (ETM) integration',
                            'Depot fleet management integration',
                            'Bus scheduling and dispatch integration',
                            'Authorized event information sources',
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    provider.dashboardError != null && dashboard == null
                        ? _BackendConnectionBanner(
                            error: provider.dashboardError!,
                            baseUrl: provider.api.baseUrl,
                            onRetry: provider.refreshDashboard,
                          )
                        : _ExecutiveKpiStrip(
                            kpis: kpis,
                            monthLabel:
                                (dashboard?['month_label'] as String?) ??
                                'Period unavailable',
                            isLoading: provider.isLoadingDashboard,
                          ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'AI Transit Intelligence Modules',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: provider.selectedDepotLabel,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 760;
                        final aspectRatio = isWide ? 2.45 : (constraints.maxWidth < 380 ? 1.0 : 1.15);
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: modules.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: aspectRatio,
                              ),
                          itemBuilder: (context, index) {
                            final item = modules[index];
                            final chipText = kpis.isNotEmpty
                                ? item.badgeExtractor?.call(kpis)
                                : null;

                            final start = (index * 0.075).clamp(0.0, 0.65);
                            final end = (start + 0.40).clamp(0.0, 1.0);
                            final curvedAnim = CurvedAnimation(
                              parent: _staggerController,
                              curve: Interval(
                                start,
                                end,
                                curve: Curves.easeOutCubic,
                              ),
                            );

                            return AnimatedBuilder(
                              animation: curvedAnim,
                              builder: (context, child) {
                                final v = curvedAnim.value;
                                return Opacity(
                                  opacity: v,
                                  child: Transform.translate(
                                    offset: Offset(0, 22 * (1 - v)),
                                    child: child,
                                  ),
                                );
                              },
                              child: _ModuleGridCard(
                                item: item,
                                chipText: chipText,
                                onTap: () => _navigateToModule(context, item),
                              ),
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Dynamic Fleet Allocation, Reallocation & Simulation Suite',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (provider.isAuthenticated) ...[
                          const SizedBox(width: 8),
                          StatusBadge(
                            label: provider.userRoleDisplay,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 760;
                        final aspectRatio = isWide ? 2.45 : (constraints.maxWidth < 380 ? 1.0 : 1.15);
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: dynamicModules.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: aspectRatio,
                              ),
                          itemBuilder: (context, index) {
                            final item = dynamicModules[index];
                            return _ModuleGridCard(
                              item: item,
                              onTap: () => _navigateToModule(context, item),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardWelcomeCard extends StatelessWidget {
  const _DashboardWelcomeCard({required this.depot, required this.isLoading});

  final String depot;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 19, 18, 19),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF8E1414), Color(0xFFC62828), Color(0xFFD32F2F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFC62828).withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GOOD ${_greeting()},',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Your transit network, at a glance',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: isLoading
                            ? const Color(0xFFFFD166)
                            : const Color(0xFF8BE3A5),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.28),
                            blurRadius: 7,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        isLoading
                            ? 'Refreshing live intelligence'
                            : '$depot · Network overview',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.88, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
              ),
              child: const Icon(
                Icons.directions_bus_filled_rounded,
                color: Colors.white,
                size: 33,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'MORNING';
    if (hour < 17) return 'AFTERNOON';
    return 'EVENING';
  }
}

class _WeatherAdvisoryBanner extends StatelessWidget {
  const _WeatherAdvisoryBanner({
    super.key,
    required this.condition,
    this.advisory,
    required this.delayMins,
  });

  final String condition;
  final String? advisory;
  final int delayMins;

  @override
  Widget build(BuildContext context) {
    final isAdverse = condition != 'Normal';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? isAdverse
              ? const Color(0xFF302719)
              : const Color(0xFF1B3024)
        : isAdverse
        ? const Color(0xFFFFF8E1)
        : const Color(0xFFE8F5E9);
    final borderColor = isDark
        ? isAdverse
              ? const Color(0xFF795A2C)
              : const Color(0xFF3F7652)
        : isAdverse
        ? const Color(0xFFFFCC80)
        : const Color(0xFFA5D6A7);
    final iconColor = isDark
        ? isAdverse
              ? const Color(0xFFFFC46B)
              : const Color(0xFF8FE0A7)
        : isAdverse
        ? const Color(0xFFE65100)
        : const Color(0xFF2E7D32);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(
            FilterHeaderBar.weatherIcon(condition),
            color: iconColor,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              advisory ??
                  (isAdverse
                      ? '$condition active: AI demand surge & delay buffer applied.'
                      : 'Normal weather conditions — schedules operating on regular headway.'),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFFE8F2EA)
                    : const Color(0xFF26352A),
              ),
            ),
          ),
          if (delayMins > 0) ...[
            const SizedBox(width: 8),
            StatusBadge(label: '+$delayMins min delay', compact: true),
          ],
        ],
      ),
    );
  }
}

class _BackendConnectionBanner extends StatelessWidget {
  const _BackendConnectionBanner({
    required this.error,
    required this.baseUrl,
    required this.onRetry,
  });

  final String error;
  final String baseUrl;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEF9A9A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: Color(0xFFC62828)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Waiting for Django API at $baseUrl. Start backend server and tap Retry.',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _ExecutiveKpiStrip extends StatelessWidget {
  const _ExecutiveKpiStrip({
    required this.kpis,
    required this.monthLabel,
    required this.isLoading,
  });

  final Map<String, dynamic> kpis;
  final String monthLabel;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isLoading && kpis.isEmpty) {
      return const Card(
        child: BusLoadingWidget(
          message: 'Analyzing passenger demand...',
          compact: true,
        ),
      );
    }

    final totalPaxNum =
        (kpis['predicted_monthly_passengers'] as num?)?.toInt() ?? 0;
    final shakthiPct = kpis['shakthi_share_pct'] ?? 0;
    final peakDayNum = (kpis['peak_day_demand'] as num?)?.toInt() ?? 0;
    final opBuses = (kpis['operating_buses'] as num?)?.toInt() ?? 0;
    final availBuses = (kpis['available_buses'] as num?)?.toInt() ?? 0;
    final extraBuses = (kpis['additional_buses_needed'] as num?)?.toInt() ?? 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI Forecast Snapshot ($monthLabel)',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (kpis['demand_badge'] != null) ...[
                  const SizedBox(width: 8),
                  StatusBadge(
                    label: '${kpis['demand_badge']} Demand',
                    compact: true,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                _MiniKpiTile(
                  label: 'Predicted Passengers',
                  numericValue: totalPaxNum,
                  sub: 'Shakthi Share: $shakthiPct%',
                  color: const Color(0xFF0D47A1),
                ),
                _MiniKpiTile(
                  label: 'Peak-Day Ridership',
                  numericValue: peakDayNum,
                  sub: 'Highest single-day load',
                  color: const Color(0xFFAD1457),
                ),
                _MiniKpiTile(
                  label: 'Fleet Operating / Spare',
                  numericValue: opBuses,
                  valueSuffix: ' / $availBuses',
                  sub: 'Extra Needed: +$extraBuses buses',
                  color: const Color(0xFF00796B),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniKpiTile extends StatelessWidget {
  const _MiniKpiTile({
    required this.label,
    required this.numericValue,
    this.valueSuffix = '',
    required this.sub,
    required this.color,
  });

  final String label;
  final num numericValue;
  final String valueSuffix;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 195,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          AnimatedCounterText(
            value: numericValue,
            suffix: valueSuffix,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppTheme.accentText(theme, color),
            ),
          ),
          Text(
            sub,
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleGridCard extends StatefulWidget {
  const _ModuleGridCard({
    required this.item,
    required this.onTap,
    this.chipText,
  });

  final DashboardModuleItem item;
  final VoidCallback onTap;
  final String? chipText;

  @override
  State<_ModuleGridCard> createState() => _ModuleGridCardState();
}

class _ModuleGridCardState extends State<_ModuleGridCard> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    return AnimatedScale(
      scale: _isPressed ? 0.96 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      child: Card(
        clipBehavior: Clip.antiAlias,
        elevation: _isPressed ? 0 : 1,
        child: InkWell(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapCancel: () => setState(() => _isPressed = false),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            item.accentColor.withValues(alpha: 0.16),
                            item.accentColor.withValues(alpha: 0.07),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        item.icon,
                        color: AppTheme.accentText(
                          Theme.of(context),
                          item.accentColor,
                        ),
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (widget.chipText != null)
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            widget.chipText!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accentText(
                                Theme.of(context),
                                item.accentColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: AppTheme.accentText(
                            Theme.of(context),
                            item.accentColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
