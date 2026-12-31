import '../core/widgets/responsive.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class SimulationDashboardScreen extends StatefulWidget {
  const SimulationDashboardScreen({super.key});

  @override
  State<SimulationDashboardScreen> createState() =>
      _SimulationDashboardScreenState();
}

class _SimulationDashboardScreenState extends State<SimulationDashboardScreen> {
  String _selectedPreset = 'rcb_match';
  double _crowdSize = 3000;
  double _busCapacity = 50;
  double _availableBuses = 35;
  double _demandDropPct = 65;
  final _location = TextEditingController();
  final _type = TextEditingController();
  final _start = TextEditingController(text: '18:00');
  final _weights = TextEditingController();
  final _extra = TextEditingController();
  final _surplus = TextEditingController();
  List<dynamic> _depots = [];
  String? _target;
  final _endTimeCtrl = TextEditingController(text: '23:00');

  Map<String, dynamic>? _simResult;
  bool _isRunning = true;
  int _requestId = 0;
  int _activeTimelineIndex = 2;
  String? _error;

  static const Map<String, Map<String, dynamic>> _presetDefaults = {
    'mysuru_dasara': {
      'label': 'Scenario 1: Mysuru Dasara (10+5 -> 15)',
      'crowd': 2750.0,
      'cap': 50.0,
      'avail': 40.0,
      'drop': 42.0,
      'end': '21:30',
    },
    'rcb_match': {
      'label': 'Scenario 2: RCB Match Stadium (60 Req / 25 Extra)',
      'crowd': 3000.0,
      'cap': 50.0,
      'avail': 35.0,
      'drop': 65.0,
      'end': '23:00',
    },
    'unexpected_station_surge': {
      'label': 'Scenario 3: Unexpected Station Surge',
      'crowd': 2100.0,
      'cap': 50.0,
      'avail': 24.0,
      'drop': 50.0,
      'end': '19:45',
    },
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final api = context.read<TransportProvider>().api;
      try {
        final options = await api.fetchSimulationPresets();
        if (mounted) {
          setState(() => _depots = options['available_depots'] as List);
        }
      } catch (error) {
        if (mounted) setState(() => _error = error.toString());
      }
      if (mounted) await _runSimulation(usePresetExact: true);
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _location,
      _type,
      _start,
      _weights,
      _extra,
      _surplus,
      _endTimeCtrl,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _applyPreset(String key) {
    final p = _presetDefaults[key]!;
    setState(() {
      _target = null;
      for (final controller in [_location, _type, _weights, _extra, _surplus]) {
        controller.clear();
      }
      _selectedPreset = key;
      _crowdSize = p['crowd'] as double;
      _busCapacity = p['cap'] as double;
      _availableBuses = p['avail'] as double;
      _demandDropPct = p['drop'] as double;
      _endTimeCtrl.text = p['end'] as String;
    });
    _runSimulation(usePresetExact: true);
  }

  Map<String, dynamic> _customInputs() {
    final weights = <String, int>{};
    for (final line
        in _weights.text.split('\n').where((line) => line.trim().isNotEmpty)) {
      final parts = line.split('=');
      if (parts.length != 2 ||
          parts.first.trim().isEmpty ||
          int.tryParse(parts.last.trim()) == null) {
        throw const FormatException(
          'Use one destination per line, e.g. Majestic=3',
        );
      }
      weights[parts.first.trim()] = int.parse(parts.last.trim());
    }
    final events = <Map<String, dynamic>>[];
    for (final line
        in _extra.text.split('\n').where((line) => line.trim().isNotEmpty)) {
      final parts = line.split(',').map((v) => v.trim()).toList();
      if (parts.length != 4) {
        throw const FormatException(
          'Enter depot code, event, passengers, buses',
        );
      }
      events.add({
        'depot_code': parts[0],
        'label': parts[1],
        'passengers': parts[2],
        'existing_buses': parts[3],
      });
    }
    return {
      if (_target != null) 'target_depot_code': _target,
      if (_location.text.trim().isNotEmpty)
        'event_location': _location.text.trim(),
      if (_type.text.trim().isNotEmpty) 'event_type': _type.text.trim(),
      if (_surplus.text.isNotEmpty) 'surplus_buses_override': _surplus.text,
      if (weights.isNotEmpty) 'destination_weights': weights,
      'parallel_events': events,
      'event_start_time': _start.text.trim(),
    };
  }

  Future<void> _runSimulation({bool usePresetExact = false}) async {
    final id = ++_requestId;
    setState(() {
      _isRunning = true;
      _error = null;
    });
    try {
      final payload = usePresetExact
          ? {'preset': _selectedPreset}
          : {
              'preset': _selectedPreset,
              ..._customInputs(),
              'crowd_size': _crowdSize.round(),
              'bus_capacity': _busCapacity.round(),
              'available_buses': _availableBuses.round(),
              'demand_drop_pct': _demandDropPct,
              'event_end_time': _endTimeCtrl.text.trim(),
            };
      final res = await context.read<TransportProvider>().api.runSimulation(
        payload,
      );
      if (!mounted || _requestId != id) return;
      setState(() => _simResult = res);
    } catch (e) {
      if (!mounted || _requestId != id) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted && _requestId == id) setState(() => _isRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kpis = (_simResult?['kpis'] as Map<String, dynamic>?) ?? {};
    final cfg = (_simResult?['configuration'] as Map<String, dynamic>?) ?? {};
    final transfers =
        (_simResult?['recommended_transfers'] as List<dynamic>?) ?? [];
    final chartRows =
        (_simResult?['before_after_chart'] as List<dynamic>?) ?? [];
    final timeline = (_simResult?['timeline'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Interactive Fleet & Crowd Simulation Lab'),
        actions: [
          IconButton(
            icon: const Icon(Icons.play_arrow_rounded),
            onPressed: _isRunning ? null : () => _runSimulation(),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F2FD),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF90CAF9)),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.science_rounded,
                          color: Color(0xFF0D47A1),
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Isolated Sandbox Mode: Simulation calculations never modify real operational fleet or transfer records.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0D47A1),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _presetDefaults.entries.map((e) {
                      return ChoiceChip(
                        label: Text('${e.value['label']}'),
                        selected: _selectedPreset == e.key,
                        onSelected: (_) => _applyPreset(e.key),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Scenario Parameters — ${cfg['event_location'] ?? 'Configure Crowd & Fleet'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ExpansionTile(
                            title: const Text(
                              'Location, destinations and simultaneous events',
                            ),
                            children: [
                              DropdownButtonFormField<String>(
                                key: ValueKey(_selectedPreset),
                                initialValue: _target,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Receiving depot (preset by default)',
                                ),
                                items: [
                                  for (final d in _depots)
                                    DropdownMenuItem(
                                      value: d['code'] as String,
                                      child: Text(
                                        "${d['code']} · ${d['name']}",
                                      ),
                                    ),
                                ],
                                onChanged: (code) =>
                                    setState(() => _target = code),
                              ),
                              TextField(
                                controller: _location,
                                decoration: const InputDecoration(
                                  labelText: 'Event location label',
                                ),
                              ),
                              TextField(
                                controller: _type,
                                decoration: const InputDecoration(
                                  labelText: 'Event type',
                                ),
                              ),
                              FormColumns(
                                children: [
                                  SizedBox(
                                    child: TextField(
                                      controller: _start,
                                      decoration: const InputDecoration(
                                        labelText: 'Start HH:mm',
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    child: TextField(
                                      controller: _endTimeCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'End HH:mm',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              TextField(
                                controller: _surplus,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Shared surplus buses (optional)',
                                ),
                              ),
                              TextField(
                                controller: _weights,
                                maxLines: 3,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Destination weights, one per line',
                                  hintText: 'Majestic=3\nSilk Board=2\nBanashankari=1',
                                ),
                              ),
                              TextField(
                                controller: _extra,
                                maxLines: 3,
                                decoration: const InputDecoration(
                                  labelText: 'Other events in this window',
                                  helperText: 'One per line: depot code, event, passengers, buses',
                                  helperMaxLines: 2,
                                  hintText: 'MYS, Fair, 500, 4',
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Passenger Crowd Size: ${_crowdSize.round()} pax',
                          ),
                          Slider(
                            onChangeEnd: (_) => _runSimulation(),
                            value: _crowdSize,
                            min: 0,
                            max: 6000,
                            divisions: 120,
                            onChanged: (v) => setState(() => _crowdSize = v),
                          ),
                          FormColumns(
                            children: [
                              SizedBox(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Bus Capacity: ${_busCapacity.round()} seats',
                                    ),
                                    Slider(
                                      onChangeEnd: (_) => _runSimulation(),
                                      value: _busCapacity,
                                      min: 30,
                                      max: 65,
                                      divisions: 7,
                                      onChanged: (v) =>
                                          setState(() => _busCapacity = v),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Existing On-Site Buses: ${_availableBuses.round()}',
                                    ),
                                    Slider(
                                      onChangeEnd: (_) => _runSimulation(),
                                      value: _availableBuses,
                                      min: 0,
                                      max: 80,
                                      divisions: 80,
                                      onChanged: (v) =>
                                          setState(() => _availableBuses = v),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          FormColumns(
                            children: [
                              SizedBox(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Post-Event Demand Drop: ${_demandDropPct.round()}%',
                                    ),
                                    Slider(
                                      onChangeEnd: (_) => _runSimulation(),
                                      value: _demandDropPct,
                                      min: 20,
                                      max: 85,
                                      divisions: 13,
                                      onChanged: (v) =>
                                          setState(() => _demandDropPct = v),
                                    ),
                                  ],
                                ),
                              ),
                              FilledButton.icon(
                                onPressed: _isRunning
                                    ? null
                                    : () =>
                                          _runSimulation(usePresetExact: false),
                                icon: const Icon(Icons.bolt_rounded),
                                label: const Text('Recalculate Simulation'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_isRunning)
                    const BusLoadingWidget(
                      message: 'Running OR-Tools simulation & timeline...',
                    )
                  else if (_error != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Simulation error: $_error'),
                      ),
                    )
                  else ...[
                    if (cfg['approval_by'] != null)
                      Text(
                        "Request approvals by ${cfg['approval_by']} · ${cfg['preposition_required'] == true ? 'Arrange buses before the event starts' : 'Includes 15 minutes for approval'}",
                      ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _SimKpiChip(
                          label: 'Peak passengers',
                          value: "${cfg['crowd_size']}",
                        ),
                        _SimKpiChip(
                          label: 'Passengers still waiting',
                          value: "${kpis['remaining_passengers']}",
                        ),
                        _SimKpiChip(
                          label: 'Required Buses',
                          value: '${kpis['required_buses']}',
                        ),
                        _SimKpiChip(
                          label: 'Available On-Site',
                          value: '${kpis['available_buses_on_site']}',
                        ),
                        _SimKpiChip(
                          label: 'Bus Shortage',
                          value: '${kpis['bus_shortage']}',
                        ),
                        _SimKpiChip(
                          label: 'Donor Surplus',
                          value: '${kpis['surplus_buses_in_network']}',
                        ),
                        _SimKpiChip(
                          label: 'OR-Tools Transfers',
                          value: '+${kpis['recommended_transfers_count']}',
                        ),
                        _SimKpiChip(
                          label: 'Remaining Deficit',
                          value: '${kpis['remaining_shortage']}',
                        ),
                        _SimKpiChip(
                          label: 'Dynamic Coverage',
                          value: '${kpis['demand_coverage_pct']}%',
                        ),
                        _SimKpiChip(
                          label: 'Fixed Coverage',
                          value: '${kpis['fixed_coverage_pct']}%',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (chartRows.isNotEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Before vs After Dynamic Allocation by Destination Corridor',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                height: 210,
                                child: BarChart(
                                  BarChartData(
                                    alignment: BarChartAlignment.spaceAround,
                                    barGroups: List.generate(chartRows.length, (
                                      idx,
                                    ) {
                                      final row =
                                          chartRows[idx]
                                              as Map<String, dynamic>;
                                      return BarChartGroupData(
                                        x: idx,
                                        barRods: [
                                          BarChartRodData(
                                            toY: (row['before_buses'] as num)
                                                .toDouble(),
                                            width: 18,
                                            color: const Color(0xFF90A4AE),
                                          ),
                                          BarChartRodData(
                                            toY: (row['after_buses'] as num)
                                                .toDouble(),
                                            width: 18,
                                            color: const Color(0xFF2E7D32),
                                          ),
                                          BarChartRodData(
                                            toY: (row['required_buses'] as num)
                                                .toDouble(),
                                            width: 18,
                                            color: const Color(0xFFC62828),
                                          ),
                                        ],
                                      );
                                    }),
                                    titlesData: FlTitlesData(
                                      topTitles: const AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: false,
                                        ),
                                      ),
                                      rightTitles: const AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: false,
                                        ),
                                      ),
                                      bottomTitles: AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: true,
                                          getTitlesWidget: (val, _) {
                                            final i = val.toInt();
                                            if (i < 0 ||
                                                i >= chartRows.length) {
                                              return const SizedBox.shrink();
                                            }
                                            final row =
                                                chartRows[i]
                                                    as Map<String, dynamic>;
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                top: 6,
                                              ),
                                              child: Text(
                                                '${row['destination']}'
                                                    .replaceAll(
                                                      'Stadium to ',
                                                      '',
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Grey = Before (Fixed Buses)  |  Green = After OR-Tools Dynamic Transfer  |  Crimson = Required Buses',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (timeline.isNotEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '4-Stage Dynamic Fleet Movement Timeline',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: List.generate(timeline.length, (idx) {
                                  final st =
                                      timeline[idx] as Map<String, dynamic>;
                                  return ChoiceChip(
                                    label: Text(
                                      'Stage ${st['stage']}: ${st['time_offset']}',
                                    ),
                                    selected: _activeTimelineIndex == idx,
                                    onSelected: (_) => setState(
                                      () => _activeTimelineIndex = idx,
                                    ),
                                  );
                                }),
                              ),
                              const SizedBox(height: 12),
                              Builder(
                                builder: (context) {
                                  final idx = _activeTimelineIndex.clamp(
                                    0,
                                    timeline.length - 1,
                                  );
                                  final st =
                                      timeline[idx] as Map<String, dynamic>;
                                  return Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Theme.of(context).dividerColor,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${st['phase']}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text('${st['summary']}'),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (transfers.isNotEmpty) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Simulated Transfer Map & Source -> Destination Routes',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 240,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: FlutterMap(
                                    options: MapOptions(
                                      initialCenter: LatLng(
                                        (cfg['target_lat'] as num?)
                                                ?.toDouble() ??
                                            12.71,
                                        (cfg['target_lng'] as num?)
                                                ?.toDouble() ??
                                            77.40,
                                      ),
                                      initialZoom: 9.2,
                                    ),
                                    children: [
                                      TileLayer(
                                        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                        userAgentPackageName:
                                            'com.smarttransport.ai',
                                      ),
                                      PolylineLayer(
                                        polylines: transfers.map((raw) {
                                          final a = raw as Map<String, dynamic>;
                                          return Polyline(
                                            points: [
                                              LatLng(
                                                (a['source_lat'] as num)
                                                    .toDouble(),
                                                (a['source_lng'] as num)
                                                    .toDouble(),
                                              ),
                                              LatLng(
                                                (a['destination_lat'] as num)
                                                    .toDouble(),
                                                (a['destination_lng'] as num)
                                                    .toDouble(),
                                              ),
                                            ],
                                            strokeWidth: 4.0,
                                            color: const Color(0xFFC62828),
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              ...transfers.map((raw) {
                                final a = raw as Map<String, dynamic>;
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.directions_bus_filled_rounded,
                                  ),
                                  title: Text(
                                    '${a['source_depot_name']} -> ${a['destination_label']} (${a['allocated_buses']} Buses)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${a['distance_km']} km · Dispatch by ${a['dispatch_by']}${a['previous_day'] == true ? ' (previous day)' : ''} · ETA ${a['estimated_travel_mins']} min · Cost ₹${a['total_cost_inr']}',
                                  ),
                                  trailing: StatusBadge(
                                    label: '+${a['allocated_buses']} buses',
                                    compact: true,
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                    ],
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

class _SimKpiChip extends StatelessWidget {
  const _SimKpiChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 150,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}
