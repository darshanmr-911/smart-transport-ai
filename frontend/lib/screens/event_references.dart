import 'package:material_ui/material_ui.dart';

/// Recurrence evidence stays separate from dated events and operational alerts.
class EventReferences extends StatelessWidget {
  const EventReferences({
    super.key,
    required this.events,
    required this.year,
    this.filter = '',
  });
  final List events;
  final int year;
  final String filter;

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
    final references = history.entries
        .where(
          (entry) =>
              entry.value.length == 2 &&
              !scheduled.contains(entry.key) &&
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
                  ListTile(
                    title: Text(entry.key),
                    subtitle: Text(
                      [
                        for (final y in [year - 2, year - 1])
                          ...entry.value[y]!,
                      ].join('\n'),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
