import 'package:material_ui/material_ui.dart';

/// Recurrence evidence stays separate from dated events and operational alerts.
class EventReferences extends StatelessWidget {
  const EventReferences({
    super.key,
    required this.events,
    required this.year,
    this.filter = '',
    this.evidence = const [],
    this.canVerify = false,
    this.onVerify,
    this.onPlan,
  });

  final List events;
  final int year;
  final String filter;
  final List evidence;
  final bool canVerify;
  final void Function(Map seriesEvidence)? onVerify;
  final void Function(Map seriesEvidence)? onPlan;

  Map? _findEvidenceByName(String name) {
    final target = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    for (final item in evidence) {
      if (item is Map) {
        final itemName = (item['name'] ?? '')
            .toString()
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), ' ');
        if (itemName == target) return item;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final history = <String, Map<int, Set<String>>>{};
    final scheduled = <String>{};
    final upcoming = <String, Map>{};
    final depots = <String, Set<String>>{};
    for (final event in events) {
      final date = DateTime.parse(event['start']);
      final name = event['name'] as String;
      if (date.year == year) {
        scheduled.add(name);
        if (event['status'] == 'Upcoming') {
          final id = event['id'].toString();
          upcoming[id] = event;
          if (event['depot'] != null) {
            depots.putIfAbsent(id, () => {}).add(event['depot']);
          }
        }
      }
      if (date.year == year - 1 || date.year == year - 2) {
        final dates = history.putIfAbsent(name, () => {});
        dates
            .putIfAbsent(date.year, () => {})
            .add("${event['start']} – ${event['end']} · ${event['depot']}");
      }
    }

    final verifiedEntries = <Map>[];
    final verifiedNames = <String>{};
    final yearKey = '$year';
    for (final item in evidence) {
      if (item is! Map) continue;
      final latest = (item['latest_reviews'] as Map?)?[yearKey];
      if (latest is! Map) continue;
      final status = '${latest['verification'] ?? ''}';
      if (status == 'Confirmed' || status == 'Tentative') {
        final searchBlob =
            '${item['name']} ${item['location']} ${item['depots']} $status ${latest['source']} ${latest['start']} ${latest['end']}'
                .toLowerCase();
        if (filter.isEmpty || searchBlob.contains(filter)) {
          verifiedEntries.add({'series': item, 'review': latest});
        }
        final nm = (item['name'] ?? '').toString();
        if (nm.isNotEmpty) verifiedNames.add(nm);
      }
    }

    final references = history.entries
        .where(
          (entry) =>
              entry.value.length == 2 &&
              !scheduled.contains(entry.key) &&
              !verifiedNames.contains(entry.key) &&
              '$year unconfirmed ${entry.key} ${entry.value}'
                  .toLowerCase()
                  .contains(filter),
        )
        .toList();
    final dated =
        upcoming.values
            .where(
              (e) => "${e.values.join(' ')} ${depots[e['id'].toString()]}"
                  .toLowerCase()
                  .contains(filter),
            )
            .toList()
          ..sort((a, b) => a['start'].compareTo(b['start']));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (verifiedEntries.isNotEmpty)
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  leading: const Icon(Icons.verified_rounded),
                  title: Text('Verified $year Calendar (${verifiedEntries.length})'),
                  subtitle: const Text(
                    'Official or tentative dates recorded via append-only EventReview revisions.',
                  ),
                ),
                for (final entry in verifiedEntries) ...[
                  () {
                    final series = entry['series'] as Map;
                    final rev = entry['review'] as Map;
                    final depotList =
                        (series['depots'] as List?)?.join(', ') ?? '';
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${series['name']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text(
                                  '${rev['verification']} · r${rev['revision']}',
                                ),
                              ),
                            ],
                          ),
                          Text(
                            "${rev['start'] ?? '—'} – ${rev['end'] ?? '—'} · $depotList",
                          ),
                          Text(
                            "Source: ${rev['source']} · Reviewer: ${rev['reviewer']}",
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (rev['url'] != null && '${rev['url']}'.isNotEmpty)
                            SelectableText(
                              '${rev['url']}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (onPlan != null)
                                OutlinedButton.icon(
                                  onPressed: () => onPlan!(series),
                                  icon: const Icon(
                                    Icons.analytics_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Explainable Surge Plan'),
                                ),
                              if (canVerify && onVerify != null)
                                TextButton.icon(
                                  onPressed: () => onVerify!(series),
                                  icon: const Icon(
                                    Icons.edit_calendar_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Add Revision'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }(),
                  const Divider(height: 1),
                ],
              ],
            ),
          ),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: const Icon(Icons.event_available_rounded),
                title: Text('Upcoming events · $year'),
                subtitle: Text(
                  dated.isEmpty
                      ? 'No matching upcoming dates in the workbook.'
                      : 'Dates from the synthetic event master',
                ),
              ),
              for (final e in dated)
                ListTile(
                  title: Text(e['name']),
                  subtitle: Text(
                    "${e['start']} – ${e['end']} · ${e['location']} · ${depots[e['id'].toString()]?.join(', ') ?? ''}",
                  ),
                ),
            ],
          ),
        ),
        if (references.isNotEmpty)
          Card(
            child: ExpansionTile(
              title: Text('$year planning references (${references.length})'),
              subtitle: Text(
                'Dates unconfirmed · Listed in both ${year - 2} and ${year - 1}. Historical dates and depots only.',
              ),
              children: [
                for (final entry in references)
                  () {
                    final matchedEvidence = _findEvidenceByName(entry.key);
                    return ListTile(
                      title: Text(entry.key),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              for (final y in [year - 2, year - 1])
                                ...entry.value[y]!,
                            ].join('\n'),
                          ),
                          if (matchedEvidence != null &&
                              (onPlan != null ||
                                  (canVerify && onVerify != null))) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (onPlan != null)
                                  OutlinedButton.icon(
                                    onPressed: () => onPlan!(matchedEvidence),
                                    icon: const Icon(
                                      Icons.insights_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Plan Surge'),
                                  ),
                                if (canVerify && onVerify != null)
                                  FilledButton.tonalIcon(
                                    onPressed: () => onVerify!(matchedEvidence),
                                    icon: const Icon(
                                      Icons.fact_check_outlined,
                                      size: 16,
                                    ),
                                    label: Text('Verify $year Date'),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }(),
              ],
            ),
          ),
      ],
    );
  }
}
