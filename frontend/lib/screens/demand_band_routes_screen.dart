import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class HighDemandRoutesScreen extends StatelessWidget {
  const HighDemandRoutesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _DemandBandRoutesView(isHighBand: true);
  }
}

class LowDemandRoutesScreen extends StatelessWidget {
  const LowDemandRoutesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _DemandBandRoutesView(isHighBand: false);
  }
}

class _DemandBandRoutesView extends StatefulWidget {
  const _DemandBandRoutesView({required this.isHighBand});

  final bool isHighBand;

  @override
  State<_DemandBandRoutesView> createState() => _DemandBandRoutesViewState();
}

class _DemandBandRoutesViewState extends State<_DemandBandRoutesView> {
  Map<String, dynamic>? _payload;
  bool _isLoading = true;
  String _timeSlot = 'FULL_DAY';
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRoutes());
  }

  Future<void> _loadRoutes() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchDemandBandRoutes(
        band: widget.isHighBand ? 'high' : 'low',
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        timeSlot: _timeSlot,
      );
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final routes = (_payload?['routes'] as List<dynamic>?) ?? [];
    final title = widget.isHighBand
        ? 'High-Demand Routes (Shortage Priority)'
        : 'Low-Demand Routes (Surplus Donors)';

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: Text(title),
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
            constraints: const BoxConstraints(maxWidth: 1060),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilterHeaderBar(
                    showWeather: true,
                    onFilterChanged: _loadRoutes,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final slot in const [
                        'FULL_DAY',
                        'MORNING_PEAK',
                        'EVENING_PEAK',
                        'MIDDAY',
                      ])
                        ChoiceChip(
                          label: Text(slot),
                          selected: _timeSlot == slot,
                          onSelected: (_) {
                            setState(() => _timeSlot = slot);
                            _loadRoutes();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_isLoading && _payload == null)
                    BusLoadingWidget(
                      message: widget.isHighBand
                          ? 'Detecting high-demand shortage corridors...'
                          : 'Scanning low-demand routes for safe releasable surplus...',
                    )
                  else if (_error != null && _payload == null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Text('Failed to load routes: $_error'),
                            const SizedBox(height: 10),
                            FilledButton(
                              onPressed: _loadRoutes,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (routes.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.isHighBand
                              ? 'No high-demand shortage routes detected for current filter.'
                              : 'No low-demand surplus routes available for current filter.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else ...[
                    Text(
                      '${routes.length} ${widget.isHighBand ? 'High-Demand' : 'Low-Demand'} Corridors Identified',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...routes.take(40).map((raw) {
                      final r = raw as Map<String, dynamic>;
                      final metricLabel = widget.isHighBand
                          ? 'Shortage: +${r['shortage_buses']} buses needed'
                          : 'Surplus: ${r['surplus_buses']} releasable (Min Protected: ${r['min_buses_required']})';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: widget.isHighBand
                                ? const Color(0xFFC62828)
                                      .withValues(alpha: 0.14)
                                : const Color(0xFF2E7D32)
                                      .withValues(alpha: 0.14),
                            child: Icon(
                              widget.isHighBand
                                  ? Icons.trending_up_rounded
                                  : Icons.volunteer_activism_outlined,
                              color: widget.isHighBand
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFF2E7D32),
                            ),
                          ),
                          title: Text(
                            '${r['depot_name']} [${r['route_code']}] · ${r['route_name']}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'Predicted: ${r['predicted_passengers']} pax (${r['service_type']}) · '
                            'Scheduled: ${r['existing_buses']} | Required: ${r['required_buses']}\n$metricLabel',
                          ),
                          isThreeLine: true,
                          trailing: StatusBadge(
                            label: '${r['demand_level']}'.replaceAll('_', ' '),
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
