import '../core/widgets/responsive.dart';

import 'dart:async';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/transport_provider.dart';
import 'daily_reports.dart';
import 'event_references.dart';

class DailyScreen extends StatefulWidget {
  const DailyScreen({super.key});
  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> {
  Map<String, dynamic> data = {}, prediction = {};
  String? busy, error;
  String filter = '', routeFilter = '';
  Map? route;
  DateTime? day;
  final inputs = <String, String>{};
  Timer? timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> run(String label, Future<void> Function() task) async {
    if (busy != null) return;
    setState(() {
      busy = label;
      error = null;
    });
    try {
      await task();
    } catch (e) {
      error = e.toString();
    } finally {
      timer?.cancel();
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> refresh([String? action, String? version]) async {
    final api = context.read<TransportProvider>().api;
    await run(action ?? 'Loading', () async {
      if (action == 'upload') {
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['xlsx'],
        );
        if (files.isEmpty) return;
        final file = files.single;
        await api.uploadDataset(
          file.name,
          await file.readAsBytes(),
          daily: true,
        );
      } else if (action != null) {
        if (action == 'train') {
          timer = Timer.periodic(const Duration(milliseconds: 300), (t) async {
            try {
              final status = await api.getJson('/daily/', {'status': '1'});
              if (mounted && t.isActive) {
                setState(() => busy = status['state'] ?? 'Pending');
              }
            } catch (_) {
              t.cancel();
            }
          });
        }
        await api.postJson('/daily/', {
          'action': action,
          'dataset': data['current']?['dataset'],
          'version': version,
        });
      }
      data = await api.getJson('/daily/');
      route = null;
      day = null;
      prediction = {};
      inputs.clear();
    });
  }

  Widget event(Map e) {
    final normal = e['normal'] as num?, actual = e['observed'] as num?;
    final peak = max(normal ?? 0, actual ?? 0);
    return ExpansionTile(
      title: Text("${e['name']} · ${e['depot']}"),
      subtitle: Text("${e['start']} – ${e['end']} · ${e['status']}"),
      children: [
        Text("${e['location']} · ${e['category']} · ${e['id']}"),
        if (e['event_daily'] != null)
          Text(
            "Daily mean · week before ${e['before']?.round() ?? '—'} · event ${e['event_daily'].round()} · week after ${e['after']?.round() ?? '—'}",
          ),
        if (normal == null || actual == null)
          const Text('Insufficient matching daily records')
        else ...[
          for (final v in {'Normal': normal, 'Event': actual}.entries) ...[
            Text('${v.key} · ${v.value.round()} passengers/day'),
            LinearProgressIndicator(value: peak == 0 ? 0 : v.value / peak),
          ],
          Text(
            "Change ${e['additional'].round()} per day · ${e['percent']?.toStringAsFixed(1) ?? 'undefined'}%",
          ),
        ],
      ],
    );
  }

  Widget planner(List routes) {
    final api = context.read<TransportProvider>().api;
    final matches = routes.where(
      (r) => r.values.join(' ').toLowerCase().contains(routeFilter),
    );
    final end = DateTime.parse(data['active']['end']);
    return ExpansionTile(
      title: const Text('Forecast a schedule'),
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search depot code, schedule, endpoint or service',
          ),
          onChanged: (v) => setState(() => routeFilter = v.toLowerCase()),
        ),
        for (final r in matches.take(6))
          ListTile(
            selected: r == route,
            title: Text(
              "${r['depot']} · ${r['schedule']} · ${r['origin']} → ${r['destination']} · ${r['service']}",
            ),
            onTap: () => setState(() {
              route = r;
              prediction = {};
              inputs.clear();
              for (final key in ['seats', 'trips']) {
                inputs[key] = r[key].toString();
              }
            }),
          ),
        if (matches.isEmpty) const Text('No matching schedules'),
        if (route != null) ...[
          Text("Selected ${route!['depot']} / ${route!['schedule']}"),
          TextButton(
            onPressed: () async {
              final start = end.add(const Duration(days: 1));
              final picked = await showDatePicker(
                context: context,
                firstDate: start,
                lastDate: DateTime(start.year + 10),
                initialDate: day ?? start,
              );
              if (mounted && picked != null) {
                setState(() {
                  day = picked;
                  prediction = {};
                });
              }
            },
            child: Text(
              day?.toIso8601String().split('T').first ?? 'Choose forecast date',
            ),
          ),
          const Text(
            'Optional capacity scenario · edit the last recorded seats and trips. Enter all four remaining fields to include bus reuse.',
          ),
          for (final k in const {
            'seats': 'Seats per trip',
            'trips': 'Scheduled trips',
            'available': 'Spare buses',
            'minutes': 'Operating minutes',
            'duration': 'Trip minutes',
            'turnaround': 'Turnaround minutes',
          }.entries)
            TextFormField(
              key: ValueKey(
                '${route!['depot']}-${route!['schedule']}-${k.key}',
              ),
              initialValue: inputs[k.key],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: k.value),
              onChanged: (v) => setState(() {
                inputs[k.key] = v;
                prediction = {};
              }),
            ),
          FilledButton(
            onPressed: day == null || busy != null
                ? null
                : () => run('Predicting', () async {
                    prediction = await api.postJson('/daily/', {
                      'action': 'forecast',
                      'date': day!.toIso8601String().split('T').first,
                      'depot': route!['depot'],
                      'schedule': route!['schedule'],
                      if (inputs.length > 2) ...inputs,
                    });
                  }),
            child: const Text('Predict demand'),
          ),
          if (prediction.isNotEmpty) ...[
            Text(
              "Predicted ${prediction['passengers']} · Shakthi ${prediction['shakthi']} · Paid ${prediction['paid']}",
            ),
            Text(
              "90th percentile absolute test error · ${prediction['absolute_error_p90'].round()} passengers",
            ),
            Text(prediction['reason']),
            if (prediction.containsKey('capacity'))
              Text(
                "Capacity ${prediction['capacity']} · Unserved ${prediction['unserved']}\nAdd ${prediction['additional_trips']} trips · ${prediction['additional_buses']} extra buses · ${prediction['deployable']} available to deploy · ${prediction['shortage']} short. Assumes evenly spaced trips and vehicle reuse.",
              ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final current = data['current'] ?? {}, active = data['active'];
    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Daily demand'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Synthetic schedule data · HRH Harohalli · RMN Ramanagara',
          ),
          if (busy != null) ...[const LinearProgressIndicator(), Text(busy!)],
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (provider.isSuperAdmin) ...[
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy == null ? () => refresh('upload') : null,
                  child: const Text('Import daily XLSX pack'),
                ),
                FilledButton(
                  onPressed: busy == null && current.isNotEmpty
                      ? () => refresh('train')
                      : null,
                  child: const Text('Train Models'),
                ),
              ],
            ),
            if (current.isNotEmpty)
              ExpansionTile(
                title: Text(
                  "${current['rows']} valid rows · ${current['event_count']} events",
                ),
                subtitle: Text(
                  "${current['filename']} · ${current['duplicates']} duplicates",
                ),
                children: [
                  Text("${current['imported']} · ${current['depots']}"),
                  for (final r in current['preview'])
                    Text(
                      "${r['date']} · ${r['depot']} ${r['schedule']} · ${r['origin']} → ${r['destination']} · ${r['total']}",
                    ),
                ],
              ),
            ExpansionTile(
              title: const Text('Version history'),
              children: [
                for (final i in data['imports'] ?? [])
                  Text(
                    "${i['filename']} · ${i['imported']} · ${i['rows']} rows",
                  ),
                for (final h in data['history'] ?? [])
                  ListTile(
                    title: Text("${h['state']} · ${h['started']}"),
                    subtitle: Text("${h['selected'] ?? ''} · ${h['version']}"),
                    trailing:
                        h['state'] == 'Completed' &&
                            h['version'] != active?['version']
                        ? TextButton(
                            onPressed: busy == null
                                ? () => refresh('rollback', h['version'])
                                : null,
                            child: const Text('Restore'),
                          )
                        : null,
                  ),
              ],
            ),
          ],
          if (active == null && busy == null)
            const Text('No validated daily model available.'),
          if (active != null) ...[
            Text(
              "${active['selected']} · ${active['start']} – ${active['end']}",
            ),
            ExpansionTile(
              title: Text(
                "Test MAE ${active['test']['mae'].toStringAsFixed(1)} · lowest validation RMSE selected",
              ),
              children: [
                if (active['validation'] is Map) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Model')),
                        DataColumn(label: Text('Split')),
                        DataColumn(label: Text('MAE')),
                        DataColumn(label: Text('RMSE')),
                        DataColumn(label: Text('MAPE %')),
                        DataColumn(label: Text('R²')),
                      ],
                      rows: [
                        for (final entry
                            in (active['validation'] as Map).entries)
                          DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  "${entry.key}${entry.key == active['selected'] ? ' *' : ''}",
                                ),
                              ),
                              const DataCell(Text('Validation')),
                              DataCell(
                                Text(
                                  (entry.value['mae'] as num?)?.toStringAsFixed(
                                        2,
                                      ) ??
                                      '—',
                                ),
                              ),
                              DataCell(
                                Text(
                                  (entry.value['rmse'] as num?)
                                          ?.toStringAsFixed(2) ??
                                      '—',
                                ),
                              ),
                              DataCell(
                                Text(
                                  (entry.value['mape'] as num?)
                                          ?.toStringAsFixed(2) ??
                                      '—',
                                ),
                              ),
                              DataCell(
                                Text(
                                  (entry.value['r2'] as num?)?.toStringAsFixed(
                                        4,
                                      ) ??
                                      '—',
                                ),
                              ),
                            ],
                          ),
                        if (active['test_candidates'] is Map)
                          for (final entry
                              in (active['test_candidates'] as Map).entries)
                            DataRow(
                              cells: [
                                DataCell(
                                  Text(
                                    "${entry.key}${entry.key == active['selected'] ? ' *' : ''}",
                                  ),
                                ),
                                const DataCell(Text('Test')),
                                DataCell(
                                  Text(
                                    (entry.value['mae'] as num?)
                                            ?.toStringAsFixed(2) ??
                                        '—',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    (entry.value['rmse'] as num?)
                                            ?.toStringAsFixed(2) ??
                                        '—',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    (entry.value['mape'] as num?)
                                            ?.toStringAsFixed(2) ??
                                        '—',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    (entry.value['r2'] as num?)
                                            ?.toStringAsFixed(4) ??
                                        '—',
                                  ),
                                ),
                              ],
                            ),
                      ],
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: SelectableText(
                    "Dataset ${active['dataset']}\nModel ${active['version']}\n"
                    "${active['trained']} · ${active['seconds'].toStringAsFixed(2)} s\n"
                    "Non-event planning rows: ${active['normal_rows'] ?? 0}\n"
                    "${active['periods']}\nValidation ${active['validation']}\nTest ${active['test']}",
                  ),
                ),
              ],
            ),
            if (active['coverage'] is Map || active['monthly_trends'] is Map)
              ExpansionTile(
                title: const Text('Data Transparency & Workbook Coverage'),
                children: [
                  if (active['coverage'] is Map)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        "Auxiliary tabs (excluded from passenger sums): ${active['coverage']}",
                      ),
                    ),
                  if (active['source_audit'] is List &&
                      (active['source_audit'] as List).isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text(
                        'Workbook 9_Data_Audit Summary',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    for (final row in (active['source_audit'] as List).take(12))
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        child: Text((row as List).join(' · ')),
                      ),
                  ],
                  if (active['monthly_trends'] is Map)
                    for (final entry
                        in (active['monthly_trends'] as Map).entries)
                      ListTile(
                        dense: true,
                        title: Text(
                          "Monthly source (${entry.key}): ${entry.value['file']}",
                        ),
                        subtitle: Text(
                          "SHA-256 ${(entry.value['sha256'] as String).substring(0, 16)}… · "
                          "${(entry.value['months'] as List).length} months (kept separate from daily grain)",
                        ),
                      ),
                ],
              ),
            DailyReports(key: ValueKey(active['version']), end: active['end']),
            planner(data['routes']),
            if (active['backtest'] != null)
              ExpansionTile(
                title: const Text('Held-out synthetic demand vs forecast'),
                children: [
                  for (final depot in ['HRH', 'RMN'])
                    ExpansionTile(
                      title: Text(depot),
                      children: [
                        for (final b in active['backtest'])
                          if (b['depot'] == depot)
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                children: [
                                  Text(
                                    "${b['date']} · Synthetic ${b['total']} · Predicted ${b['predicted']}",
                                  ),
                                  for (final k in ['total', 'predicted'])
                                    LinearProgressIndicator(
                                      color: k == 'total'
                                          ? Colors.teal
                                          : Colors.orange,
                                      value:
                                          b[k] /
                                          max(
                                            1,
                                            max(
                                              b['total'] as int,
                                              b['predicted'] as int,
                                            ),
                                          ),
                                    ),
                                ],
                              ),
                            ),
                      ],
                    ),
                ],
              ),
            const Divider(),
            const Text(
              'Event calendar · IST',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'Future dates beyond the sheet are unconfirmed. Comparisons use non-event weekdays within six weeks. Events can overlap. Changes do not establish causation.',
            ),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Filter by YYYY-MM, event, depot code or status',
              ),
              onChanged: (v) => setState(() => filter = v.toLowerCase()),
            ),
            EventReferences(
              events: active['events'],
              year: DateTime.parse(active['end']).year + 1,
              filter: filter,
            ),
            for (final e in active['events'])
              if (e.values.join(' ').toLowerCase().contains(filter)) event(e),
          ],
        ],
      ),
    );
  }
}
