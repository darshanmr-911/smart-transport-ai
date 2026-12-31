import '../core/widgets/responsive.dart';

import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/widgets/provenance_banner.dart';
import '../providers/transport_provider.dart';
import 'transfer_approval_screen.dart';

class EventAnalysisDetailScreen extends StatefulWidget {
  const EventAnalysisDetailScreen({
    super.key,
    this.series,
    this.canonicalEventId,
    this.manualEventId,
    required this.eventName,
    this.initialDepot = 'HRH',
    this.initialStartDate,
    this.initialEndDate,
    this.estimatedPeriodLabel,
    this.eventSummary,
  });

  final String? series;
  final int? canonicalEventId;
  final int? manualEventId;
  final String eventName;
  final String initialDepot;
  final String? initialStartDate;
  final String? initialEndDate;
  final String? estimatedPeriodLabel;
  final Map<String, dynamic>? eventSummary;

  @override
  State<EventAnalysisDetailScreen> createState() =>
      _EventAnalysisDetailScreenState();
}

class _EventAnalysisDetailScreenState extends State<EventAnalysisDetailScreen> {
  late String _depot;
  late final TextEditingController _startCtrl;
  late final TextEditingController _endCtrl;
  final _minutesCtrl = TextEditingController(text: '840');
  final _durationCtrl = TextEditingController(text: '90');
  final _turnaroundCtrl = TextEditingController(text: '10');
  final _leadCtrl = TextEditingController(text: '60');

  Map<String, dynamic>? _analysis;
  Map<String, dynamic>? _proposalResult;
  bool _loading = false;
  bool _exporting = false;
  bool _submittingProposal = false;
  String? _error;
  String? _proposalError;

  @override
  void initState() {
    super.initState();
    final upper = widget.initialDepot.trim().toUpperCase();
    _depot = (upper == 'RMN' || upper == 'HRH') ? upper : 'HRH';
    _startCtrl = TextEditingController(text: widget.initialStartDate ?? '');
    _endCtrl = TextEditingController(text: widget.initialEndDate ?? '');
    _runPrediction();
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    _minutesCtrl.dispose();
    _durationCtrl.dispose();
    _turnaroundCtrl.dispose();
    _leadCtrl.dispose();
    super.dispose();
  }

