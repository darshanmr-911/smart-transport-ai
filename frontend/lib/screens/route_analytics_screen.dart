import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/widgets/animated_counter_text.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class RouteAnalyticsScreen extends StatefulWidget {
  const RouteAnalyticsScreen({super.key});

  @override
  State<RouteAnalyticsScreen> createState() => _RouteAnalyticsScreenState();
}

class _RouteAnalyticsScreenState extends State<RouteAnalyticsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedServiceType = 'All';
  String _selectedBadgeFilter = 'All';
  Map<String, dynamic>? _routesData;
  bool _isLoading = true;
  String? _error;

  static const List<String> _serviceTypes = [
    'All',
    'Express',
    'Ordinary',
    'City',
    'Ashwamedha',
  ];

  static const List<String> _badgeFilters = [
    'All',
    'Very High',
    'High',
    'Medium',
    'Low',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRoutes());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadRoutes() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchRoutes(
        depot: provider.apiDepot,
        serviceType: _selectedServiceType,
        weather: provider.selectedWeather,
        search: _searchController.text,
        year: provider.selectedYear,
        month: provider.selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _routesData = res;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final allRoutes = (_routesData?['routes'] as List<dynamic>?) ?? [];
    final badgeCounts =
        (_routesData?['badge_counts'] as Map<String, dynamic>?) ?? {};

    final filteredRoutes = _selectedBadgeFilter == 'All'
        ? allRoutes
        : allRoutes
              .where(
                (r) =>
                    (r as Map<String, dynamic>)['demand_badge'] ==
                    _selectedBadgeFilter,
              )
              .toList();

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Route-Wise Demand Prediction'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadRoutes,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilterHeaderBar(
                          showWeather: true,
                          showPeriod: true,
                          onFilterChanged: _loadRoutes,
                        ),
                        const SizedBox(height: 10),
                        FormColumns(
                          children: [
                            SizedBox(
                              child: TextField(
                                controller: _searchController,
                                onSubmitted: (_) => _loadRoutes(),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 20,
                                  ),
                                  hintText: 'Search route, schedule (SCCH), origin or destination...',
                                  suffixIcon: _searchController.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(
                                            Icons.clear,
                                            size: 18,
                                          ),
                                          onPressed: () {
                                            _searchController.clear();
                                            _loadRoutes();
                                          },
                                        )
                                      : null,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFE2E8F0),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            FilledButton(
                              onPressed: _loadRoutes,
                              child: const Text('Filter'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              const Text(
                                'Service: ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              ..._serviceTypes.map((st) {
                                final selected = _selectedServiceType == st;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(st),
                                    selected: selected,
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) {
                                      setState(() => _selectedServiceType = st);
                                      _loadRoutes();
                                    },
                                  ),
                                );
                              }),
                              const SizedBox(width: 10),
                              const Text(
                                'Demand: ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              ..._badgeFilters.map((bf) {
                                final selected = _selectedBadgeFilter == bf;
                                final countLabel = bf == 'All'
                                    ? '${allRoutes.length}'
                                    : '${badgeCounts[bf] ?? 0}';
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: FilterChip(
                                    label: Text('$bf ($countLabel)'),
                                    selected: selected,
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) {
                                      setState(() => _selectedBadgeFilter = bf);
                                    },
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _isLoading && _routesData == null
                      ? const BusLoadingWidget(
                          message: 'Analyzing route-wise passenger demand...',
                        )
                      : _error != null && _routesData == null
                      ? Center(child: Text('Error: $_error'))
                      : filteredRoutes.isEmpty
                      ? const Center(
                          child: Text('No routes match the selected filters.'),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          primary: false,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          itemCount: filteredRoutes.length,
                          itemBuilder: (context, index) {
                            final r =
                                filteredRoutes[index] as Map<String, dynamic>;
                            return _RoutePredictionTile(route: r);
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoutePredictionTile extends StatelessWidget {
  const _RoutePredictionTile({required this.route});

  final Map<String, dynamic> route;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = (route['demand_badge'] as String?) ?? 'Medium';
    final totalNum = (route['predicted_total'] as num?)?.toInt() ?? 0;
    final shakthi = AppFormatters.number(route['shakthi'] as num?);
    final nonShakthi = AppFormatters.number(route['non_shakthi'] as num?);
    final peakDaily = AppFormatters.number(route['peak_day_demand'] as num?);
    final recBuses = (route['recommended_buses'] as num?)?.toInt() ?? 1;
    final extraBuses = (route['extra_buses_needed'] as num?)?.toInt() ?? 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE3F2FD),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${route['depot']} • #${route['scch_no']}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0D47A1),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(
                  label: (route['service_type'] as String?) ?? 'Ordinary',
                  compact: true,
                ),

                StatusBadge(label: badge),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              (route['route'] as String?) ?? '',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${route['origin']} → ${route['destination']}  (${route['inter_intra']})',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const Divider(height: 18),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _RouteMetric(
                  'Predicted Monthly',
                  '',
                  numericValue: totalNum,
                  suffix: ' pax',
                  bold: true,
                ),
                _RouteMetric('Shakthi / Paid', '$shakthi / $nonShakthi'),
                _RouteMetric('Peak Daily', '$peakDaily pax'),
                _RouteMetric(
                  'Recommended Buses',
                  '$recBuses (${extraBuses > 0 ? '+$extraBuses extra' : 'optimal'})',
                  highlight: extraBuses > 0,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteMetric extends StatelessWidget {
  const _RouteMetric(
    this.label,
    this.value, {
    this.numericValue,
    this.suffix = '',
    this.bold = false,
    this.highlight = false,
  });

  final String label;
  final String value;
  final num? numericValue;
  final String suffix;
  final bool bold;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = TextStyle(
      fontSize: 13,
      fontWeight: bold || highlight ? FontWeight.w800 : FontWeight.w600,
      color: highlight ? const Color(0xFFC62828) : theme.colorScheme.onSurface,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (numericValue != null)
          AnimatedCounterText(
            value: numericValue!,
            suffix: suffix,
            style: textStyle,
          )
        else
          Text(value, style: textStyle),
      ],
    );
  }
}
