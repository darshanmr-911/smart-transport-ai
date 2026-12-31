import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class AiRecommendationsScreen extends StatefulWidget {
  const AiRecommendationsScreen({super.key});

  @override
  State<AiRecommendationsScreen> createState() =>
      _AiRecommendationsScreenState();
}

class _AiRecommendationsScreenState extends State<AiRecommendationsScreen> {
  Map<String, dynamic>? _recPayload;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRecommendations());
  }

  Future<void> _loadRecommendations() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchRecommendations(
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        year: provider.selectedYear,
        month: provider.selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _recPayload = res;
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
    final theme = Theme.of(context);
    final transfers =
        (_recPayload?['inter_depot_transfers'] as List<dynamic>?) ?? [];
    final routeRecs =
        (_recPayload?['route_recommendations'] as List<dynamic>?) ?? [];
    final weather = (_recPayload?['weather'] as Map<String, dynamic>?) ?? {};

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('AI Bus Allocation & Route Recommendations'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadRecommendations,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: RefreshIndicator(
              onRefresh: _loadRecommendations,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilterHeaderBar(
                      showWeather: true,
                      showPeriod: true,
                      onFilterChanged: _loadRecommendations,
                    ),
                    const SizedBox(height: 14),
                    if (_isLoading && _recPayload == null)
                      const BusLoadingWidget(
                        message:
                            'Computing AI bus allocations & depot transfers...',
                      )
                    else if (_error != null && _recPayload == null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              Text('Error loading AI recommendations: $_error'),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: _loadRecommendations,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      if (weather.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: theme.brightness == Brightness.dark
                                ? const Color(0xFF2B1D32)
                                : const Color(0xFFF3E5F5),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: theme.brightness == Brightness.dark
                                  ? const Color(0xFF704D7C)
                                  : const Color(0xFFCE93D8),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                color: theme.brightness == Brightness.dark
                                    ? const Color(0xFFD3A0E3)
                                    : const Color(0xFF6A1B9A),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Weather Factor (${weather['condition']}): ${weather['advisory']}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.brightness == Brightness.dark
                                        ? const Color(0xFFF1E6F4)
                                        : const Color(0xFF38283D),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      const Text(
                        'Inter-Depot Bus Transfer Recommendations',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...transfers.map((tr) {
                        final t = tr as Map<String, dynamic>;
                        return Card(
                          color: theme.brightness == Brightness.dark
                              ? const Color(0xFF1B2633)
                              : const Color(0xFFEFF6FF),
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    Icon(
                                      Icons.swap_horiz_rounded,
                                      color: theme.brightness == Brightness.dark
                                          ? const Color(0xFF90CAF9)
                                          : const Color(0xFF0D47A1),
                                      size: 26,
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      child: Text(
                                        'Transfer ${t['buses_to_transfer']} Spare Buses: ${t['from_depot']} → ${t['to_depot']}',
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color:
                                              theme.brightness ==
                                                  Brightness.dark
                                              ? const Color(0xFF90CAF9)
                                              : const Color(0xFF0D47A1),
                                        ),
                                      ),
                                    ),
                                    StatusBadge(
                                      label: '${t['priority']} Priority',
                                      compact: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Corridor: ${t['corridor']}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  (t['reason'] as String?) ?? '',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 8),
                      Text(
                        'Prioritized Route Extra Bus Allocations (${routeRecs.length})',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...routeRecs.map((item) {
                        final r = item as Map<String, dynamic>;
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
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: const Color(0xFF0D47A1),
                                      child: Text(
                                        '#${r['rank']}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      child: Text(
                                        '${r['route']} (${r['depot']} • #${r['scch_no']})',
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    StatusBadge(
                                      label:
                                          (r['priority'] as String?) ??
                                          'Priority 2 - High',
                                      compact: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 16,
                                  runSpacing: 6,
                                  children: [
                                    Text(
                                      'Service: ${r['service_type']}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Text(
                                      'Peak Daily: ${AppFormatters.number(r['peak_day_demand'] as num?)} pax',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Allocation: ${r['current_buses']} → ${r['recommended_buses']} buses (+${r['extra_buses']} extra)',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFC62828),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.tips_and_updates_outlined,
                                      size: 15,
                                      color: Color(0xFF00796B),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Action: ${r['action']}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF00796B),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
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
      ),
    );
  }
}
