import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/animated_counter_text.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class FleetManagementScreen extends StatefulWidget {
  const FleetManagementScreen({super.key});

  @override
  State<FleetManagementScreen> createState() => _FleetManagementScreenState();
}

class _FleetManagementScreenState extends State<FleetManagementScreen> {
  Map<String, dynamic>? _fleetPayload;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadFleet());
  }

  Future<void> _loadFleet() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchFleet(
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        year: provider.selectedYear,
        month: provider.selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _fleetPayload = res;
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

  Future<void> _openVehicleInventorySheet(BuildContext context) async {
    final provider = context.read<TransportProvider>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (ctx, scrollCtrl) => FutureBuilder<Map<String, dynamic>>(
          future: provider.api.fetchBuses(depot: provider.apiDepot),
          builder: (ctx, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: BusLoadingWidget(
                  message: 'Loading individual vehicle registrations...',
                  compact: true,
                ),
              );
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Sign in to view vehicle registry: ${snapshot.error}',
                  ),
                ),
              );
            }
            final buses = (snapshot.data?['buses'] as List<dynamic>?) ?? [];
            return ListView.builder(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(16),
              itemCount: buses.length + 1,
              itemBuilder: (ctx, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Vehicle Registry (${buses.length} Buses Shown · Home vs Current Depot)',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                }
                final b = buses[index - 1] as Map<String, dynamic>;
                final displaced = b['is_displaced_from_origin'] == true;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${b['registration_number']} (${b['service_type']} · ${b['capacity']} seats)',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Home: ${b['original_depot']} -> Current: ${b['current_depot']}'
                      '${displaced ? ' [TEMPORARY TRANSFER]' : ''} · Route: ${b['current_route'] ?? 'Yard'}',
                    ),
                    trailing: StatusBadge(
                      label: '${b['status']}',
                      compact: true,
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = (_fleetPayload?['summary'] as Map<String, dynamic>?) ?? {};
    final depots = (_fleetPayload?['depots'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Depot Fleet Management'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => _openVehicleInventorySheet(context),
            icon: const Icon(Icons.commute_rounded, size: 18),
            label: const Text('Vehicle Registry'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadFleet,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: RefreshIndicator(
              onRefresh: _loadFleet,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilterHeaderBar(
                      showWeather: true,
                      showPeriod: true,
                      onFilterChanged: _loadFleet,
                    ),
                    const SizedBox(height: 14),
                    if (_isLoading && _fleetPayload == null)
                      const BusLoadingWidget(
                        message: 'Evaluating depot fleet & bus readiness...',
                      )
                    else if (_error != null && _fleetPayload == null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              Text('Error loading fleet data: $_error'),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: _loadFleet,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      _FleetSummaryGrid(summary: summary),
                      const SizedBox(height: 14),
                      if (depots.isNotEmpty)
                        _FleetVsDemandChartCard(depots: depots),
                      const SizedBox(height: 14),
                      ...depots.map(
                        (d) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _DepotFleetDetailCard(
                            depotData: d as Map<String, dynamic>,
                          ),
                        ),
                      ),
                    ],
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

class _FleetSummaryGrid extends StatelessWidget {
  const _FleetSummaryGrid({required this.summary});

  final Map<String, dynamic> summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = [
      (
        'Total Fleet',
        (summary['total_buses'] as num?)?.toInt() ?? 0,
        Icons.directions_bus_rounded,
        const Color(0xFF0D47A1),
      ),
      (
        'Operating',
        (summary['operating_buses'] as num?)?.toInt() ?? 0,
        Icons.play_circle_fill_rounded,
        const Color(0xFF2E7D32),
      ),
      (
        'Available Spare',
        (summary['available_buses'] as num?)?.toInt() ?? 0,
        Icons.check_circle_rounded,
        const Color(0xFF00796B),
      ),
      (
        'Maintenance',
        (summary['maintenance_buses'] as num?)?.toInt() ?? 0,
        Icons.build_circle_rounded,
        const Color(0xFFEF6C00),
      ),
      (
        'Breakdown',
        (summary['breakdown_buses'] as num?)?.toInt() ?? 0,
        Icons.report_problem_rounded,
        const Color(0xFFC62828),
      ),
      (
        'Reserved',
        (summary['reserved_buses'] as num?)?.toInt() ?? 0,
        Icons.shield_rounded,
        const Color(0xFF6A1B9A),
      ),
    ];

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: items.map((item) {
        final (label, val, icon, color) = item;
        return Container(
          width: 162,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: AppTheme.accentText(theme, color),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedCounterText(
                      value: val,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.accentText(theme, color),
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _FleetVsDemandChartCard extends StatelessWidget {
  const _FleetVsDemandChartCard({required this.depots});

  final List<dynamic> depots;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Fleet Capacity vs AI-Predicted Required Peak Buses',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _ChartLegendDot(
                  color: Color(0xFF2E7D32),
                  label: 'Operating',
                ),
                _ChartLegendDot(
                  color: Color(0xFF00897B),
                  label: 'Deployable',
                ),
                _ChartLegendDot(
                  color: Color(0xFFC62828),
                  label: 'AI Required',
                ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 200,
              child: BarChart(
                duration: const Duration(milliseconds: 650),
                curve: Curves.easeOutCubic,
                BarChartData(
                  alignment: BarChartAlignment.spaceEvenly,
                  borderData: FlBorderData(show: false),
                  gridData: const FlGridData(
                    show: true,
                    drawVerticalLine: false,
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (v, _) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= depots.length) {
                            return const SizedBox.shrink();
                          }
                          final d = depots[idx] as Map<String, dynamic>;
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${d['depot']} Depot',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(depots.length, (idx) {
                    final d = depots[idx] as Map<String, dynamic>;
                    final op = (d['operating_buses'] as num).toDouble();
                    final dep = (d['deployable_buses'] as num).toDouble();
                    final req = (d['required_buses'] as num).toDouble();
                    return BarChartGroupData(
                      x: idx,
                      barsSpace: 6,
                      barRods: [
                        BarChartRodData(
                          toY: op,
                          width: 20,
                          color: const Color(0xFF2E7D32),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                        BarChartRodData(
                          toY: dep,
                          width: 20,
                          color: const Color(0xFF00897B),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                        BarChartRodData(
                          toY: req,
                          width: 20,
                          color: const Color(0xFFC62828),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  const _ChartLegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}

class _DepotFleetDetailCard extends StatelessWidget {
  const _DepotFleetDetailCard({required this.depotData});

  final Map<String, dynamic> depotData;

  @override
  Widget build(BuildContext context) {
    final capStatus =
        (depotData['capacity_status'] as String?) ?? 'Healthy Capacity';
    final peakPax = AppFormatters.number(
      depotData['predicted_peak_day_demand'] as num?,
    );
    final reqBuses = depotData['required_buses'] ?? 0;
    final extraNeeded = depotData['additional_buses_needed'] ?? 0;
    final utilPct = depotData['utilization_pct'] ?? 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${depotData['depot']} Depot (${depotData['month_label']})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: StatusBadge(label: capStatus),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                Text(
                  'Total: ${depotData['total_buses']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text('Operating: ${depotData['operating_buses']}'),
                Text('Available: ${depotData['available_buses']}'),
                Text('Maintenance: ${depotData['maintenance_buses']}'),
                Text('Breakdown: ${depotData['breakdown_buses']}'),
                Text('Reserved: ${depotData['reserved_buses']}'),
              ],
            ),
            const Divider(height: 20),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                Text(
                  'Predicted Peak-Day Load: $peakPax pax',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'AI Required Buses: $reqBuses (+$extraNeeded over operating)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Demand-to-Operating Ratio: $utilPct%',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF0D47A1),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
