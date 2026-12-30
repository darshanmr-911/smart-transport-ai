import '../core/widgets/responsive.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'daily_screen.dart';

class DatasetImportScreen extends StatefulWidget {
  const DatasetImportScreen({super.key});

  @override
  State<DatasetImportScreen> createState() => _DatasetImportScreenState();
}

class _DatasetImportScreenState extends State<DatasetImportScreen> {
  Map<String, dynamic>? _provenance;
  Map<String, dynamic>? _importLogs;
  Map<String, dynamic>? _lastImportResult;
  bool _isLoading = true;
  bool _isImporting = false;
  bool _dryRun = true;
  String _sheet = '';
  String? _error;

  final _fileNameCtrl = TextEditingController(text: 'monthly.csv');
  final _csvCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  @override
  void dispose() {
    _fileNameCtrl.dispose();
    _csvCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final prov = await provider.api.fetchDatasetProvenance();
      Map<String, dynamic>? logs;
      if (provider.isSuperAdmin) {
        logs = await provider.api.fetchDatasetImportLogs();
      }
      if (!mounted) return;
      setState(() {
        _provenance = prov;
        _importLogs = logs;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickMonthly() async {
    final api = context.read<TransportProvider>().api;
    setState(() => _isImporting = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'xlsx'],
      );
      if (files.isEmpty) return;
      final file = files.single;
      final result = await api.uploadDataset(
        file.name,
        await file.readAsBytes(),
        daily: false,
        dryRun: _dryRun,
        sheet: _sheet,
      );
      if (!mounted) return;
      setState(() => _lastImportResult = result);
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _submitImport() async {
    setState(() => _isImporting = true);
    try {
      final res = await context.read<TransportProvider>().api.importCsvDataset(
        csvContent: _csvCtrl.text,
        fileName: _fileNameCtrl.text.trim(),
        dryRun: _dryRun,
        skipDuplicates: true,
      );
      if (!mounted) return;
      setState(() => _lastImportResult = res);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${_dryRun ? 'Dry-run validation' : 'Dataset import'} succeeded: '
            '${res['rows_imported']} valid row(s), ${res['missing_values_cleaned']} cleaned cell(s).',
          ),
        ),
      );
      if (!_dryRun) {
        await _loadData();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Import error: $e')));
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final counts =
        (_provenance?['database_provenance_counts'] as Map<String, dynamic>?) ??
        {};
    final workbooks = (_provenance?['workbooks'] as List<dynamic>?) ?? [];
    final annualImports =
        (_provenance?['annual_calendar_imports'] as List<dynamic>?) ?? [];
    final imports = (_importLogs?['imports'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Dataset Import & Provenance Audit'),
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
            onPressed: _isLoading ? null : _loadData,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: _isLoading && _provenance == null
                ? const BusLoadingWidget(
                    message: 'Auditing Excel workbooks & data provenance...',
                  )
                : _error != null && _provenance == null
                ? Center(child: Text('Error: $_error'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          title: const Text('Daily demand · Synthetic'),
                          subtitle: const Text(
                            'Workbook, training, forecasts and event calendar',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const DailyScreen(),
                            ),
                          ),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Verified Data Provenance (Actual Historical vs Synthetic Demonstration)',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    StatusBadge(
                                      label:
                                          'Actual Route Rows: ${AppFormatters.number(counts['actual_historical_rows'] as num?)}',
                                    ),
                                    StatusBadge(
                                      label:
                                          'Synthetic Reconciled Rows: ${AppFormatters.number(counts['synthetic_dataset_rows'] as num?)}',
                                    ),
                                    StatusBadge(
                                      label:
                                          'Operational Total: ${AppFormatters.number(counts['total_operational_rows'] as num?)}',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                ...workbooks.map((raw) {
                                  final wb = raw as Map<String, dynamic>;
                                  final actualM =
                                      (wb['actual_months'] as List?) ?? [];
                                  final synthM =
                                      (wb['synthetic_months'] as List?) ?? [];
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Text(
                                      '• ${wb['file_name']} (${wb['sheet_count']} sheets, read-only untouched): '
                                      'Actual Route Sheets = ${actualM.join(', ')} | '
                                      'Official-Table-Reconciled Synthetic Months = ${synthM.length} months.',
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),
                        if (provider.isSuperAdmin) ...[
                          const SizedBox(height: 16),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Reusable CSV / Excel Dataset Importer (Auto-Cleans Headers, Dates, Missing & Duplicates)',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _fileNameCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Dataset Batch Filename',
                                      isDense: true,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _csvCtrl,
                                    maxLines: 6,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText: 'CSV Records (supports flexible headers & varied date formats)',
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      FilterChip(
                                        label: Text(
                                          'Dry-Run Validation Only',
                                          style: AppTheme.chipLabelStyle(
                                            Theme.of(context),
                                            selected: _dryRun,
                                          ),
                                        ),
                                        selected: _dryRun,
                                        color: WidgetStatePropertyAll(
                                          AppTheme.chipBackground(
                                            Theme.of(context),
                                            selected: _dryRun,
                                          ),
                                        ),
                                        checkmarkColor: Colors.white,
                                        side: AppTheme.chipBorder(
                                          Theme.of(context),
                                          selected: _dryRun,
                                        ),
                                        onSelected: (v) =>
                                            setState(() => _dryRun = v),
                                      ),
                                      SizedBox(
                                        width: 210,
                                        child: TextField(
                                          decoration: const InputDecoration(
                                            labelText: 'Excel sheet (optional)',
                                          ),
                                          onChanged: (v) => _sheet = v.trim(),
                                        ),
                                      ),
                                      OutlinedButton(
                                        onPressed: _isImporting
                                            ? null
                                            : _pickMonthly,
                                        child: Text(
                                          _dryRun
                                              ? 'Validate CSV / XLSX'
                                              : 'Import CSV / XLSX',
                                        ),
                                      ),
                                      FilledButton.icon(
                                        onPressed: _isImporting
                                            ? null
                                            : _submitImport,
                                        icon: const Icon(
                                          Icons.upload_file_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          _isImporting
                                              ? 'Processing...'
                                              : (_dryRun
                                                    ? 'Validate Dataset'
                                                    : 'Import into Database'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_lastImportResult != null) ...[
                                    const Divider(height: 20),
                                    Text(
                                      'Result (${_lastImportResult!['file_name']}): '
                                      'Read=${_lastImportResult!['total_rows_read']} | '
                                      'Valid/Imported=${_lastImportResult!['rows_imported']} '
                                      '(Actual=${_lastImportResult!['actual_rows_count']}, Synthetic=${_lastImportResult!['synthetic_rows_count']}) | '
                                      'Duplicates Skipped=${_lastImportResult!['duplicate_rows_skipped']} | '
                                      'Invalid Rejected=${_lastImportResult!['invalid_rows_rejected']} | '
                                      'Missing Values Cleaned=${_lastImportResult!['missing_values_cleaned']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (annualImports.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Annual Calendar Import & Data Audit (${annualImports.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...annualImports.map((raw) {
                            final imp = raw as Map<String, dynamic>;
                            final discs = (imp['discrepancies'] as List?) ?? [];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${imp['file_name'] ?? 'Annual Calendar Workbook'}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Unique events: ${imp['unique_events_count']} · '
                                      'Extracted occurrences: ${imp['extracted_events_count']} · '
                                      'Monthly entries: ${imp['monthly_entries_count']} · '
                                      'Imported: ${'${imp['imported_at'] ?? ''}'.replaceFirst('T', ' ').substring(0, ('${imp['imported_at'] ?? ''}'.length).clamp(0, 16))}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    if (discs.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      for (final d in discs)
                                        if (d is Map)
                                          Container(
                                            width: double.infinity,
                                            margin: const EdgeInsets.only(
                                              top: 4,
                                            ),
                                            padding: const EdgeInsets.all(9),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerHighest
                                                  .withValues(alpha: 0.45),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: Theme.of(context)
                                                    .dividerColor,
                                              ),
                                            ),
                                            child: Text(
                                              'Discrepancy · ${d['worksheet']} Row ${d['row_number']}: '
                                              'original value "${d['raw_value']}" preserved verbatim; '
                                              'validated section ${d['validated_year_month'] ?? '—'}.',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                        if (imports.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Dataset Import Audit History (${imports.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...imports.map((raw) {
                            final lg = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text(
                                  '${lg['file_name']} (${lg['file_format']})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'Imported: ${lg['rows_imported']}/${lg['total_rows_read']} · '
                                  'Actual: ${lg['actual_rows_count']} · Synthetic: ${lg['synthetic_rows_count']} · '
                                  'Cleaned: ${lg['missing_values_cleaned']} · By: ${lg['imported_by']}',
                                ),
                                trailing: StatusBadge(
                                  label: '${lg['status']}',
                                  compact: true,
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
