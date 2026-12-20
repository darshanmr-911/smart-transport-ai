import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  String _selectedSeverity = 'All';
  Map<String, dynamic>? _alertsPayload;
  bool _isLoading = true;
  String? _error;

  static const List<String> _severities = ['All', 'Critical', 'High', 'Medium'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAlerts());
  }

  Future<void> _loadAlerts() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchAlerts(
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        year: provider.selectedYear,
        month: provider.selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _alertsPayload = res;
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

  static IconData _alertIcon(String type) {
    switch (type) {
      case 'CAPACITY_EXCEEDED':
        return Icons.bus_alert_rounded;
      case 'ROUTE_OVERCROWDED':
        return Icons.groups_2_rounded;
      case 'FESTIVAL_APPROACHING':
        return Icons.festival_rounded;
      case 'WEATHER_DELAY':
        return Icons.thunderstorm_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  static String _alertTypeLabel(String type) {
    switch (type) {
      case 'CAPACITY_EXCEEDED':
        return 'Fleet Capacity';
      case 'ROUTE_OVERCROWDED':
        return 'Overcrowded Bus';
      case 'FESTIVAL_APPROACHING':
        return 'Festival Surge';
      case 'WEATHER_DELAY':
        return 'Weather Advisory';
      default:
        return 'Operational Alert';
    }
  }

  @override
  Widget build(BuildContext context) {
    final allAlerts = (_alertsPayload?['alerts'] as List<dynamic>?) ?? [];
    final sevCounts =
        (_alertsPayload?['severity_counts'] as Map<String, dynamic>?) ?? {};

    final filtered = _selectedSeverity == 'All'
        ? allAlerts
        : allAlerts
            .where(
              (a) =>
                  (a as Map<String, dynamic>)['severity'] == _selectedSeverity,
            )
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Automatic Operational Alerts'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadAlerts,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilterHeaderBar(
                        showWeather: true,
                        showPeriod: true,
                        onFilterChanged: _loadAlerts,
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _severities.map((sev) {
                            final selected = _selectedSeverity == sev;
                            final count = sev == 'All'
                                ? allAlerts.length
                                : (sevCounts[sev] ?? 0);
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text('$sev ($count)'),
                                selected: selected,
                                showCheckmark: false,
                                onSelected: (_) {
                                  setState(() => _selectedSeverity = sev);
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _isLoading && _alertsPayload == null
                      ? const BusLoadingWidget(
                          message: 'Scanning fleet capacity, crowd & weather alerts...',
                        )
                      : _error != null && _alertsPayload == null
                          ? Center(child: Text('Error: $_error'))
                          : filtered.isEmpty
                              ? const Center(
                                  child: Text('No active alerts for this filter.'),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 6,
                                  ),
                                  itemCount: filtered.length,
                                  itemBuilder: (context, idx) {
                                    final alert =
                                        filtered[idx] as Map<String, dynamic>;
                                    final severity =
                                        (alert['severity'] as String?) ?? 'High';
                                    final type =
                                        (alert['type'] as String?) ?? '';
                                    final accent = AppTheme.badgeColor(severity);

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        side: BorderSide(
                                          color: accent.withValues(alpha: 0.35),
                                          width: 1.2,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  padding:
                                                      const EdgeInsets.all(9),
                                                  decoration: BoxDecoration(
                                                    color: accent.withValues(
                                                      alpha: 0.12,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          10,
                                                        ),
                                                  ),
                                                  child: Icon(
                                                    _alertIcon(type),
                                                    color: accent,
                                                    size: 22,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        (alert['title']
                                                                as String?) ??
                                                            '',
                                                        style: const TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        '${_alertTypeLabel(type)}  •  Depot: ${alert['depot']}',
                                                        style: const TextStyle(
                                                          fontSize: 11.5,
                                                          color: Color(
                                                            0xFF64748B,
                                                          ),
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                StatusBadge(label: severity),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Text(
                                              (alert['message'] as String?) ??
                                                  '',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: Color(0xFF1E293B),
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Container(
                                              padding: const EdgeInsets.all(10),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF8FAFC),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: const Color(
                                                    0xFFE2E8F0,
                                                  ),
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  const Icon(
                                                    Icons.check_circle_outline,
                                                    size: 17,
                                                    color: Color(0xFF00796B),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      'Recommended Action: ${alert['recommended_action']}',
                                                      style: const TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Color(
                                                          0xFF00695C,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
