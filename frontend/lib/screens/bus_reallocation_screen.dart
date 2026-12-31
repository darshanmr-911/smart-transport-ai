import 'dart:math';
import 'dart:async';

import 'smart_route_dashboard.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/responsive.dart';
import '../providers/transport_provider.dart';
import 'home_return_screen.dart' show HomeReturnScreen;

class BusReallocationScreen extends StatefulWidget {
  const BusReallocationScreen({super.key}) : smart = false;
  const BusReallocationScreen.smartRoutes({super.key}) : smart = true;
  final bool smart;
  @override
  State<BusReallocationScreen> createState() => _BalanceState();
}

class _BalanceState extends State<BusReallocationScreen> {
  String get endpoint =>
      widget.smart ? '/v2/reallocation/routes/' : '/v2/reallocation/balance/';
  Timer? poll;
  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  static const colors = {
    'Overcrowded': Colors.red,
    'Underutilized': Colors.green,
    'Balanced': Colors.blue,
  };
  static const slots = {
    'FULL_DAY': 'Full day',
    'MORNING_PEAK': 'Morning peak',
    'MIDDAY': 'Midday',
    'EVENING_PEAK': 'Evening peak',
    'NIGHT': 'Night',
  };
  Map data = {};
  String depot = 'All', status = 'All', slot = 'FULL_DAY';
  String? day, error;
  int route = 0;
  bool busy = false;
  int page = 0;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.smart) {
      poll = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true && !busy) {
          _load();
        }
      });
    }
  }

  Future<void> _load({
    bool submit = false,
    String? planId,
    int? id,
    String? action,
    int? minutes,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final api = context.read<TransportProvider>().api;
    final params = {'slot': slot, 'date': ?day};
    try {
      if (id != null) {
        await api.executeTransferAction(id, {
          'action': action,
          'duration': ?minutes,
        });
      }
      var response = submit
          ? await api.postJson(endpoint, {...params, "plan_id": ?planId})
          : await api.getJson(endpoint, params);
      final submitted = (response['moves'] as List?)?.length ?? 0;
      if (submit && widget.smart) {
        response = await api.getJson(endpoint, params);
      }
      if (!mounted) return;
      setState(() {
        data = response;
        day = response['date'];
        page = 0;
      });
      if (submit || id != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              submit
                  ? '$submitted transfers submitted for approval'
                  : 'Transfer updated',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String pct(dynamic value) => value == null ? 'No capacity' : '$value%';
  String wait(dynamic value) => value == null ? 'Unknown' : '$value min';
  Widget bar(String label, num amount, num scale, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(width: 92, child: Text(label)),
        Expanded(
          child: LinearProgressIndicator(
            value: amount / scale,
            color: color,
            minHeight: 8,
          ),
        ),
        const SizedBox(width: 8),
        Text('$amount'),
      ],
    ),
  );

  Widget rowCard(Map r) {
    final color = colors[r['status']]!;
    final scale = [
      1,
      r['demand'],
      r['capacity'],
      r['after_capacity'],
    ].cast<num>().reduce(max);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${r["depot"]}  /  ${r["route"]}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Row(
              children: [
                Icon(Icons.circle, color: color, size: 12),
                const SizedBox(width: 6),
                Text(r['status']),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Observed • ${r["observed"] ?? "Unavailable"} ${r["provenance"] ?? ""}',
            ),
            Text('Predicted • ${r["predicted"]} · ${r["model"]}'),
            if (widget.smart) ...[
              Text('${r["origin"]} → ${r["destination"]}'),
              Text(
                'Minimum service ${r["minimum_buses"]} buses · Base interval ${r["frequency_minutes"]} min · Estimated maximum interval ${r["max_headway"]} min',
              ),
              if (r['next_demand'] != null)
                Text(
                  'Next window · ${r["next_window"]} · ${r["next_demand"]} predicted',
                ),
            ],
            if (r['event'] != null) Text('Event adjustment • ${r["event"]}'),
            const SizedBox(height: 8),
            bar('Demand', r['demand'], scale, color),
            bar('Capacity', r['capacity'], scale, Colors.blueGrey),
            bar('After plan', r['after_capacity'], scale, Colors.indigo),
            const Divider(),
            Text(
              'Buses ${r["buses"]} → ${r["after_buses"]} · Required ${r["required"]} · Trips per bus ${r["trips"]}',
            ),
            Text(
              'Shortage ${r["shortage"]} · Surplus ${r["surplus"]} · Inbound reservations ${r["pending"]}',
            ),
            Text(
              'Occupancy ${pct(r["occupancy"])} → ${pct(r["after_occupancy"])}',
            ),
            Text('Unmet passengers ${r["unmet"]} → ${r["after_unmet"]}'),
            Text(
              'Estimated wait ${wait(r["wait"])} → ${wait(r["after_wait"])}',
            ),
          ],
        ),
      ),
    );
  }

  Widget transfer(Map h) {
    final pending = h['status'] == 'PENDING_APPROVAL';
    final id = h['id'] as int;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: pending ? Colors.orange : Colors.blueGrey,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('${h["status"]} · ${h["date"]} · ${h["slot"]}'),
                ),
              ],
            ),
            Text(
              '${h["source"]} → ${h["destination"]}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${h["count"]} bus · ${h["reason"]}'),
            Text(
              'Forecast ${h["predicted"]} · Occupancy ${pct(h["before"])} → ${pct(h["after"])}',
            ),
            Text(
              'Travel ${h["minutes"]} min · ₹${h["cost"]} · ${h["duration"] == 0 ? "Return" : "Deployment ${h["duration"]} min"}',
            ),
            Text(
              'Source ${h["source_ok"] ? "✓" : "pending"} · Destination ${h["destination_ok"] ? "✓" : "pending"}${h["regional"] ? " · Regional ${h["regional_ok"] ? "✓" : "pending"}" : ""}',
            ),
            if (widget.smart && h['detail'] != null)
              ExpansionTile(
                title: const Text('View Allocation Details'),
                subtitle: const Text('Original route plan'),
                children: [AllocationComparison(h['detail'])],
              ),
            if (data['can_plan'] == true)
              Wrap(
                spacing: 8,
                children: [
                  if (pending) ...[
                    if (h['can_approve'] == true)
                      FilledButton(
                        onPressed: () => _load(id: id, action: 'APPROVE'),
                        child: const Text('Approve'),
                      ),
                    TextButton(
                      onPressed: () => _load(id: id, action: 'REJECT'),
                      child: const Text('Reject'),
                    ),
                    if (h['duration'] != 0)
                      TextButton(
                        onPressed: () async {
                          final minutes = await showDialog<int>(
                            context: context,
                            builder: (ctx) => SimpleDialog(
                              title: const Text(
                                'Modify deployment and restart approval',
                              ),
                              children: [
                                for (final m in [90, 120, 180, 240, 300, 360])
                                  if (m != h['duration'])
                                    SimpleDialogOption(
                                      onPressed: () => Navigator.pop(ctx, m),
                                      child: Text('$m minutes'),
                                    ),
                              ],
                            ),
                          );
                          if (minutes != null && mounted) {
                            await _load(
                              id: id,
                              action: 'REQUEST_MODIFICATION',
                              minutes: minutes,
                            );
                          }
                        },
                        child: Text(
                          widget.smart ? 'Request Modification' : 'Modify',
                        ),
                      ),
                  ],
                  for (final step in {
                    'APPROVED': 'DISPATCH',
                    'DISPATCHED': 'ARRIVE',
                    'IN_TRANSIT': 'ARRIVE',
                    'ARRIVED': 'ACTIVATE',
                  }.entries)
                    if (step.key == h['status'])
                      OutlinedButton(
                        onPressed: () => _load(id: id, action: step.value),
                        child: Text(step.value),
                      ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = data['can_plan'] == true && data['preview_only'] != true;
    final reviewedId = data['plan_id'] as String?;
    final all = (data['routes'] as List? ?? []).cast<Map>();
    final options = all.where((r) => depot == 'All' || r['depot'] == depot);
    final rows = options
        .where(
          (r) =>
              (route == 0 || r['id'] == route) &&
              (status == 'All' || r['status'] == status),
        )
        .toList();
    final ids = rows.map((r) => r['id']).toSet();
    final labels = {
      for (final r in all) r['id']: '${r["depot"]} / ${r["route"]}',
    };
    final moves = (data['moves'] as List? ?? [])
        .where(
          (m) => ids.contains(m['source']) || ids.contains(m['destination']),
        )
        .toList();
    final history = (data['history'] as List? ?? []).where(
      (h) => ids.contains(h['source_id']) || ids.contains(h['destination_id']),
    );
    int sum(String key) => rows.fold<int>(0, (a, r) => a + (r[key] as int));
    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: Text(
          widget.smart ? 'Smart Route Reallocation' : 'Bus Reallocation',
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: busy ? null : () => _load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: AbsorbPointer(
              absorbing: busy,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (widget.smart) ...[
                    Text(
                      'Route demand and transfers',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Text(
                      'Refreshes every 30 seconds while open. Observations require matching source records.',
                    ),
                  ] else ...[
                    Text(
                      'Intelligent Bus Reallocation',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    Text(
                      'Dynamic fleet balancing',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const HomeReturnScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.history),
                        label: const Text('Post-peak monitor & home return'),
                      ),
                    ),
                  ],
                  if (busy) const LinearProgressIndicator(),
                  if (error != null) ...[
                    Text(error!),
                    TextButton(
                      onPressed: () => _load(),
                      child: const Text('Retry'),
                    ),
                  ],
                  if (data.isNotEmpty) ...[
                    FormColumns(
                      children: [
                        ChoiceField<String>(
                          label: 'Depot',
                          value: depot,
                          options: widget.smart
                              ? {
                                  'All': 'All depots',
                                  for (final r in all)
                                    r['depot'] as String: r['depot'] as String,
                                }
                              : const {
                                  'All': 'Both depots',
                                  'Harohalli': 'Harohalli',
                                  'Ramanagara': 'Ramanagara',
                                },
                          onChanged: (v) => setState(() {
                            depot = v ?? depot;
                            route = 0;
                            page = 0;
                          }),
                        ),
                        ChoiceField<int>(
                          label: 'Route',
                          search: true,
                          value: route,
                          options: {
                            0: 'All routes',
                            for (final r in options)
                              r['id'] as int: r['route'] as String,
                          },
                          onChanged: (v) => setState(() {
                            route = v ?? route;
                            page = 0;
                          }),
                        ),
                        if (!widget.smart)
                          ChoiceField<String>(
                            label: 'Demand status',
                            value: status,
                            options: {
                              'All': 'All statuses',
                              for (final k in colors.keys) k: k,
                            },
                            onChanged: (v) => setState(() {
                              status = v ?? status;
                              page = 0;
                            }),
                          ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_today),
                          label: Text(day!),
                          onPressed: () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: DateTime.parse(day!),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (date != null && mounted) {
                              day = date.toIso8601String().split('T').first;
                              await _load();
                            }
                          },
                        ),
                        ChoiceField<String>(
                          label: 'Time slot',
                          value: slot,
                          options: slots,
                          onChanged: (v) {
                            slot = v ?? slot;
                            _load();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '${rows.length} routes · Unmet demand ${sum("unmet")} → ${sum("after_unmet")} passengers',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Text(
                      'Planning estimates, not live counts. Demand uses the higher of observed and predicted passengers. Available buses exclude outbound reservations. Wait is estimated from frequency and load.',
                    ),
                    if (data['preview_only'] == true)
                      const Text(
                        "Preview only. Select today's service date to request approval.",
                      ),
                    if (widget.smart)
                      SmartRouteDashboard(
                        key: ValueKey('$day-$slot-$depot-$route'),
                        rows: rows,
                        history: history.cast<Map>().toList(),
                        allocations: (data['allocations'] as List).cast<Map>(),
                        routeCard: rowCard,
                        transfer: transfer,
                        duration: data['duration'],
                        submit: canSubmit && error == null && reviewedId != null
                            ? () => _load(submit: true, planId: reviewedId)
                            : null,
                      )
                    else ...[
                      if (moves.isEmpty)
                        const Text('No eligible moves for this selection.'),
                      for (final m in moves)
                        ListTile(
                          leading: const Icon(Icons.swap_horiz),
                          title: Text(
                            '${labels[m["source"]]} → ${labels[m["destination"]]}',
                          ),
                          subtitle: Text(
                            '1 bus · ${m["minutes"]} min travel · ₹${m["cost"]} · ${data["duration"]} min deployment',
                          ),
                        ),
                      if (canSubmit && moves.isNotEmpty && error == null)
                        FilledButton(
                          onPressed: () => _load(submit: true),
                          child: Text(
                            'Recalculate & submit entire network plan (${(data["moves"] as List).length} buses)',
                          ),
                        ),
                      ExpansionTile(
                        title: Text('Approvals & history · ${history.length}'),
                        subtitle: const Text(
                          'All dates and slots for selected routes',
                        ),
                        initiallyExpanded: history.any(
                          (h) => h['status'] == 'PENDING_APPROVAL',
                        ),
                        children: [for (final h in history) transfer(h)],
                      ),
                      Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Route comparison · Page ${page + 1}'),
                          IconButton(
                            onPressed: page > 0
                                ? () => setState(() => page--)
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            onPressed: (page + 1) * 10 < rows.length
                                ? () => setState(() => page++)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                      for (final r in rows.skip(page * 10).take(10)) rowCard(r),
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
