import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'ai_recommendations_screen.dart';
import 'transfer_approval_screen.dart';

class BusAllocationScreen extends StatefulWidget {
  const BusAllocationScreen({super.key});

  @override
  State<BusAllocationScreen> createState() => _BusAllocationScreenState();
}

class _BusAllocationScreenState extends State<BusAllocationScreen> {
  Map<String, dynamic>? _payload;
  Map<String, dynamic>? _lastRunResult;
  List<dynamic> _events = [];
  int? _selectedEventId;
  bool _isLoading = true;
  bool _isOptimizing = false;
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
      final api = context.read<TransportProvider>().api;
      final res = await api.fetchAllocationRecommendations();
      final evRes = await api.fetchManagedEvents();
      if (!mounted) return;
      final evs = (evRes['events'] as List<dynamic>?) ?? [];
      setState(() {
        _payload = res;
        _events = evs;
        if (_selectedEventId == null && evs.isNotEmpty) {
          _selectedEventId = ((evs.first as Map)['id'] as num).toInt();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _runOptimizer() async {
    final provider = context.read<TransportProvider>();
    setState(() => _isOptimizing = true);
    try {
      final res = await provider.api.runDynamicOptimization({
        'materialize': true,
        if (_selectedEventId != null) 'event_id': _selectedEventId,
      });
      await provider.refreshUnreadNotifications();
      if (!mounted) return;
      setState(() => _lastRunResult = res);
      final createdCount = (res['created_transfers'] as List?)?.length ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'OR-Tools Optimization solved: $createdCount transfer(s) submitted for manager approval.',
          ),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Optimization failed: $e')));
    } finally {
      if (mounted) setState(() => _isOptimizing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final supplies = (_payload?['depot_supply_status'] as List<dynamic>?) ?? [];
    final recs = (_payload?['recommendations'] as List<dynamic>?) ?? [];
    final benchmark = _lastRunResult?['benchmark'] as Map<String, dynamic>?;

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Dynamic Bus Allocation Engine (OR-Tools)'),
        actions: [
          BarAction(
            onPressed: () {
              Navigator.of(context).push(
                SmoothSlideFadeRoute<void>(
                  page: const TransferApprovalScreen(),
                ),
              );
            },
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Approvals'),
          ),
          BarAction(
            onPressed: () {
              Navigator.of(context).push(
                SmoothSlideFadeRoute<void>(
                  page: const AiRecommendationsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.schedule_rounded, size: 18),
            label: const Text('Headways'),
          ),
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
                    message:
                        'Initializing Google OR-Tools SCIP fleet solver...',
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
                                  'Run Constrained Inter-Depot Fleet Optimization',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Protects minimum route service, passenger capacity, crew availability, maintenance exclusions, and minimizes deadhead transfer distance & cost.',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                                const SizedBox(height: 12),
                                FormColumns(
                                  children: [
                                    if (_events.isNotEmpty)
                                      ChoiceField<int>(
                                        label: 'Target Event / Surge',
                                        search: true,
                                        value: _selectedEventId,
                                        options: {
                                          for (final e in _events)
                                            (e['id'] as num).toInt():
                                                "${e['name']} · ${e['current_crowd_estimate']} pax${e['location_name'] == null ? '' : ' · ${e['location_name']}'}",
                                        },
                                        onChanged: (id) => setState(
                                          () => _selectedEventId = id,
                                        ),
                                      ),
                                    FilledButton.icon(
                                      onPressed: _isOptimizing
                                          ? null
                                          : _runOptimizer,
                                      icon: const Icon(
                                        Icons.hub_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        _isOptimizing
                                            ? 'Solving MILP...'
                                            : 'Solve & Recommend Transfers',
                                      ),
                                    ),
                                  ],
                                ),
                                if (benchmark != null) ...[
                                  const Divider(height: 22),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 8,
                                    children: [
                                      StatusBadge(
                                        label:
                                            'Fixed Coverage: ${(benchmark['fixed_allocation'] as Map)['demand_coverage_pct']}%',
                                      ),
                                      StatusBadge(
                                        label:
                                            'Dynamic OR-Tools Coverage: ${(benchmark['dynamic_ortools_allocation'] as Map)['demand_coverage_pct']}%',
                                      ),
                                      StatusBadge(
                                        label:
                                            'Extra Passengers Served: +${(benchmark['improvement'] as Map)['additional_passengers_served']}',
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Depot Releasable Surplus Pool (Minimum Service Protected)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: supplies.map((raw) {
                            final s = raw as Map<String, dynamic>;
                            return SizedBox(
                              width: 245,
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          SizedBox(
                                            child: Text(
                                              '${s['depot_name']}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          StatusBadge(
                                            label:
                                                '+${s['releasable_surplus_buses']} spare',
                                            compact: true,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Serviceable: ${s['serviceable_buses']} · Protected: ${s['min_protected_buses']} · Crew: ${s['available_drivers']}',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Generated Allocation Recommendations (${recs.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (recs.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Text(
                                'No allocation recommendations yet. Click "Solve & Recommend Transfers" above.',
                              ),
                            ),
                          )
                        else
                          ...recs.map((raw) {
                            final r = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        SizedBox(
                                          child: Text(
                                            '${r['source_depot_name']} -> ${r['destination_label']} (${r['recommended_buses_count']} Buses)',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        StatusBadge(
                                          label: '${r['priority']}',
                                          compact: true,
                                        ),

                                        StatusBadge(
                                          label: '${r['status']}',
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Event: ${r['event_name']} · Distance: ${r['distance_km']} km · '
                                      'ETA: ${r['estimated_travel_mins']} min · Cost: ₹${r['estimated_cost_inr']}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${r['reason']}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    if ('${r['alternative_actions']}'
                                        .isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Shortage Mitigation: ${r['alternative_actions']}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFFC62828),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
