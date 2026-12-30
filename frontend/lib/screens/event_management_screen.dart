import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'events_festivals_screen.dart';

class EventManagementScreen extends StatefulWidget {
  const EventManagementScreen({super.key});

  @override
  State<EventManagementScreen> createState() => _EventManagementScreenState();
}

class _EventManagementScreenState extends State<EventManagementScreen> {
  Map<String, dynamic>? _payload;
  List<dynamic> _depots = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEvents());
  }

  Future<void> _loadEvents() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final api = context.read<TransportProvider>().api;
      final res = await api.fetchManagedEvents();
      final dep = await api.fetchDepots();
      if (!mounted) return;
      setState(() {
        _payload = res;
        _depots = (dep['depots'] as List<dynamic>?) ?? [];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openCreateEventDialog() async {
    if (_depots.isEmpty) return;
    int depotId = ((_depots.first as Map)['id'] as num).toInt();
    String eventType = 'FESTIVAL';
    final nameCtrl = TextEditingController();
    final locCtrl = TextEditingController();
    final crowdCtrl = TextEditingController(text: '2500');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Register Large-Scale Event / Gathering'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Event Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Venue / Station Location',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: eventType,
                  decoration: const InputDecoration(labelText: 'Event Type'),
                  items:
                      const [
                            'FESTIVAL',
                            'SPORTS_MATCH',
                            'CONCERT',
                            'RELIGIOUS',
                            'COLLEGE_EVENT',
                            'TRANSIT_HUB_SURGE',
                          ]
                          .map(
                            (e) => DropdownMenuItem(value: e, child: Text(e)),
                          )
                          .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => eventType = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: depotId,
                  decoration: const InputDecoration(labelText: 'Primary Depot'),
                  items: _depots.map((raw) {
                    final d = raw as Map<String, dynamic>;
                    return DropdownMenuItem<int>(
                      value: (d['id'] as num).toInt(),
                      child: Text('${d['name']} (${d['code']})'),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => depotId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: crowdCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Predicted Transit Crowd (Passengers)',
                  ),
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
                final provider = context.read<TransportProvider>();
                try {
                  final crowd = int.tryParse(crowdCtrl.text) ?? 2500;
                  await provider.api.createManagedEvent({
                    'name': nameCtrl.text.trim(),
                    'location_name': locCtrl.text.trim(),
                    'event_type': eventType,
                    'primary_depot_id': depotId,
                    'expected_attendance': crowd * 4,
                    'current_crowd_estimate': crowd,
                    'priority': 'CRITICAL',
                  });
                  await provider.refreshUnreadNotifications();
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadEvents();
                } catch (e) {
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text('Error: $e')));
                }
              },
              child: const Text('Create Event'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _completeEvent(Map<String, dynamic> ev) async {
    final provider = context.read<TransportProvider>();
    try {
      final res = await provider.api.updateManagedEvent(
        (ev['id'] as num).toInt(),
        {'status': 'COMPLETED'},
      );
      await provider.refreshUnreadNotifications();
      final realloc = res['post_event_reallocation'] as Map<String, dynamic>?;
      final count = realloc?['recommendations_count'] ?? 0;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Event marked COMPLETED. Generated $count post-event bus return/reallocation recommendation(s).',
          ),
        ),
      );
      await _loadEvents();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Action failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final events = (_payload?['events'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Large-Scale Event Management'),
        actions: [
          BarAction(
            onPressed: () {
              Navigator.of(context).push(
                SmoothSlideFadeRoute<void>(page: const EventsFestivalsScreen()),
              );
            },
            icon: const Icon(Icons.auto_graph_rounded, size: 18),
            label: const Text('Annual Calendar'),
          ),
          if (provider.isManagerOrAdmin)
            IconButton(
              tooltip: 'Register Event',
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: _openCreateEventDialog,
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadEvents,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1060),
            child: _isLoading && _payload == null
                ? const BusLoadingWidget(
                    message:
                        'Loading active events & crowd dispersal splits...',
                  )
                : _error != null && _payload == null
                ? Center(
                    child: Card(
                      margin: const EdgeInsets.all(20),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Error: $_error'),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: events.length,
                    itemBuilder: (context, index) {
                      final ev = events[index] as Map<String, dynamic>;
                      final splits =
                          (ev['destination_split'] as Map<String, dynamic>?) ??
                          {};
                      final isCompleted = ev['status'] == 'COMPLETED';
                      return Card(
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
                                  SizedBox(
                                    child: Text(
                                      '${ev['name']}',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  StatusBadge(
                                    label: '${ev['priority']}',
                                    compact: true,
                                  ),
                                  const SizedBox(width: 8),
                                  StatusBadge(
                                    label: '${ev['status']}',
                                    compact: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${ev['location_name']} · Hub: ${ev['primary_depot_name'] ?? 'Regional'} · '
                                'Transit Crowd: ${AppFormatters.number(ev['current_crowd_estimate'] as num?)} pax',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (splits.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: splits.entries.map((entry) {
                                    final pct = ((entry.value as num) * 100)
                                        .round();
                                    return Chip(
                                      label: Text('${entry.key}: $pct%'),
                                    );
                                  }).toList(),
                                ),
                              ],
                              if (provider.isManagerOrAdmin &&
                                  !isCompleted) ...[
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton.icon(
                                    onPressed: () => _completeEvent(ev),
                                    icon: const Icon(
                                      Icons.flag_circle_outlined,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Mark Event Ended -> Trigger Reallocation',
                                    ),
                                  ),
                                ),
                              ],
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
