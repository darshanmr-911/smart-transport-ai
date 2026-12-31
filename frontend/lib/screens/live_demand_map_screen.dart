import '../core/widgets/responsive.dart';

import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class LiveDemandMapScreen extends StatefulWidget {
  const LiveDemandMapScreen({super.key});

  @override
  State<LiveDemandMapScreen> createState() => _LiveDemandMapScreenState();
}

class _LiveDemandMapScreenState extends State<LiveDemandMapScreen> {
  Map<String, dynamic>? _mapPayload;
  Map<String, dynamic>? _selectedDepot;
  bool _isLoading = true;
  bool _showRouteCorridors = true;
  bool _showTransferArcs = true;
  String? _error;

  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true && !_isLoading) {
        _loadMap();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMap());
  }

  Future<void> _loadMap() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await context
          .read<TransportProvider>()
          .api
          .fetchMapOverview();
      if (!mounted) return;
      final depots = (res['depots'] as List<dynamic>?) ?? [];
      setState(() {
        _mapPayload = res;
        _selectedDepot = depots.isEmpty
            ? null
            : depots.firstWhere(
                (d) => d['id'] == _selectedDepot?['id'],
                orElse: () => depots.first,
              );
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
    final depots = (_mapPayload?['depots'] as List<dynamic>?) ?? [];
    final corridors = (_mapPayload?['route_corridors'] as List<dynamic>?) ?? [];
    final transfers =
        (_mapPayload?['active_transfers'] as List<dynamic>?) ?? [];
    final events = (_mapPayload?['events'] as List<dynamic>?) ?? [];

    final stops = <Marker>[];
    final routeLines = <Polyline>[];
    if (_showRouteCorridors) {
      for (final c in corridors) {
        final item = c as Map<String, dynamic>;
        final level = '${item['demand_level']}';
        final color =
            level == 'VERY_HIGH' ||
                level == 'HIGH' ||
                (item['shortage_buses'] ?? 0) > 0
            ? const Color(0xFFC62828)
            : level == 'MEDIUM'
            ? const Color(0xFFEF6C00)
            : const Color(0xFF2E7D32);
        stops.add(
          Marker(
            point: LatLng(
              (item['destination_lat'] as num).toDouble(),
              (item['destination_lng'] as num).toDouble(),
            ),
            width: 24,
            height: 24,
            child: Tooltip(
              message:
                  "${item['name']} · ${item['demand_level']} · Short ${item['shortage_buses']} · Surplus ${item['surplus_buses']}",
              child: Icon(Icons.location_pin, color: color),
            ),
          ),
        );
        routeLines.add(
          Polyline(
            points: [
              LatLng(
                (item['origin_lat'] as num).toDouble(),
                (item['origin_lng'] as num).toDouble(),
              ),
              LatLng(
                (item['destination_lat'] as num).toDouble(),
                (item['destination_lng'] as num).toDouble(),
              ),
            ],
            strokeWidth: level == 'VERY_HIGH' ? 3.5 : 2.2,
            color: color.withValues(alpha: 0.55),
          ),
        );
      }
    }

    if (_showTransferArcs) {
      for (final t in transfers) {
        final trf = t as Map<String, dynamic>;
        routeLines.add(
          Polyline(
            points: [
              LatLng(
                (trf['source_lat'] as num).toDouble(),
                (trf['source_lng'] as num).toDouble(),
              ),
              LatLng(
                (trf['destination_lat'] as num).toDouble(),
                (trf['destination_lng'] as num).toDouble(),
              ),
            ],
            strokeWidth: 4.5,
            color: const Color(0xFF6A1B9A),
          ),
        );
      }
    }

    final markers = <Marker>[
      ...stops,
      for (final d in depots) _buildDepotMarker(d as Map<String, dynamic>),
      for (final ev in events) _buildEventMarker(ev as Map<String, dynamic>),
    ];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Live Demand & Transfer Map (OSM)'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadMap,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading && _mapPayload == null
            ? const Center(
                child: BusLoadingWidget(
                  message: 'Loading Karnataka geospatial fleet & demand corridors...',
                ),
              )
            : _error != null && _mapPayload == null
            ? Center(
                child: Card(
                  margin: const EdgeInsets.all(20),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Unable to load map data: $_error'),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadMap,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : ListView(
                children: [
                  const Text(
                    '© OpenStreetMap contributors · Estimated corridors, no live GPS',
                  ),
                  if (_error != null) Text('Showing last update. $_error'),
                  if (_showTransferArcs && transfers.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final t in transfers)
                            Chip(
                              label: Text(
                                "${t['source_depot_name']} → ${t['destination_label']} · ${t['buses_count']} · ${t['lifecycle_status']}",
                              ),
                            ),
                        ],
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    color: theme.cardTheme.color,
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          label: const Text('Demand Corridors'),
                          selected: _showRouteCorridors,
                          onSelected: (v) =>
                              setState(() => _showRouteCorridors = v),
                        ),
                        FilterChip(
                          label: Text(
                            'Active Bus Transfers (${transfers.length})',
                          ),
                          selected: _showTransferArcs,
                          onSelected: (v) =>
                              setState(() => _showTransferArcs = v),
                        ),
                        const StatusBadge(
                          label: 'Crimson = High Demand',
                          compact: true,
                        ),
                        const StatusBadge(
                          label: 'Normal = Releasable Surplus',
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: MediaQuery.sizeOf(context).height * .65,
                    child: FlutterMap(
                      options: const MapOptions(
                        initialCenter: LatLng(12.68, 77.26),
                        initialZoom: 9.2,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.smarttransport.ai',
                        ),
                        PolylineLayer(polylines: routeLines),
                        MarkerLayer(markers: markers),
                      ],
                    ),
                  ),
                  if (_selectedDepot != null)
                    _DepotInspectorStrip(depot: _selectedDepot!),
                ],
              ),
      ),
    );
  }

  Marker _buildDepotMarker(Map<String, dynamic> depot) {
    final fleet = (depot['fleet'] as Map<String, dynamic>?) ?? {};
    final surplus = (fleet['releasable_surplus_buses'] as num?)?.toInt() ?? 0;
    final color = surplus >= 5
        ? const Color(0xFF2E7D32)
        : surplus > 0
        ? const Color(0xFFEF6C00)
        : const Color(0xFFC62828);

    return Marker(
      point: LatLng(
        (depot['latitude'] as num).toDouble(),
        (depot['longitude'] as num).toDouble(),
      ),
      width: MediaQuery.textScalerOf(context).scale(124),
      height: MediaQuery.textScalerOf(context).scale(58),
      child: GestureDetector(
        onTap: () => setState(() => _selectedDepot = depot),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 4),
                ],
              ),
              child: Text(
                '${depot['code']} (+$surplus)',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(Icons.location_on_rounded, color: color, size: 26),
          ],
        ),
      ),
    );
  }

  Marker _buildEventMarker(Map<String, dynamic> ev) {
    return Marker(
      point: LatLng(
        (ev['latitude'] as num).toDouble(),
        (ev['longitude'] as num).toDouble(),
      ),
      width: 44,
      height: 44,
      child: Tooltip(
        message:
            '${ev['name']} (${ev['current_crowd_estimate']} transit crowd)',
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFAD1457),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: const Icon(
            Icons.festival_rounded,
            color: Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _DepotInspectorStrip extends StatelessWidget {
  const _DepotInspectorStrip({required this.depot});

  final Map<String, dynamic> depot;

  @override
  Widget build(BuildContext context) {
    final fleet = (depot['fleet'] as Map<String, dynamic>?) ?? {};
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const Icon(Icons.apartment_rounded, size: 20),
                const SizedBox(width: 8),
                SizedBox(
                  child: Text(
                    '${depot['name']} (${depot['code']}) · ${depot['operator_code']}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                StatusBadge(
                  label:
                      'Surplus: +${fleet['releasable_surplus_buses'] ?? 0} buses',
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text('Total Fleet: ${fleet['total_buses'] ?? 0}'),
                Text("Available: ${fleet['available_surplus_buses'] ?? 0}"),
                Text("Surplus: ${fleet['releasable_surplus_buses'] ?? 0}"),
                Text('Operating: ${fleet['operating_buses'] ?? 0}'),
                Text('Min Protected: ${fleet['min_protected_buses'] ?? 0}'),
                Text('Available Crew: ${fleet['available_drivers'] ?? 0}'),
                Text('Active Routes: ${depot['routes_count'] ?? 0}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
