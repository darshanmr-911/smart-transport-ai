import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'live_occupancy_screen.dart';

class CrowdMonitoringScreen extends StatefulWidget {
  const CrowdMonitoringScreen({super.key});

  @override
  State<CrowdMonitoringScreen> createState() => _CrowdMonitoringScreenState();
}

class _CrowdMonitoringScreenState extends State<CrowdMonitoringScreen> {
  Map<String, dynamic>? _crowdPayload;
  Map<String, dynamic>? _driverPayload;
  List<dynamic> _depots = [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _error;

  int? _selectedDepotId;
  String _selectedSource = 'MANUAL_MANAGER';
  double _dynamicCrowdSlider = 2750;
  int _existingBuses = 40;
  final _locationCtrl = TextEditingController(
    text: 'Mysuru Central Bus Terminal',
  );
  Map<String, dynamic>? _latestResponse;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  @override
  void dispose() {
    _locationCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final crowd = await provider.api.fetchCrowdObservations();
      final dep = await provider.api.fetchDepots();
      Map<String, dynamic>? drv;
      if (provider.isDriver) {
        drv = await provider.api.fetchDriverAssignments();
      }
      if (!mounted) return;
      final depList = (dep['depots'] as List<dynamic>?) ?? [];
      setState(() {
        _crowdPayload = crowd;
        _depots = depList;
        _driverPayload = drv;
        if (_selectedDepotId == null && depList.isNotEmpty) {
          final mys = depList.firstWhere(
            (d) => (d as Map)['code'] == 'MYS',
            orElse: () => depList.first,
          );
          _selectedDepotId = ((mys as Map)['id'] as num).toInt();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _submitCrowdReport() async {
    final provider = context.read<TransportProvider>();
    setState(() => _isSubmitting = true);
    try {
      final res = await provider.api.reportCrowdObservation({
        if (_selectedDepotId != null) 'depot_id': _selectedDepotId,
        'location_name': _locationCtrl.text.trim(),
        'observed_crowd_count': _dynamicCrowdSlider.round(),
        'existing_buses': _existingBuses,
        'bus_capacity': 50,
        'source': _selectedSource,
        'auto_recommend_transfers': true,
      });
      await provider.refreshUnreadNotifications();
      if (!mounted) return;
      setState(() => _latestResponse = res);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['is_simulation'] == true
                ? "Simulation only · Shortage ${res['shortage_buses']} buses · No requests sent"
                : 'Crowd processed: Shortage=${res['shortage_buses']} buses · '
                      'Transfers recommended=${(res['created_transfers'] as List).length}',
          ),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Crowd submission failed: $e')));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final sources =
        (_crowdPayload?['sources_supported'] as List<dynamic>?) ?? [];
    final observations =
        (_crowdPayload?['observations'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Crowd Monitoring & Live Surge Detection'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () {
              Navigator.of(context).push(
                SmoothSlideFadeRoute<void>(page: const LiveOccupancyScreen()),
              );
            },
            icon: const Icon(Icons.directions_bus_rounded, size: 18),
            label: const Text('50-Seat Telemetry'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadData,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1060),
            child: _isLoading && _crowdPayload == null
                ? const BusLoadingWidget(
                    message: 'Connecting crowd observation channels...',
                  )
                : _error != null && _crowdPayload == null
                ? Center(child: Text('Error: $_error'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (provider.isDriver && _driverPayload != null) ...[
                          _DriverPortalCard(
                            payload: _driverPayload!,
                            onUpdated: _loadData,
                          ),
                          const SizedBox(height: 14),
                        ],
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Crowd Telemetry Sources (Verified vs Optional Connectors)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: sources.map((raw) {
                                    final s = raw as Map<String, dynamic>;
                                    final isLive = s['live'] == true;
                                    return Chip(
                                      avatar: Icon(
                                        isLive
                                            ? Icons.check_circle_rounded
                                            : Icons.link_off_rounded,
                                        size: 16,
                                        color: isLive
                                            ? const Color(0xFF2E7D32)
                                            : Colors.grey,
                                      ),
                                      label: Text(
                                        '${s['source']}: ${s['status']}',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (provider.isManagerOrAdmin)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Report / Simulate Dynamic Crowd Surge (Triggers OR-Tools Auto-Recalculation)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15.5,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      if (_depots.isNotEmpty)
                                        SizedBox(
                                          width: 210,
                                          child: DropdownButtonFormField<int>(
                                            initialValue: _selectedDepotId,
                                            decoration: const InputDecoration(
                                              labelText: 'Depot / Hub',
                                              isDense: true,
                                            ),
                                            items: _depots.map((raw) {
                                              final d =
                                                  raw as Map<String, dynamic>;
                                              return DropdownMenuItem<int>(
                                                value: (d['id'] as num).toInt(),
                                                child: Text('${d['name']}'),
                                              );
                                            }).toList(),
                                            onChanged: (v) => setState(
                                              () => _selectedDepotId = v,
                                            ),
                                          ),
                                        ),
                                      SizedBox(
                                        width: 220,
                                        child: DropdownButtonFormField<String>(
                                          initialValue: _selectedSource,
                                          decoration: const InputDecoration(
                                            labelText: 'Information Source',
                                            isDense: true,
                                          ),
                                          items:
                                              const [
                                                    'MANUAL_MANAGER',
                                                    'SIMULATED_REALTIME',
                                                    'TICKETING',
                                                    'EVENT_SCHEDULE',
                                                  ]
                                                  .map(
                                                    (s) => DropdownMenuItem(
                                                      value: s,
                                                      child: Text(s),
                                                    ),
                                                  )
                                                  .toList(),
                                          onChanged: (v) {
                                            if (v != null) {
                                              setState(
                                                () => _selectedSource = v,
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                      SizedBox(
                                        width: 250,
                                        child: TextField(
                                          controller: _locationCtrl,
                                          decoration: const InputDecoration(
                                            labelText: 'Location / Corridor',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Passenger Crowd Size: ${_dynamicCrowdSlider.round()} pax  '
                                    '(Existing Buses: $_existingBuses · Required @ 50 cap: ${(_dynamicCrowdSlider / 50).ceil()})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Slider(
                                    value: _dynamicCrowdSlider,
                                    min: 200,
                                    max: 5000,
                                    divisions: 96,
                                    label: '${_dynamicCrowdSlider.round()} pax',
                                    onChanged: (v) =>
                                        setState(() => _dynamicCrowdSlider = v),
                                  ),
                                  Row(
                                    children: [
                                      const Text('On-Site Buses: '),
                                      IconButton(
                                        onPressed: () => setState(
                                          () => _existingBuses =
                                              (_existingBuses - 5).clamp(5, 90),
                                        ),
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                        ),
                                      ),
                                      Text(
                                        '$_existingBuses',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => setState(
                                          () => _existingBuses =
                                              (_existingBuses + 5).clamp(5, 90),
                                        ),
                                        icon: const Icon(
                                          Icons.add_circle_outline,
                                        ),
                                      ),
                                      const Spacer(),
                                      FilledButton.icon(
                                        onPressed: _isSubmitting
                                            ? null
                                            : _submitCrowdReport,
                                        icon: const Icon(Icons.bolt_rounded),
                                        label: Text(
                                          _isSubmitting ? 'Recalculating...' : 'Submit Crowd & Recalculate Fleet',
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_latestResponse != null) ...[
                                    const Divider(height: 20),
                                    Text(
                                      'Recalculation Result: Required ${_latestResponse!['required_buses']} buses | '
                                      'Shortage ${_latestResponse!['shortage_buses']} buses | '
                                      'Pending-Approval Transfers Created: ${(_latestResponse!['created_transfers'] as List).length}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 14),
                        Text(
                          'Recent Crowd Observations (${observations.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (observations.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Text(
                                'No crowd observations recorded yet. Submit a crowd report above to test automatic shortage detection.',
                              ),
                            ),
                          )
                        else
                          ...observations.map((raw) {
                            final o = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text(
                                  '${o['location_name']} — ${o['observed_crowd_count']} passengers',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'Source: ${o['source']} · Occupancy Load: ${o['bus_occupancy_pct']}% · '
                                  'Waiting: ${o['estimated_waiting_passengers']} pax · By: ${o['reported_by']}',
                                ),
                                trailing: StatusBadge(
                                  label: (o['bus_occupancy_pct'] as num) > 100
                                      ? 'Overloaded'
                                      : 'Normal',
                                  compact: true,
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

class _DriverPortalCard extends StatelessWidget {
  const _DriverPortalCard({required this.payload, required this.onUpdated});

  final Map<String, dynamic> payload;
  final VoidCallback onUpdated;

  @override
  Widget build(BuildContext context) {
    final schedules = (payload['assigned_schedules'] as List<dynamic>?) ?? [];
    final transfers =
        (payload['transfer_instructions'] as List<dynamic>?) ?? [];
    final drv = payload['driver'] as Map<String, dynamic>?;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Driver Duty & Transfer Instructions (${drv?['full_name'] ?? 'Driver'})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 8),
            ...transfers.map((raw) {
              final t = raw as Map<String, dynamic>;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Transfer ${t['transfer_code']}: ${t['source_depot_name']} -> ${t['destination_label']} (${t['buses_count']} buses)',
                ),
                subtitle: Text('Status: ${t['lifecycle_status']}'),
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    if (t['lifecycle_status'] == 'APPROVED')
                      FilledButton(
                        onPressed: () async {
                          await context
                              .read<TransportProvider>()
                              .api
                              .executeTransferAction((t['id'] as num).toInt(), {
                                'action': 'DISPATCH',
                              });
                          onUpdated();
                        },
                        child: const Text('Depart'),
                      ),
                    if (t['lifecycle_status'] == 'DISPATCHED' ||
                        t['lifecycle_status'] == 'IN_TRANSIT')
                      FilledButton(
                        onPressed: () async {
                          await context
                              .read<TransportProvider>()
                              .api
                              .executeTransferAction((t['id'] as num).toInt(), {
                                'action': 'ARRIVE',
                              });
                          onUpdated();
                        },
                        child: const Text('Mark Arrived'),
                      ),
                  ],
                ),
              );
            }),
            if (schedules.isNotEmpty) ...[
              const Divider(),
              ...schedules.take(4).map((raw) {
                final s = raw as Map<String, dynamic>;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${s['schedule_code']} · ${s['route_name']}'),
                  subtitle: Text(
                    'Bus ${s['bus_number']} · ${s['departure_time']} - ${s['arrival_time']} · ${s['trip_status']}',
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
