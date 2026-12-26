import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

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
  bool _skipDuplicates = true;
  String? _error;

  final _fileNameCtrl = TextEditingController(
    text: 'kanakapura_nov2026_batch.csv',
  );
  final _csvCtrl = TextEditingController(
    text:
        'Depot,Travel Date,SCCH_NO,From,To,Service_Type,Shakthi,Non_Shakthi,Total,Data_Type\n'
        'Kanakapura,2026-11-01,KKP-101,Kanakapura,Mysuru,Express,1450,820,2270,Actual\n'
        'Kanakapura,15/11/2026,KKP-102,Kanakapura,Harohalli,Ordinary,980,,1520,Synthetic',
  );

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
      if (provider.isManagerOrAdmin) {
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

  Future<void> _submitImport() async {
    setState(() => _isImporting = true);
    try {
      final res = await context.read<TransportProvider>().api.importCsvDataset(
        csvContent: _csvCtrl.text,
        fileName: _fileNameCtrl.text.trim(),
        dryRun: _dryRun,
        skipDuplicates: _skipDuplicates,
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
    final imports = (_importLogs?['imports'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dataset Import & Provenance Audit'),
        actions: [
          IconButton(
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
                        if (provider.isManagerOrAdmin) ...[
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
                                        label: const Text(
                                          'Dry-Run Validation Only',
                                        ),
                                        selected: _dryRun,
                                        onSelected: (v) =>
                                            setState(() => _dryRun = v),
                                      ),
                                      FilterChip(
                                        label: const Text(
                                          'Skip Existing Duplicates',
                                        ),
                                        selected: _skipDuplicates,
                                        onSelected: (v) =>
                                            setState(() => _skipDuplicates = v),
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
