import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class DepotManagementScreen extends StatefulWidget {
  const DepotManagementScreen({super.key});

  @override
  State<DepotManagementScreen> createState() => _DepotManagementScreenState();
}

class _DepotManagementScreenState extends State<DepotManagementScreen> {
  Map<String, dynamic>? _payload;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDepots());
  }

  Future<void> _loadDepots() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await context.read<TransportProvider>().api.fetchDepots();
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openCreateDepotDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final cityCtrl = TextEditingController();
    final latCtrl = TextEditingController(text: '12.5218');
    final lngCtrl = TextEditingController(text: '76.8951');
    final capCtrl = TextEditingController(text: '75');
    final resCtrl = TextEditingController(text: '3');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add New Transportation Depot'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(labelText: 'Code (e.g. MDY)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Depot Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: cityCtrl,
                decoration: const InputDecoration(labelText: 'City / Division'),
              ),
              const SizedBox(height: 10),
              FormColumns(
                children: [
                  SizedBox(
                    child: TextField(
                      controller: latCtrl,
                      decoration: const InputDecoration(labelText: 'Latitude'),
                    ),
                  ),
                  SizedBox(
                    child: TextField(
                      controller: lngCtrl,
                      decoration: const InputDecoration(labelText: 'Longitude'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FormColumns(
                children: [
                  SizedBox(
                    child: TextField(
                      controller: capCtrl,
                      decoration: const InputDecoration(labelText: 'Capacity'),
                    ),
                  ),
                  SizedBox(
                    child: TextField(
                      controller: resCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Min Reserve',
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
                await context.read<TransportProvider>().api.createDepot({
                  'code': codeCtrl.text.trim(),
                  'name': nameCtrl.text.trim(),
                  'city': cityCtrl.text.trim(),
                  'latitude': double.tryParse(latCtrl.text) ?? 12.71,
                  'longitude': double.tryParse(lngCtrl.text) ?? 77.28,
                  'total_capacity': int.tryParse(capCtrl.text) ?? 75,
                  'min_reserve_buses': int.tryParse(resCtrl.text) ?? 3,
                });
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadDepots();
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx)
                    .showSnackBar(SnackBar(content: Text('Failed: $e')));
              }
            },
            child: const Text('Create Depot'),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditReserveDialog(Map<String, dynamic> depot) async {
    final capCtrl = TextEditingController(text: '${depot['total_capacity']}');
    final resCtrl = TextEditingController(
      text: '${depot['min_reserve_buses']}',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update ${depot['name']} Thresholds'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: capCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Yard Capacity'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: resCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Protected Minimum Reserve Buses',
              ),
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
                await context.read<TransportProvider>().api.updateDepot(
                  (depot['id'] as num).toInt(),
                  {
                    'total_capacity': int.tryParse(capCtrl.text) ?? 80,
                    'min_reserve_buses': int.tryParse(resCtrl.text) ?? 2,
                  },
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadDepots();
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx)
                    .showSnackBar(SnackBar(content: Text('Update failed: $e')));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final depots = (_payload?['depots'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Depot Network Management'),
        actions: [
          if (provider.isSuperAdmin)
            IconButton(
              tooltip: 'Create Depot',
              icon: const Icon(Icons.add_business_rounded),
              onPressed: _openCreateDepotDialog,
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadDepots,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1060),
            child: _isLoading && _payload == null
                ? const BusLoadingWidget(
                    message: 'Loading KSRTC & BMTC depot network...',
                  )
                : _error != null && _payload == null
                ? Center(
                    child: Card(
                      margin: const EdgeInsets.all(20),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Error: $_error'),
                            const SizedBox(height: 10),
                            FilledButton(
                              onPressed: _loadDepots,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: depots.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Card(
                            child: ListTile(
                              leading: const Icon(Icons.hub_rounded),
                              title: Text(
                                '${depots.length} Registered Depots & Transit Hubs',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: Text(
                                'Network Releasable Surplus Pool: '
                                '${_payload?['total_releasable_surplus'] ?? 0} buses ready for inter-depot transfer',
                              ),
                            ),
                          ),
                        );
                      }
                      final d = depots[index - 1] as Map<String, dynamic>;
                      final fl = (d['fleet'] as Map<String, dynamic>?) ?? {};
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${d['name']} (${d['code']}) · ${d['operator_code']} — ${d['region']}',
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  StatusBadge(
                                    label:
                                        'Surplus: +${fl['releasable_surplus_buses'] ?? 0}',
                                    compact: true,
                                  ),
                                  if (provider.isManagerOrAdmin) ...[
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 19,
                                      ),
                                      onPressed: () =>
                                          _openEditReserveDialog(d),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 14,
                                runSpacing: 6,
                                children: [
                                  Text('Total Buses: ${fl['total_buses']}'),
                                  Text('Operating: ${fl['operating_buses']}'),
                                  Text(
                                    'Available Yard: ${fl['available_surplus_buses']}',
                                  ),
                                  Text(
                                    'Allocated In: ${fl['temporarily_allocated_in']}',
                                  ),
                                  Text(
                                    'Min Protected: ${fl['min_protected_buses']}',
                                  ),
                                  Text(
                                    'Maintenance/Brk: ${(fl['maintenance_buses'] ?? 0) + (fl['breakdown_buses'] ?? 0)}',
                                  ),
                                  Text('Drivers: ${fl['available_drivers']}'),
                                  Text('Routes: ${d['routes_count']}'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