  Future<void> _runPrediction() async {
    final api = context.read<TransportProvider>().api;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final payload = <String, dynamic>{
        if (widget.series != null && widget.series!.isNotEmpty)
          'series': widget.series,
        if (widget.canonicalEventId != null)
          'canonical_event_id': widget.canonicalEventId,
        if (widget.manualEventId != null)
          'manual_event_id': widget.manualEventId,
        'depot': _depot,
        if (_startCtrl.text.trim().isNotEmpty)
          'start_date': _startCtrl.text.trim(),
        if (_endCtrl.text.trim().isNotEmpty) 'end_date': _endCtrl.text.trim(),
        'minutes': int.tryParse(_minutesCtrl.text.trim()) ?? 840,
        'duration': int.tryParse(_durationCtrl.text.trim()) ?? 90,
        'turnaround': int.tryParse(_turnaroundCtrl.text.trim()) ?? 10,
        'lead': int.tryParse(_leadCtrl.text.trim()) ?? 60,
      };
      final result = await api.fetchEventAnalysis(payload);
      if (!mounted) return;
      setState(() {
        _analysis = result;
        _loading = false;
        if (_startCtrl.text.trim().isEmpty &&
            result['target_start_date'] != null) {
          _startCtrl.text = '${result['target_start_date']}';
        }
        if (_endCtrl.text.trim().isEmpty && result['target_end_date'] != null) {
          _endCtrl.text = '${result['target_end_date']}';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _exportReport(String format) async {
    final api = context.read<TransportProvider>().api;
    setState(() => _exporting = true);
    try {
      final bytes = await api.downloadEventAnalysisReport(
        series: widget.series,
        canonicalEventId: widget.canonicalEventId,
        manualEventId: widget.manualEventId,
        depot: _depot,
        format: format,
        startDate: _startCtrl.text.trim().isEmpty
            ? null
            : _startCtrl.text.trim(),
        endDate: _endCtrl.text.trim().isEmpty ? null : _endCtrl.text.trim(),
        minutes: int.tryParse(_minutesCtrl.text.trim()) ?? 840,
        duration: int.tryParse(_durationCtrl.text.trim()) ?? 90,
        turnaround: int.tryParse(_turnaroundCtrl.text.trim()) ?? 10,
        lead: int.tryParse(_leadCtrl.text.trim()) ?? 60,
      );
      final safeName = widget.eventName
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      await FilePicker.saveFile(
        fileName:
            'event_analysis_${safeName.isEmpty ? 'event' : safeName}.$format',
        bytes: bytes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Exported ${format.toUpperCase()} report for ${widget.eventName}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final analysis = _analysis;
    final provenanceList = ((analysis?['provenance'] as List?) ?? [])
        .map((e) => '$e')
        .toList();
    final sufficient = analysis?['sufficient_data'] == true;
    final isScenario = analysis?['is_scenario_based'] == true;
    final disclaimer = analysis?['disclaimer'] as String?;

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Event Analysis & Forecast'),
        actions: [
          IconButton(
            tooltip: 'Export PDF',
            onPressed: (_exporting || analysis == null)
                ? null
                : () => _exportReport('pdf'),
            icon: const Icon(Icons.picture_as_pdf_rounded),
          ),
          IconButton(
            tooltip: 'Export Excel',
            onPressed: (_exporting || analysis == null)
                ? null
                : () => _exportReport('xlsx'),
            icon: const Icon(Icons.table_view_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                KsrtcLimitationBanner(
                  message:
                      (analysis?['ksrtc_unavailable_message'] as String?) ??
                      kLiveKsrtcUnavailableMessage,
                ),
                const SizedBox(height: 10),
                if (isScenario || disclaimer != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE65100).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFE65100).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.auto_awesome_outlined,
                          size: 18,
                          color: Color(0xFFE65100),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            disclaimer ?? kAiEstimatedDisclaimer,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFE65100),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                _buildOverviewCard(theme, analysis, provenanceList),
                const SizedBox(height: 12),
                _buildControlsCard(theme),
                if (_loading) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: theme.colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _runPrediction,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (analysis != null) ...[
                  const SizedBox(height: 12),
                  if (!sufficient)
                    _buildInsufficientDataCard(theme, analysis)
                  else ...[
                    _buildDemandComparisonCard(theme, analysis),
                    const SizedBox(height: 12),
                    _buildCapacityCard(theme, analysis),
                    _buildDepotBreakdownCard(theme, analysis),
                    const SizedBox(height: 12),
                    _buildTransferCard(theme, analysis),
                    const SizedBox(height: 12),
                    _buildSchedulesCard(theme, analysis),
                  ],
                  const SizedBox(height: 12),
                  _buildMonthlyContextCard(theme, analysis),
                  _buildHistoricalEvidenceCard(theme, analysis),
                  const SizedBox(height: 12),
                  _buildModelProvenanceCard(theme, analysis),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _exporting
                            ? null
                            : () => _exportReport('pdf'),
                        icon: const Icon(
                          Icons.picture_as_pdf_rounded,
                          size: 18,
                        ),
                        label: const Text('Export PDF'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _exporting
                            ? null
                            : () => _exportReport('xlsx'),
                        icon: const Icon(Icons.table_view_rounded, size: 18),
                        label: const Text('Export Excel'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewCard(
    ThemeData theme,
    Map<String, dynamic>? analysis,
    List<String> provenanceList,
  ) {
    final summary = widget.eventSummary ?? const <String, dynamic>{};
    final category =
        (analysis?['event_category'] ?? summary['event_type'] ?? 'Festival')
            .toString();
    final location =
        (analysis?['location_name'] ?? summary['location_name'] ?? 'Karnataka')
            .toString();
    final start =
        analysis?['target_start_date'] ?? summary['start_date'] ?? '—';
    final end = analysis?['target_end_date'] ?? summary['end_date'] ?? '—';
    final verification =
        (analysis?['verification_status'] ??
                summary['verification_status'] ??
                'Unconfirmed')
            .toString();
    final src =
        (analysis?['information_source'] ?? summary['information_source'] ?? '')
            .toString();
    final url = (analysis?['source_url'] ?? summary['source_url'] ?? '')
        .toString();
    final depots = ((summary['depots'] as List?) ?? [_depot])
        .map((e) => '$e')
        .toList();
    final routes = ((summary['routes'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.eventName,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _tag(theme, category, theme.colorScheme.primary),
                _tag(
                  theme,
                  verification,
                  analysis?['is_confirmed_date'] == true
                      ? const Color(0xFF1B5E20)
                      : const Color(0xFFE65100),
                ),
                if (analysis?['is_scenario_based'] == true)
                  _tag(theme, 'Scenario Estimate', const Color(0xFF6A1B9A)),
                for (final p in provenanceList) ProvenanceChip(provenance: p),
              ],
            ),
            const SizedBox(height: 10),
            _infoRow('Location', location),
            _infoRow('Target Window', '$start to $end'),
            _infoRow('Affected Depots', depots.join(', ')),
            if (routes.isNotEmpty)
              _infoRow('Affected Routes', routes.take(8).join(', ')),
            if ((analysis?['estimated_period_label'] ??
                        widget.estimatedPeriodLabel) !=
                    null &&
                '${analysis?['estimated_period_label'] ?? widget.estimatedPeriodLabel}'
                    .isNotEmpty)
              _infoRow(
                'Estimated Period',
                '${analysis?['estimated_period_label'] ?? widget.estimatedPeriodLabel}',
              ),
            if (src.isNotEmpty) _infoRow('Source', src),
            if (url.isNotEmpty) _infoRow('Source URL', url),
          ],
        ),
      ),
    );
  }

  Widget _buildControlsCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Forecast Scenario Parameters',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            FormColumns(
              children: [
                SizedBox(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    itemHeight: null,
                    initialValue: _depot,
                    decoration: const InputDecoration(labelText: 'Depot'),
                    items: const ['HRH', 'RMN']
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _depot = v);
                    },
                  ),
                ),
                SizedBox(
                  child: TextField(
                    controller: _startCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Start (YYYY-MM-DD)',
                    ),
                  ),
                ),
                SizedBox(
                  child: TextField(
                    controller: _endCtrl,
                    decoration: const InputDecoration(
                      labelText: 'End (YYYY-MM-DD)',
                    ),
                  ),
                ),
                SizedBox(
                  child: TextField(
                    controller: _minutesCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Open mins'),
                  ),
                ),
                SizedBox(
                  child: TextField(
                    controller: _durationCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Trip mins'),
                  ),
                ),
                SizedBox(
                  child: TextField(
                    controller: _turnaroundCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Turn mins'),
                  ),
                ),
                SizedBox(
                  child: TextField(
                    controller: _leadCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Lead mins'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _loading ? null : _runPrediction,
                  icon: const Icon(Icons.psychology_outlined, size: 18),
                  label: Text(
                    _loading ? 'Predicting...' : 'Generate Prediction',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final initial =
                        DateTime.tryParse(_startCtrl.text.trim()) ??
                        DateTime(2027, 1, 15);
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: initial.year < 2027
                          ? DateTime(2027, initial.month, initial.day)
                          : initial,
                      firstDate: DateTime(2027, 1, 1),
                      lastDate: DateTime(2030, 12, 31),
                    );
                    if (picked != null && mounted) {
                      final iso =
                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                      setState(() {
                        _startCtrl.text = iso;
                        _endCtrl.text = iso;
                      });
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 16),
                  label: const Text('Pick Hypothetical Date'),
                ),
                OutlinedButton.icon(
                  onPressed: (_exporting || _analysis == null)
                      ? null
                      : () => _exportReport('pdf'),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: (_exporting || _analysis == null)
                      ? null
                      : () => _exportReport('xlsx'),
                  icon: const Icon(Icons.table_view_rounded, size: 18),
                  label: const Text('Excel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInsufficientDataCard(
    ThemeData theme,
    Map<String, dynamic> analysis,
  ) {
    final msg =
        (analysis['message'] as String?) ?? kInsufficientEventDataMessage;
    final exp = (analysis['explanation'] as String?) ?? '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    msg,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (exp.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(exp, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDemandComparisonCard(
    ThemeData theme,
    Map<String, dynamic> analysis,
  ) {
    final normal = (analysis['normal_daily_demand'] as num?)?.toDouble() ?? 0;
    final event =
        (analysis['predicted_event_daily_demand'] as num?)?.toDouble() ?? 0;
    final cap =
        (analysis['existing_service_capacity'] as num?)?.toDouble() ?? 0;
    final addPax = (analysis['additional_expected_passengers'] as num?) ?? 0;
    final surgePct = analysis['demand_surge_pct'];
    final shakthi = analysis['predicted_shakthi_passengers'];
    final paid = analysis['predicted_non_shakthi_passengers'];
    final peakPeriod = (analysis['expected_peak_period'] as String?) ?? '—';
    final maxY = [normal, event, cap, 100.0].reduce((a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Normal vs Event-Day Demand Comparison',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _metricTile(theme, 'Normal / Day', '${normal.round()} pax'),
                _metricTile(theme, 'Event / Day', '${event.round()} pax'),
                _metricTile(theme, 'Additional Pax', '+$addPax'),
                _metricTile(
                  theme,
                  'Demand Surge',
                  surgePct != null ? '+$surgePct%' : '—',
                ),
                _metricTile(
                  theme,
                  'Shakthi (Free)',
                  shakthi != null ? '$shakthi' : '—',
                ),
                _metricTile(theme, 'Non-Shakthi', paid != null ? '$paid' : '—'),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: maxY * 1.18,
                  gridData: const FlGridData(
                    show: true,
                    drawVerticalLine: false,
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (value, meta) {
                          const labels = ['Normal', 'Event', 'Capacity'];
                          final idx = value.toInt();
                          if (idx < 0 || idx >= labels.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              labels[idx],
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    _bar(0, normal, const Color(0xFF455A64)),
                    _bar(1, event, theme.colorScheme.primary),
                    _bar(2, cap, const Color(0xFF00695C)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            _infoRow('Expected Peak Period', peakPeriod),
            if ((analysis['explanation'] as String?)?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${analysis['explanation']}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  BarChartGroupData _bar(int x, double y, Color color) => BarChartGroupData(
    x: x,
    barRods: [
      BarChartRodData(
        toY: y,
        color: color,
        width: 34,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
      ),
    ],
  );

  Widget _buildCapacityCard(ThemeData theme, Map<String, dynamic> analysis) {
    final availableBuses = analysis['available_buses'] ?? 0;
    final existing = analysis['existing_service_capacity'] ?? 0;
    final shortage = analysis['estimated_passenger_shortage'] ?? 0;
    final extraTrips = analysis['recommended_additional_trips'] ?? 0;
    final extraBuses = analysis['recommended_additional_buses'] ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Fleet Capacity & Bus Recommendations',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _metricTile(theme, 'Available Buses', '$availableBuses'),
                _metricTile(theme, 'Existing Capacity', '$existing pax'),
                _metricTile(theme, 'Est. Shortage', '$shortage pax'),
                _metricTile(theme, 'Extra Trips', '+$extraTrips'),
                _metricTile(theme, 'Extra Physical Buses', '+$extraBuses'),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Additional physical buses are computed separately from additional trips '
              'using trip duration, turnaround time, and vehicle reuse cycles.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDepotBreakdownCard(
    ThemeData theme,
    Map<String, dynamic> analysis,
  ) {
    final breakdown = analysis['depot_breakdown'] as Map?;
    if (breakdown == null || breakdown.isEmpty) return const SizedBox.shrink();
    final entries = breakdown.entries
        .where((e) => e.value is Map)
        .map((e) => (e.value as Map).cast<String, dynamic>())
        .toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Depot-Wise Prediction Breakdown (Harohalli vs Ramanagara)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                for (final d in entries)
                  Container(
                    constraints: const BoxConstraints(
                      minWidth: 250,
                      maxWidth: 440,
                    ),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${d['depot_name'] ?? d['depot']} Depot (${d['depot']})',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _infoRow(
                          'Normal / Day',
                          '${d['normal_daily_demand'] ?? '—'} pax',
                        ),
                        _infoRow(
                          'Event / Day',
                          '${d['predicted_event_daily_demand'] ?? '—'} pax',
                        ),
                        _infoRow(
                          'Demand Surge',
                          d['demand_surge_pct'] != null
                              ? '+${d['demand_surge_pct']}%'
                              : 'Baseline only',
                        ),
                        _infoRow(
                          'Available Buses',
                          '${d['available_buses'] ?? 0}',
                        ),
                        _infoRow(
                          'Capacity',
                          '${d['existing_service_capacity'] ?? 0} pax',
                        ),
                        _infoRow(
                          'Shortage',
                          '${d['estimated_passenger_shortage'] ?? 0} pax',
                        ),
                        _infoRow(
                          'Extra Trips / Buses',
                          '+${d['recommended_additional_trips'] ?? 0} / +${d['recommended_additional_buses'] ?? 0}',
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitTransferProposal() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _submittingProposal = true;
      _proposalError = null;
      _proposalResult = null;
    });
    try {
      final res = await provider.api.proposeEventTransfer({
        if (widget.series != null && widget.series!.isNotEmpty)
          'series': widget.series,
        if (widget.canonicalEventId != null)
          'canonical_event_id': widget.canonicalEventId,
        if (widget.manualEventId != null)
          'manual_event_id': widget.manualEventId,
        'depot': _depot,
        if (_startCtrl.text.trim().isNotEmpty)
          'start_date': _startCtrl.text.trim(),
        if (_endCtrl.text.trim().isNotEmpty) 'end_date': _endCtrl.text.trim(),
        'minutes': int.tryParse(_minutesCtrl.text.trim()) ?? 840,
        'duration': int.tryParse(_durationCtrl.text.trim()) ?? 90,
        'turnaround': int.tryParse(_turnaroundCtrl.text.trim()) ?? 10,
        'lead': int.tryParse(_leadCtrl.text.trim()) ?? 60,
      });
      await provider.refreshUnreadNotifications();
      if (!mounted) return;
      setState(() => _proposalResult = res);
      final created = (res['created_transfers'] as List?) ?? [];
      final msg = created.isNotEmpty
          ? 'Submitted ${created.length} transfer proposal(s) for manager approval.'
          : '${res['reason'] ?? 'No feasible transfer proposal could be generated.'}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _proposalError = e.toString());
    } finally {
      if (mounted) setState(() => _submittingProposal = false);
    }
  }

  Widget _buildTransferCard(ThemeData theme, Map<String, dynamic> analysis) {
    final provider = context.watch<TransportProvider>();
    final preview = analysis['inter_depot_transfers'] as Map?;
    final allocs = (preview?['allocations'] as List?) ?? [];
    final shortageAfter = preview?['shortage'] ?? 0;
    final extraBuses =
        (analysis['recommended_additional_buses'] as num?)?.toInt() ?? 0;
    final isScenario = analysis['is_scenario_based'] == true;
    final createdTransfers =
        (_proposalResult?['created_transfers'] as List?) ?? [];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Inter-Depot Transfer Optimization',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                ProvenanceChip(
                  provenance: isScenario ? 'ESTIMATED_DATA' : 'AI_PREDICTION',
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (allocs.isEmpty)
              Text(
                'No inter-depot transfer proposed in read-only preview. Remaining shortage: $shortageAfter buses.',
                style: theme.textTheme.bodySmall,
              )
            else
              for (final a in allocs)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    "${(a as Map)['source_depot_name']} → ${a['destination_depot_name']}: "
                    "${a['allocated_buses']} bus(es) (est. ${a['estimated_travel_mins']} min)",
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            const SizedBox(height: 6),
            Text(
              isScenario
                  ? 'Proposals from estimated event dates are labeled as AI-Estimated Scenarios (synthetic-trained forecast) and require manager approval before dispatch.'
                  : 'Proposals enter Pending Approval and notify concerned depot managers; buses are never auto-dispatched.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
            ),
            if (_proposalError != null) ...[
              const SizedBox(height: 8),
              Text(
                _proposalError!,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_proposalResult != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (createdTransfers.isNotEmpty) ...[
                      Text(
                        'Submitted ${createdTransfers.length} proposal(s) for approval:',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      for (final raw in createdTransfers)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '• ${(raw as Map)['transfer_code']}: ${raw['source_depot_name']} → ${raw['destination_label']} (${raw['buses_count']} buses, ${raw['lifecycle_status']})',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                    ] else
                      Text(
                        '${_proposalResult!['reason'] ?? 'No feasible transfer proposal generated.'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (provider.isManagerOrAdmin)
                  FilledButton.icon(
                    onPressed: (_submittingProposal || extraBuses <= 0)
                        ? null
                        : _submitTransferProposal,
                    icon: const Icon(Icons.send_rounded, size: 17),
                    label: Text(
                      _submittingProposal
                          ? 'Submitting...'
                          : (extraBuses > 0
                              ? 'Submit Transfer Proposal for Approval'
                              : 'No Extra Buses Needed'),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    SmoothSlideFadeRoute(page: const TransferApprovalScreen()),
                  ),
                  icon: const Icon(Icons.approval_rounded, size: 17),
                  label: const Text('Open Transfer Approvals'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSchedulesCard(ThemeData theme, Map<String, dynamic> analysis) {
    final recs = (analysis['schedule_recommendations'] as List?) ?? [];
    if (recs.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Schedule-Level Recommendations (${recs.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Schedule')),
                  DataColumn(label: Text('Route')),
                  DataColumn(label: Text('Service')),
                  DataColumn(label: Text('Base')),
                  DataColumn(label: Text('Event')),
                  DataColumn(label: Text('Cap')),
                  DataColumn(label: Text('Unserved')),
                  DataColumn(label: Text('+Trips')),
                  DataColumn(label: Text('+Buses')),
                ],
                rows: [
                  for (final r in recs.take(15))
                    DataRow(
                      cells: [
                        DataCell(Text('${(r as Map)['schedule'] ?? '—'}')),
                        DataCell(Text("${r['origin']} → ${r['destination']}")),
                        DataCell(Text('${r['service'] ?? '—'}')),
                        DataCell(Text('${r['baseline_demand'] ?? 0}')),
                        DataCell(Text('${r['scenario_demand'] ?? 0}')),
                        DataCell(Text('${r['capacity'] ?? 0}')),
                        DataCell(Text('${r['unserved'] ?? 0}')),
                        DataCell(Text('+${r['additional_trips'] ?? 0}')),
                        DataCell(Text('+${r['additional_buses'] ?? 0}')),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthlyContextCard(
    ThemeData theme,
    Map<String, dynamic> analysis,
  ) {
    final rows = (analysis['monthly_historical_context'] as List?) ?? [];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Monthly Historical Demand Context',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const ProvenanceChip(provenance: 'HISTORICAL_DATA'),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Source: Official depot monthly workbooks (kept separate from synthetic daily schedules to avoid double counting).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            for (final r in rows.take(8))
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  "${(r as Map)['depot']} · ${r['month_name']} ${r['year']}: "
                  "${r['total_passengers']} pax (Shakthi: ${r['shakthi_passengers']}, "
                  "Paid: ${r['non_shakthi_passengers']})",
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoricalEvidenceCard(
    ThemeData theme,
    Map<String, dynamic> analysis,
  ) {
    final evidence = (analysis['historical_evidence'] as List?) ?? [];
    final estDates =
        ((analysis['estimation'] as Map?)?['historical_dates'] as List?) ?? [];
    if (evidence.isEmpty && estDates.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Historical Event Evidence (2_Event_Master)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            for (final ev in evidence)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  "${(ev as Map)['start']}–${ev['end']} (${ev['source']}): "
                  "Before ${ev['before']?.round() ?? '—'} · Event ${ev['event_daily']?.round() ?? '—'} · "
                  "After ${ev['after']?.round() ?? '—'} · Ops ${(ev['operations'] as List?)?.length ?? 0}",
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (evidence.isEmpty)
              for (final d in estDates)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('• $d', style: theme.textTheme.bodySmall),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelProvenanceCard(
    ThemeData theme,
    Map<String, dynamic> analysis,
  ) {
    final disclosures = (analysis['disclosures'] as List?) ?? [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Model Information, Uncertainty & Limitations',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            _infoRow(
              'Selected Model',
              '${analysis['model_selected'] ?? analysis['counterfactual_model'] ?? '—'}',
            ),
            _infoRow('Model Version', '${analysis['model_version'] ?? '—'}'),
            _infoRow(
              'Dataset Version',
              '${analysis['dataset_version'] ?? '—'}',
            ),
            _infoRow(
              'Prediction Timestamp',
              '${analysis['prediction_timestamp'] ?? '—'}',
            ),
            if (analysis['prediction_uncertainty'] != null)
              _infoRow('Uncertainty', '${analysis['prediction_uncertainty']}'),
            for (final d in disclosures)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $d', style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tag(ThemeData theme, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 132,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );

  Widget _metricTile(ThemeData theme, String label, String value) => Container(
    constraints: const BoxConstraints(minWidth: 128),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}
