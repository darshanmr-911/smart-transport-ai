import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/transport_provider.dart';

class DailyReports extends StatefulWidget {
  const DailyReports({super.key, required this.end});
  final String end;
  @override
  State<DailyReports> createState() => _ReportsState();
}

class _ReportsState extends State<DailyReports> {
  String kind = 'events';
  bool busy = false;
  String? error;
  Map? preview;
  final values = <String, String>{};

  Map<String, String> get fields => {
    if ([
      'routes',
      'yearly',
      'monthly',
      'depot',
      'fleet',
      'recommendations',
      'transfers',
    ].contains(kind))
      'date': 'Forecast start (YYYY-MM-DD)',
    if (['routes', 'yearly', 'monthly', 'depot', 'fleet'].contains(kind))
      'end': 'Optional inclusive end (up to 366 days)',
    if ([
      'events',
      'event_evidence',
      'routes',
      'yearly',
      'monthly',
      'depot',
      'fleet',
      'recommendations',
    ].contains(kind)) ...{
      'depot': 'Optional depot (HRH or RMN)',
      'schedule': 'Optional schedule number',
    },
    if (kind == 'events' || kind == 'event_evidence')
      'year': 'Optional event year',
    if (['recommendations', 'transfers'].contains(kind)) ...{
      'minutes': 'Operating minutes',
      'duration': 'Trip minutes',
      'turnaround': 'Turnaround minutes',
    },
    if (kind == 'transfers') 'lead': 'Maximum transfer minutes',
  };

  Future<void> request([String? format]) async {
    final api = context.read<TransportProvider>().api;
    final filters = {
      for (final key in fields.keys)
        if (values[key]?.isNotEmpty == true) key: values[key]!,
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (format == null) {
        preview = await api.getJson('/daily/', {'report': kind, ...filters});
      } else {
        final bytes = await api.dailyReport(kind, format, filters);
        await FilePicker.saveFile(fileName: '$kind.$format', bytes: bytes);
      }
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<TransportProvider>().isSuperAdmin;
    return ExpansionTile(
      title: const Text('Reports and fleet planning'),
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final k in [
              'events',
              'event_evidence',
              'training',
              'backtest',
              'monthly',
              'yearly',
              'routes',
              'depot',
              'fleet',
              'recommendations',
              'transfers',
              if (admin) ...['validation', 'comparison'],
            ])
              ChoiceChip(
                label: Text(k),
                selected: kind == k,
                onSelected: busy
                    ? null
                    : (_) => setState(() {
                        kind = k;
                        preview = null;
                        error = null;
                      }),
              ),
          ],
        ),
        if (fields.containsKey('date'))
          Text(
            'Choose dates after ${widget.end}. Capacity uses the last schedule in the workbook.',
          ),
        if (kind == 'transfers')
          const Text(
            'Both depots · One-day simulation only. Verify crew, timetable and return plan before requesting approval.',
          ),
        for (final f in fields.entries)
          TextFormField(
            key: ValueKey(f.key),
            enabled: !busy,
            initialValue: values[f.key],
            decoration: InputDecoration(labelText: f.value),
            onChanged: (v) => setState(() {
              values[f.key] = v.trim();
              preview = null;
            }),
          ),
        if (error != null) Text(error!),
        if (busy) const LinearProgressIndicator(),
        Wrap(
          children: [
            TextButton(
              onPressed: busy ? null : () => request(),
              child: const Text('Preview'),
            ),
            if (preview != null)
              for (final fmt in ['pdf', 'xlsx'])
                TextButton(
                  onPressed: busy ? null : () => request(fmt),
                  child: Text('Save $fmt'),
                ),
          ],
        ),
        if (preview != null) ...[
          Text(preview!['subtitle']),
          Text("Showing up to 15 of ${preview!['rows'].length} rows"),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                for (final h in preview!['headers']) DataColumn(label: Text(h)),
              ],
              rows: [
                for (final r in preview!['rows'].take(15))
                  DataRow(
                    cells: [
                      for (final cell in r)
                        DataCell(Text(cell?.toString() ?? '—')),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
