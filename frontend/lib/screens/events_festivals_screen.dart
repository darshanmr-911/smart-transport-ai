import '../core/widgets/responsive.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'daily_screen.dart';
import 'event_references.dart';

class EventsFestivalsScreen extends StatefulWidget {
  const EventsFestivalsScreen({super.key});

  @override
  State<EventsFestivalsScreen> createState() => _EventsFestivalsScreenState();
}

class _EventsFestivalsScreenState extends State<EventsFestivalsScreen> {
  Map<String, dynamic>? _eventsPayload;
  List _calendar = [];
  int? _planningYear;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEvents());
  }

  Future<void> _loadEvents() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final daily = await provider.api.getJson('/daily/');
      if (!mounted) return;
      setState(() {
        _calendar = daily['active']?['events'] ?? [];
        final end = daily['active']?['end'];
        _planningYear = end == null ? null : DateTime.parse(end).year + 1;
      });
      final res = await provider.api.fetchEvents(
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        year: provider.selectedYear,
      );
      if (!mounted) return;
      setState(() {
        _eventsPayload = res;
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
    final events = (_eventsPayload?['events'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Events & Festivals'),
        actions: [
          IconButton(
            tooltip: 'Daily demand and event calendar',
            icon: const Icon(Icons.calendar_month),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const DailyScreen())),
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
            constraints: const BoxConstraints(maxWidth: 1050),
            child: RefreshIndicator(
              onRefresh: _loadEvents,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_calendar.isNotEmpty)
                      EventReferences(
                        events: _calendar,
                        year:
                            _planningYear ??
                            context.read<TransportProvider>().selectedYear,
                      ),
                    FilledButton.icon(
                      icon: const Icon(Icons.calendar_month),
                      label: const Text(
                        'Open workbook calendar and measured changes',
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const DailyScreen()),
                      ),
                    ),
                    FilterHeaderBar(
                      showWeather: true,
                      onFilterChanged: _loadEvents,
                    ),
                    const SizedBox(height: 14),
                    if (_isLoading && _eventsPayload == null)
                      const BusLoadingWidget(
                        message:
                            'Predicting festival & jathre ridership surges...',
                      )
                    else if (_error != null && _eventsPayload == null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              Text('Error loading events: $_error'),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: _loadEvents,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      if (events.isNotEmpty)
                        _EventSurgeChartCard(events: events),
                      const SizedBox(height: 14),
                      Text(
                        'Legacy simulations (${events.length})',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...events.map(
                        (ev) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _EventSurgeCard(
                            event: ev as Map<String, dynamic>,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EventSurgeChartCard extends StatelessWidget {
  const _EventSurgeChartCard({required this.events});

  final List<dynamic> events;

  @override
  Widget build(BuildContext context) {
    final topEvents = events.take(7).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AI-Predicted Festival Demand Surge (%)',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 190,
              child: BarChart(
                duration: const Duration(milliseconds: 650),
                curve: Curves.easeOutCubic,
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  borderData: FlBorderData(show: false),
                  gridData: const FlGridData(
                    show: true,
                    drawVerticalLine: false,
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 38,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}%',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                        getTitlesWidget: (v, _) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= topEvents.length) {
                            return const SizedBox.shrink();
                          }
                          final ev = topEvents[idx] as Map<String, dynamic>;
                          final shortName = (ev['name'] as String)
                              .split(' ')
                              .first;
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              shortName,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(topEvents.length, (index) {
                    final ev = topEvents[index] as Map<String, dynamic>;
                    final surge = (ev['predicted_surge_pct'] as num).toDouble();
                    return BarChartGroupData(
                      x: index,
                      barRods: [
                        BarChartRodData(
                          toY: surge,
                          width: 22,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                          color: surge >= 25
                              ? const Color(0xFFC62828)
                              : const Color(0xFFAD1457),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventSurgeCard extends StatelessWidget {
  const _EventSurgeCard({required this.event});

  final Map<String, dynamic> event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surgePct = event['predicted_surge_pct'];
    final extraBuses = event['extra_buses_recommended'];
    final extraPax = AppFormatters.number(
      event['predicted_extra_daily_passengers'] as num?,
    );
    final affectedRoutes = (event['affected_routes'] as List<dynamic>?) ?? [];
    final depots = ((event['depots_affected'] as List<dynamic>?) ?? []).join(
      ', ',
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,

              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFCE4EC),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.festival_rounded,
                    color: Color(0xFFAD1457),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (event['name'] as String?) ?? '',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${event['category']}  •  ${event['date_window']}  •  Depots: $depots',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusBadge(label: '+$surgePct% Surge'),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              (event['description'] as String?) ?? '',
              style: TextStyle(
                fontSize: 12.5,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: '+$extraBuses Extra Buses Recommended',
                  icon: Icons.directions_bus_rounded,
                ),
                StatusBadge(
                  label: '+$extraPax Extra Pax / Day',
                  icon: Icons.groups_rounded,
                ),
                StatusBadge(
                  label: '${event['impact_badge']} Impact',
                  compact: true,
                ),
              ],
            ),
            if (affectedRoutes.isNotEmpty) ...[
              const Divider(height: 22),
              const Text(
                'Top Affected Corridors & Schedules:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: affectedRoutes.map((r) {
                  final routeMap = r as Map<String, dynamic>;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '[${routeMap['depot']} #${routeMap['scch_no']}] ${routeMap['route']} (${routeMap['service_type']})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
