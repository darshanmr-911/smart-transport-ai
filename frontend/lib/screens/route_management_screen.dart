import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'route_analytics_screen.dart';

class RouteManagementScreen extends StatefulWidget {
  const RouteManagementScreen({super.key});

  @override
  State<RouteManagementScreen> createState() => _RouteManagementScreenState();
}

class _RouteManagementScreenState extends State<RouteManagementScreen> {
  Map<String, dynamic>? _payload;
  List<dynamic> _depots = [];
  bool _isLoading = true;
  String? _error;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchManagedRoutes(
        depot: provider.apiDepot,
        search: _searchCtrl.text,
      );
      final depRes = await provider.api.fetchDepots();
      if (!mounted) return;
      setState(() {
        _payload = res;
        _depots = (depRes['depots'] as List<dynamic>?) ?? [];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openCreateRouteDialog() async {
    if (_depots.isEmpty) return;
    int selectedDepotId = ((_depots.first as Map)['id'] as num).toInt();
    final codeCtrl = TextEditingController();
    final origCtrl = TextEditingController();
    final destCtrl = TextEditingController();
    final minCtrl = TextEditingController(text: '2');
    final schedCtrl = TextEditingController(text: '4');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Add Scheduled Route & Service Floor'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: selectedDepotId,
                  decoration: const InputDecoration(labelText: 'Home Depot'),
                  items: _depots.map((raw) {
                    final d = raw as Map<String, dynamic>;
                    return DropdownMenuItem<int>(
                      value: (d['id'] as num).toInt(),
                      child: Text('${d['name']} (${d['code']})'),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => selectedDepotId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Schedule / Route Code (e.g. SCCH-99)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: origCtrl,
                  decoration: const InputDecoration(labelText: 'Origin'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: destCtrl,
                  decoration: const InputDecoration(labelText: 'Destination'),
                ),
                const SizedBox(height: 10),
                FormColumns(
                  children: [
                    SizedBox(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Min Protected Buses',
                        ),
                      ),
                    ),
                    SizedBox(
                      child: TextField(
                        controller: schedCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Scheduled Buses',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await context
                      .read<TransportProvider>()
                      .api
                      .createManagedRoute({
                        'depot_id': selectedDepotId,
                        'code': codeCtrl.text.trim(),
                        'origin': origCtrl.text.trim(),
                        'destination': destCtrl.text.trim(),
                        'min_buses_required': int.tryParse(minCtrl.text) ?? 1,
                        'scheduled_buses': int.tryParse(schedCtrl.text) ?? 2,
                      });
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadData();
                } catch (e) {
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text('Error: $e')));
                }
              },
              child: const Text('Save Route'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editRouteGuarantee(Map<String, dynamic> route) async {
    final minCtrl = TextEditingController(
      text: '${route['min_buses_required']}',
    );
    final schedCtrl = TextEditingController(
      text: '${route['scheduled_buses']}',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Service Protection: ${route['code']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: minCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Minimum Protected Buses (Never Removed)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: schedCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Scheduled Buses'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await context.read<TransportProvider>().api.updateManagedRoute(
                  (route['id'] as num).toInt(),
                  {
                    'min_buses_required': int.tryParse(minCtrl.text) ?? 1,
                    'scheduled_buses': int.tryParse(schedCtrl.text) ?? 1,
                  },
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadData();
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx)
                    .showSnackBar(SnackBar(content: Text('Update failed: $e')));
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final routes = (_payload?['routes'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Route Management & Service Protection'),
        actions: [
          BarAction(
            onPressed: () {
              Navigator.of(context).push(
                SmoothSlideFadeRoute<void>(page: const RouteAnalyticsScreen()),
              );
            },
            icon: const Icon(Icons.analytics_outlined, size: 18),
            label: const Text('Analytics'),
          ),
          if (provider.isManagerOrAdmin)
            IconButton(
              tooltip: 'Add Route',
              icon: const Icon(Icons.add_road_rounded),
              onPressed: _openCreateRouteDialog,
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
            constraints: const BoxConstraints(maxWidth: 1060),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilterHeaderBar(
                    showWeather: false,
                    onFilterChanged: _loadData,
                  ),
                  const SizedBox(height: 12),
                  FormColumns(
                    children: [
                      SizedBox(
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Search schedule code, origin, or destination...',
                            prefixIcon: Icon(Icons.search_rounded),
                            isDense: true,
                          ),
                          onSubmitted: (_) => _loadData(),
                        ),
                      ),
                      FilledButton(
                        onPressed: _loadData,
                        child: const Text('Filter'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_isLoading && _payload == null)
                    const BusLoadingWidget(
                      message: 'Loading scheduled routes & service floors...',
                    )
                  else if (_error != null && _payload == null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Error: $_error'),
                      ),
                    )
                  else ...[
                    Text(
                      '${routes.length} Active Routes Configured',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...routes.take(60).map((raw) {
                      final r = raw as Map<String, dynamic>;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${r['depot_name']} [${r['code']}] · ${r['name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${r['service_type']} · ${r['distance_km']} km (${r['estimated_trip_mins']} min) · '
                                'Capacity: ${r['bus_capacity']} pax · Trips/Bus: ${r['trips_per_bus_per_day']}\n'
                                'Min Protected Service: ${r['min_buses_required']} bus(es) | Scheduled: ${r['scheduled_buses']} bus(es)',
                              ),

                              Wrap(
                                children: [
                                  StatusBadge(
                                    label: 'Min ${r['min_buses_required']}',
                                    compact: true,
                                  ),
                                  if (provider.isManagerOrAdmin)
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                      onPressed: () => _editRouteGuarantee(r),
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
    );
  }
}
