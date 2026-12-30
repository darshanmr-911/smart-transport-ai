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

  @override
  Widget build(BuildContext context) {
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
