import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/transport_provider.dart';
import 'event_references.dart';

class UpcomingEventsScreen extends StatefulWidget {
  const UpcomingEventsScreen({super.key});

  @override
  State<UpcomingEventsScreen> createState() => _UpcomingEventsScreenState();
}

class _UpcomingEventsScreenState extends State<UpcomingEventsScreen> {
  late Future<Map<String, dynamic>> _request;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _request = _load();
  }

  Future<Map<String, dynamic>> _load() =>
      context.read<TransportProvider>().api.getJson('/daily/');

  void _refresh() => setState(() => _request = _load());

  Future<void> _openVerifyDialog(Map seriesEvidence, int year) async {
    final api = context.read<TransportProvider>().api;
    final latest = (seriesEvidence['latest_reviews'] as Map?)?['$year'] as Map?;
    final formKey = GlobalKey<FormState>();
    String verification = latest?['verification'] as String? ?? 'Confirmed';
    final startCtrl = TextEditingController(
      text: latest?['start'] as String? ?? '$year-01-15',
    );
    final endCtrl = TextEditingController(
      text: latest?['end'] as String? ?? '$year-01-15',
    );
    final sourceCtrl = TextEditingController(
      text: latest?['source'] as String? ?? '',
    );
    final urlCtrl = TextEditingController(
      text: latest?['url'] as String? ?? '',
    );
    String? submitError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Verify $year Date · ${seriesEvidence['name']}'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Records an append-only EventReview revision. Prior revisions are preserved.',
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: verification,
                    decoration: const InputDecoration(
                      labelText: 'Verification Status',
                    ),
                    items: const [
                      'Confirmed',
                      'Tentative',
                      'Unconfirmed',
                      'Cancelled',
                    ]
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setModalState(() => verification = val);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: startCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Start Date (YYYY-MM-DD)',
                    ),
                    validator: (v) {
                      if (verification == 'Confirmed' ||
                          verification == 'Tentative') {
                        final txt = (v ?? '').trim();
                        if (DateTime.tryParse(txt) == null ||
                            txt.length != 10) {
                          return 'Enter ISO date YYYY-MM-DD';
                        }
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: endCtrl,
                    decoration: const InputDecoration(
                      labelText: 'End Date (YYYY-MM-DD)',
                    ),
                    validator: (v) {
                      if (verification == 'Confirmed' ||
                          verification == 'Tentative') {
                        final txt = (v ?? '').trim();
                        if (DateTime.tryParse(txt) == null ||
                            txt.length != 10) {
                          return 'Enter ISO date YYYY-MM-DD';
                        }
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: sourceCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Source Citation',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter source citation'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Source URL (https://...)',
                    ),
                    validator: (v) {
                      final txt = (v ?? '').trim();
                      final uri = Uri.tryParse(txt);
                      if (uri == null ||
                          (uri.scheme != 'http' && uri.scheme != 'https') ||
                          uri.host.isEmpty) {
                        return 'Enter a valid http/https URL';
                      }
                      return null;
                    },
                  ),
                  if (submitError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      submitError!,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setModalState(() {
                        saving = true;
                        submitError = null;
                      });
                      try {
                        await api.postJson('/daily/', {
                          'action': 'review_event',
                          'series': seriesEvidence['series'],
                          'year': year,
                          'verification': verification,
                          'start': startCtrl.text.trim().isEmpty
                              ? null
                              : startCtrl.text.trim(),
                          'end': endCtrl.text.trim().isEmpty
                              ? null
                              : endCtrl.text.trim(),
                          'source': sourceCtrl.text.trim(),
                          'url': urlCtrl.text.trim(),
                        });
                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                        if (mounted) _refresh();
                      } catch (e) {
                        setModalState(() {
                          saving = false;
                          submitError = e.toString();
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Revision'),
            ),
          ],
        ),
      ),
    );
    startCtrl.dispose();
    endCtrl.dispose();
    sourceCtrl.dispose();
    urlCtrl.dispose();
  }

  Future<void> _openSurgePlanSheet(Map seriesEvidence, int year) async {
    final api = context.read<TransportProvider>().api;
    final depots = ((seriesEvidence['depots'] as List?) ?? ['HRH'])
        .map((e) => '$e')
        .toList();
    String depot = depots.first;
    final latest = (seriesEvidence['latest_reviews'] as Map?)?['$year'] as Map?;
    final startCtrl = TextEditingController(
      text: latest?['start'] as String? ?? '$year-02-10',
    );
    final endCtrl = TextEditingController(
      text: latest?['end'] as String? ?? '$year-02-11',
    );
    final minutesCtrl = TextEditingController(text: '840');
    final durationCtrl = TextEditingController(text: '90');
    final turnaroundCtrl = TextEditingController(text: '10');
    final leadCtrl = TextEditingController(text: '60');
    Map<String, dynamic>? plan;
    String? error;
    bool loading = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cap = plan?['capacity_summary'] as Map?;
          final preview = plan?['transfer_preview'] as Map?;
          final allocs = (preview?['allocations'] as List?) ?? [];
          final recs = (plan?['schedule_recommendations'] as List?) ?? [];
          final evidence = (plan?['evidence'] as List?) ?? [];
          final disclosures = (plan?['disclosures'] as List?) ?? [];

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.85,
            maxChildSize: 0.96,
            builder: (ctx, scrollCtrl) => ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Explainable Surge Plan · ${seriesEvidence['name']}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 120,
                      child: DropdownButtonFormField<String>(
                        initialValue: depot,
                        decoration: const InputDecoration(labelText: 'Depot'),
                        items: ['HRH', 'RMN']
                            .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheetState(() => depot = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: startCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Start (YYYY-MM-DD)',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: endCtrl,
                        decoration: const InputDecoration(
                          labelText: 'End (YYYY-MM-DD)',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: minutesCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Open mins',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: durationCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Trip mins',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: turnaroundCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Turn mins',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: leadCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Lead mins',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: loading
                      ? null
                      : () async {
                          setSheetState(() {
                            loading = true;
                            error = null;
                          });
                          try {
                            final res = await api.postJson('/daily/', {
                              'action': 'event_plan',
                              'series': seriesEvidence['series'],
                              'depot': depot,
                              'start': startCtrl.text.trim(),
                              'end': endCtrl.text.trim(),
                              'minutes': int.tryParse(minutesCtrl.text) ?? 840,
                              'duration': int.tryParse(durationCtrl.text) ?? 90,
                              'turnaround':
                                  int.tryParse(turnaroundCtrl.text) ?? 10,
                              'lead': int.tryParse(leadCtrl.text) ?? 60,
                            });
                            setSheetState(() {
                              plan = res;
                              loading = false;
                            });
                          } catch (e) {
                            setSheetState(() {
                              error = e.toString();
                              loading = false;
                            });
                          }
                        },
                  icon: const Icon(Icons.auto_graph_rounded),
                  label: Text(
                    loading ? 'Computing plan...' : 'Compute Read-Only Surge Plan',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ],
                if (plan != null) ...[
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Model: ${plan!['counterfactual_model']} (${plan!['normal_rows']} non-event rows)',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            "Normal Baseline/day: ${plan!['baseline_daily_passengers']} pax · "
                            "Historical Change: ${plan!['historical_change_pct'] != null ? '${plan!['historical_change_pct']}%' : 'Unavailable'} · "
                            "Scenario/day: ${plan!['scenario_daily_passengers'] ?? '—'} pax",
                          ),
                          const SizedBox(height: 4),
                          Text('${plan!['surge_explanation']}'),
                        ],
                      ),
                    ),
                  ),
                  if (evidence.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Historical Workbook Evidence',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            for (final ev in evidence)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  "${(ev as Map)['start']}–${ev['end']} (${ev['source']}): "
                                  "Before ${ev['before']?.round() ?? '—'} · Event ${ev['event_daily']?.round() ?? '—'} · "
                                  "After ${ev['after']?.round() ?? '—'} · Overlaps: ${(ev['overlaps'] as List?)?.join(', ') ?? 'None'} · "
                                  "Ops rows: ${(ev['operations'] as List?)?.length ?? 0} · Min spares: ${ev['min_spares'] ?? '—'} · "
                                  "Transfer mins: ${ev['transfer_minutes'] ?? '—'}",
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (cap != null) ...[
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Peak-Day Capacity & Inter-Depot Transfer Preview (Read-Only)',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              "Unserved: ${cap['unserved']} pax · Extra trips: ${cap['additional_trips']} · "
                              "Extra buses: ${cap['additional_buses']} · Cycles/bus: ${cap['cycles_per_bus']}",
                            ),
                            if (allocs.isNotEmpty)
                              for (final a in allocs)
                                Text(
                                  "Suggested transfer: ${(a as Map)['source_depot_name']} -> ${a['destination_depot_name']} "
                                  "(${a['allocated_buses']} buses, ${a['estimated_travel_mins']} min)",
                                )
                            else if (preview != null)
                              Text(
                                "No transfer proposed. Shortage after check: ${preview['shortage']} buses.",
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (recs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Top Schedule Recommendations',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    for (final r in recs.take(10))
                      ListTile(
                        dense: true,
                        title: Text(
                          "${(r as Map)['schedule']} · ${r['origin']} -> ${r['destination']} (${r['service']})",
                        ),
                        subtitle: Text(
                          "Baseline ${r['baseline_demand']} · Scenario ${r['scenario_demand']} · Cap ${r['capacity']} · "
                          "Unserved ${r['unserved']} · +${r['additional_trips']} trips / +${r['additional_buses']} buses",
                        ),
                      ),
                  ],
                  if (disclosures.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Data Transparency Disclosures',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            for (final d in disclosures)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('• $d'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
    startCtrl.dispose();
    endCtrl.dispose();
    minutesCtrl.dispose();
    durationCtrl.dispose();
    turnaroundCtrl.dispose();
    leadCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Upcoming Events'),
        actions: [
          IconButton(
            tooltip: 'Refresh events',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: FutureBuilder<Map<String, dynamic>>(
              future: _request,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Could not load events. Retry'),
                    ),
                  );
                }
                final active = snapshot.data?['active'];
                final events = active?['events'] as List? ?? [];
                final evidence = snapshot.data?['evidence'] as List? ?? [];
                if (events.isEmpty) {
                  return const Center(
                    child: Text('No event calendar is available yet.'),
                  );
                }
                final planningYear = DateTime.parse(active['end']).year + 1;
                final years = <int>{
                  planningYear,
                  for (final e in events)
                    if (e['status'] == 'Upcoming')
                      DateTime.parse(e['start']).year,
                }.toList()..sort();
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Search events, locations or depot codes',
                      ),
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                    const SizedBox(height: 16),
                    const Text('Workbook calendar · Indian Standard Time'),
                    const SizedBox(height: 8),
                    for (final year in years)
                      EventReferences(
                        key: ValueKey(year),
                        events: events,
                        year: year,
                        filter: _query,
                        evidence: evidence,
                        canVerify: provider.isSuperAdmin,
                        onVerify: (series) => _openVerifyDialog(series, year),
                        onPlan: (series) => _openSurgePlanSheet(series, year),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
