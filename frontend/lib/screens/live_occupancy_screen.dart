import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class LiveOccupancyScreen extends StatefulWidget {
  const LiveOccupancyScreen({super.key});

  @override
  State<LiveOccupancyScreen> createState() => _LiveOccupancyScreenState();
}

class _LiveOccupancyScreenState extends State<LiveOccupancyScreen> {
  String _selectedStatus = 'All';
  Map<String, dynamic>? _occupancyData;
  bool _isLoading = true;
  bool _isSimulating = false;
  String? _error;

  static const List<String> _statuses = ['All', 'Overloaded', 'High', 'Normal'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOccupancy());
  }

  Future<void> _loadOccupancy() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchLiveOccupancy(
        depot: provider.apiDepot,
        status: _selectedStatus,
      );
      if (!mounted) return;
      setState(() {
        _occupancyData = res;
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

  Future<void> _simulateCrowd() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isSimulating = true;
      _error = null;
    });
    try {
      final res = await provider.api.simulateLiveOccupancy(
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        status: _selectedStatus,
      );
      if (!mounted) return;
      setState(() {
        _occupancyData = res;
      });
      provider.refreshDashboard();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Simulated live passenger telemetry across tracked buses.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Simulation failed: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _isSimulating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = (_occupancyData?['summary'] as Map<String, dynamic>?) ?? {};
    final buses = (_occupancyData?['buses'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Simulated bus occupancy'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadOccupancy,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilterHeaderBar(
                        showWeather: true,
                        onFilterChanged: _loadOccupancy,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ..._statuses.map((st) {
                            final selected = _selectedStatus == st;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(st),
                                selected: selected,
                                showCheckmark: false,
                                onSelected: (_) {
                                  setState(() => _selectedStatus = st);
                                  _loadOccupancy();
                                },
                              ),
                            );
                          }),
                          FilledButton.icon(
                            onPressed: _isSimulating ? null : _simulateCrowd,
                            icon: Icon(
                              _isSimulating
                                  ? Icons.directions_bus_filled_rounded
                                  : Icons.bolt_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _isSimulating
                                  ? 'Simulating...'
                                  : 'Simulate crowd',
                            ),
                          ),
                        ],
                      ),
                      if (summary.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          children: [
                            StatusBadge(
                              label:
                                  'Tracked: ${summary['total_tracked_buses']} buses (50 seats)',
                              compact: true,
                            ),
                            StatusBadge(
                              label:
                                  'Overloaded: ${summary['overloaded_count']}',
                              compact: true,
                              pulse:
                                  ((summary['overloaded_count'] as num?)
                                          ?.toInt() ??
                                      0) >
                                  0,
                            ),
                            StatusBadge(
                              label: 'High: ${summary['high_count']}',
                              compact: true,
                            ),
                            StatusBadge(
                              label: 'Normal: ${summary['normal_count']}',
                              compact: true,
                            ),
                            StatusBadge(
                              label:
                                  'Avg Load: ${summary['average_occupancy_pct']}%',
                              compact: true,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _isLoading && _occupancyData == null
                      ? const BusLoadingWidget(
                          message: 'Loading simulated occupancy…',
                        )
                      : _error != null && _occupancyData == null
                      ? Center(child: Text('Error: $_error'))
                      : buses.isEmpty
                      ? const Center(
                          child: Text(
                            'No buses match the selected occupancy filter.',
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          primary: false,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          itemCount: buses.length,
                          itemBuilder: (context, idx) {
                            final bus = buses[idx] as Map<String, dynamic>;
                            return LiveBusOccupancyCard(bus: bus);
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

class LiveBusOccupancyCard extends StatelessWidget {
  const LiveBusOccupancyCard({super.key, required this.bus});

  final Map<String, dynamic> bus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cap = (bus['capacity'] as num?)?.toInt() ?? 0;
    final pax = (bus['current_passengers'] as num?)?.toInt() ?? 0;
    final status = (bus['status'] as String?) ?? 'Normal';
    final occPct = cap > 0 ? 100 * pax / cap : null;
    final barColor = AppTheme.badgeColor(status);
    final progress = ((occPct ?? 0) / 100).clamp(0.0, 1.0);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.directions_bus_filled_rounded,
                  color: AppTheme.accentText(theme, barColor),
                  size: 22,
                ),

                Text(
                  '${bus['bus_number']}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),

                Text(
                  '(${bus['depot']} • #${bus['scch_no']})',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                StatusBadge(label: status),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${bus['route']}  •  ${bus['service_type']}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: progress),
                duration: const Duration(milliseconds: 550),
                curve: Curves.easeOutCubic,
                builder: (context, animatedProgress, _) {
                  return LinearProgressIndicator(
                    value: animatedProgress,
                    minHeight: 9,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(barColor),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Current Passengers: $pax / $cap Capacity',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                Text(
                  occPct == null
                      ? 'Capacity unavailable'
                      : '${occPct.toStringAsFixed(occPct % 1 == 0 ? 0 : 1)}% Full',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.accentText(theme, barColor),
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
