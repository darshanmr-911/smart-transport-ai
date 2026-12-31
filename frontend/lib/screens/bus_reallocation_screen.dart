import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class BusReallocationScreen extends StatefulWidget {
  const BusReallocationScreen({super.key});

  @override
  State<BusReallocationScreen> createState() => _BusReallocationScreenState();
}

class _BusReallocationScreenState extends State<BusReallocationScreen> {
  Map<String, dynamic>? _payload;
  Map<String, dynamic>? _lastTrigger;
  bool _isLoading = true;
  bool _isEvaluating = false;
  bool _forceEventCompleted = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await context
          .read<TransportProvider>()
          .api
          .fetchReallocationStatus();
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _triggerReallocation() async {
    final provider = context.read<TransportProvider>();
    setState(() => _isEvaluating = true);
    try {
      final res = await provider.api.triggerReallocationEvaluation({
        'force_event_completed': _forceEventCompleted,
        'materialize': true,
      });
      await provider.refreshUnreadNotifications();
      if (!mounted) return;
      setState(() => _lastTrigger = res);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Evaluated ${res['evaluated_active_transfers']} active deployments -> '
            '${res['recommendations_count']} return/reallocation recommendation(s) generated.',
          ),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Reallocation evaluation failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isEvaluating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final displaced = (_payload?['displaced_buses'] as List<dynamic>?) ?? [];
    final transfers =
        (_payload?['active_or_recent_reallocation_transfers']
            as List<dynamic>?) ??
        [];
    final liveEval =
        (_lastTrigger ?? _payload?['live_evaluation']) as Map<String, dynamic>?;
    final decisions = (liveEval?['decisions'] as List<dynamic>?) ?? [];
    final guards = (liveEval?['skipped_by_guards'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Automatic Bus Reallocation & Home Return'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadData,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: _isLoading && _payload == null
                ? const BusLoadingWidget(
                    message: 'Checking displaced buses, cooldowns & post-peak demand drops...',
                  )
                : _error != null && _payload == null
                ? Center(child: Text('Error: $_error'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Continuous Post-Peak Demand Drop Monitor',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Compares original home-depot requirements against secondary high-demand shortages while enforcing minimum assignment duration and cooldown guards.',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    FilterChip(
                                      label: const Text(
                                        'Post-Event Completion Mode (Bypass Cooldown)',
                                      ),
                                      selected: _forceEventCompleted,
                                      onSelected: (v) => setState(
                                        () => _forceEventCompleted = v,
                                      ),
                                    ),
                                    FilledButton.icon(
                                      onPressed: _isEvaluating
                                          ? null
                                          : _triggerReallocation,
                                      icon: const Icon(
                                        Icons.autorenew_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        _isEvaluating ? 'Evaluating...' : 'Evaluate Return / Reallocation Now',
                                      ),
                                    ),
                                  ],
                                ),
                                if (guards.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'Anti-Thrashing Guards Active (${guards.length}): '
                                    '${guards.map((g) => '${(g as Map)['transfer_code']} [${g['guard']}]').join(', ')}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (decisions.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          const Text(
                            'Recommended Post-Peak Return / Reallocation Plans',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...decisions.map((raw) {
                            final d = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                title: Text(
                                  '${d['from_depot_name']} -> ${d['destination_label']} (${d['buses_to_move']} Buses)',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                subtitle: Text(
                                  '${d['action_mode']} · Demand Drop: -${d['demand_drop_pct']}% · '
                                  'Distance: ${d['distance_km']} km (${d['estimated_travel_mins']} min)\n${d['reason']}',
                                ),
                                isThreeLine: true,
                                trailing: const StatusBadge(
                                  label: 'Reallocate',
                                  compact: true,
                                ),
                              ),
                            );
                          }),
                        ],
                        const SizedBox(height: 14),
                        Text(
                          'Displaced Temporary Buses (${displaced.length} Currently Away From Home Depot)',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (displaced.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(18),
                              child: Text(
                                'All fleet vehicles are currently operating at their original home depots.',
                              ),
                            ),
                          )
                        else
                          ...displaced.take(25).map((raw) {
                            final b = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: const Icon(
                                  Icons.swap_horiz_rounded,
                                  color: Color(0xFF6A1B9A),
                                ),
                                title: Text(
                                  '${b['registration_number']} · Home: ${b['original_depot']} -> Current: ${b['current_depot']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'Route: ${b['current_route'] ?? 'Standby'} · Cooldown Active: ${b['in_cooldown']}',
                                ),
                                trailing: StatusBadge(
                                  label: '${b['status']}',
                                  compact: true,
                                ),
                              ),
                            );
                          }),
                        if (transfers.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text(
                            'Active & Completed Reallocation Transfers (${transfers.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...transfers.map((raw) {
                            final t = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text(
                                  '${t['transfer_code']}: ${t['source_depot_name']} -> ${t['destination_label']} (${t['buses_count']} buses)',
                                ),
                                subtitle: Text('${t['reason']}'),
                                trailing: StatusBadge(
                                  label: '${t['lifecycle_status']}',
                                  compact: true,
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
