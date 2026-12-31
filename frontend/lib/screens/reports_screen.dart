import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../providers/transport_provider.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _selectedReportType = 'monthly';
  Map<String, dynamic>? _reportPayload;
  bool _isLoading = true;
  String? _error;

  static const List<(String, String, IconData)> _reportOptions = [
    ('monthly', 'Monthly Demand', Icons.calendar_view_month_rounded),
    ('yearly', 'Yearly Summary', Icons.date_range_rounded),
    ('peak_day', 'Peak-Day & Surges', Icons.trending_up_rounded),
    ('route_wise', 'Route-Wise Forecast', Icons.alt_route_rounded),
    ('bus_utilization', 'Bus Utilization', Icons.directions_bus_rounded),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPreview());
  }

  Future<void> _loadPreview() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchReportPreview(
        reportType: _selectedReportType,
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        year: provider.selectedYear,
        month: provider.selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _reportPayload = res;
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

  Future<void> _downloadReport(String format) async {
    final provider = context.read<TransportProvider>();
    final uri = provider.api.buildReportExportUri(
      reportType: _selectedReportType,
      format: format,
      depot: provider.apiDepot,
      weather: provider.selectedWeather,
      year: provider.selectedYear,
      month: provider.selectedMonth,
    );

    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open download link: $uri')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = (_reportPayload?['report'] as Map<String, dynamic>?) ?? {};
    final summary = (report['summary'] as List<dynamic>?) ?? [];
    final headers = (report['headers'] as List<dynamic>?) ?? [];
    final previewRows = (report['preview_rows'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Downloadable Reports (PDF & Excel)'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadPreview,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilterHeaderBar(
                    showWeather: true,
                    showPeriod: true,
                    onFilterChanged: _loadPreview,
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Select Report Type',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _reportOptions.map((opt) {
                              final (key, label, icon) = opt;
                              final selected = _selectedReportType == key;
                              return ChoiceChip(
                                avatar: Icon(
                                  icon,
                                  size: 16,
                                  color: selected
                                      ? Colors.white
                                      : theme.colorScheme.primary,
                                ),
                                label: Text(label),
                                selected: selected,
                                showCheckmark: false,
                                selectedColor: const Color(0xFF0D47A1),
                                labelStyle: TextStyle(
                                  color: selected
                                      ? Colors.white
                                      : theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.w700,
                                ),
                                onSelected: (_) {
                                  setState(() => _selectedReportType = key);
                                  _loadPreview();
                                },
                              );
                            }).toList(),
                          ),
                          const Divider(height: 24),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFC62828),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                ),
                                onPressed: () => _downloadReport('pdf'),
                                icon: const Icon(Icons.picture_as_pdf_rounded),
                                label: const Text('Download PDF Report'),
                              ),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF2E7D32),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                ),
                                onPressed: () => _downloadReport('excel'),
                                icon: const Icon(Icons.table_view_rounded),
                                label: const Text('Download Excel (.xlsx)'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_isLoading)
                    const BusLoadingWidget(
                      message: 'Compiling operational report preview...',
                    )
                  else if (_error != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Failed to load report preview: $_error'),
                      ),
                    )
                  else if (report.isNotEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (report['title'] as String?) ?? 'Report Preview',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${report['subtitle']}  •  Rows: ${report['total_rows']}',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              children: summary.map((pair) {
                                final listPair = pair as List<dynamic>;
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        theme.colorScheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: theme.colorScheme.outlineVariant,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${listPair[0]}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                      Text(
                                        '${listPair[1]}',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 16),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowColor: WidgetStateProperty.all(
                                  theme.colorScheme.surfaceContainerHighest,
                                ),
                                columns: headers
                                    .map(
                                      (h) => DataColumn(
                                        label: Text(
                                          '$h',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                rows: previewRows.map((row) {
                                  final cells = row as List<dynamic>;
                                  return DataRow(
                                    cells: cells
                                        .map(
                                          (c) => DataCell(
                                            Text(
                                              '$c',
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                  );
                                }).toList(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
