import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/provenance_banner.dart';
import '../providers/transport_provider.dart';
import 'event_analysis_detail_screen.dart';

class UpcomingEventsScreen extends StatefulWidget {
  const UpcomingEventsScreen({super.key});

  @override
  State<UpcomingEventsScreen> createState() => _UpcomingEventsScreenState();
}

class _UpcomingEventsScreenState extends State<UpcomingEventsScreen> {
  final _searchCtrl = TextEditingController();
  final _routeCtrl = TextEditingController();

  Map<String, dynamic>? _calendar;
  bool _loading = false;
  bool _refreshingFeed = false;
  bool _showFilters = false;
  bool _showArchived = false;
  String? _error;

  String _search = '';
  String _chronoStatus = 'All';
  int? _planningYear;
  int? _historicalYear;
  int? _month;
  DateTimeRange? _dateRange;
  String _category = 'All';
  String _depot = 'All';
  String _route = '';
  String _verification = 'All';
  String _sortBy = 'date';

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void initState() {
    super.initState();
    _loadCalendar();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _routeCtrl.dispose();
    super.dispose();
  }

  Map<String, String> _buildQueryParams() {
    return <String, String>{
      if (_search.trim().isNotEmpty) 'search': _search.trim(),
      if (_chronoStatus != 'All') 'status': _chronoStatus,
      if (_planningYear != null) 'year': '$_planningYear',
      if (_historicalYear != null) 'historical_year': '$_historicalYear',
      if (_month != null) 'month': '$_month',
      if (_dateRange != null) ...{
        'start_date': _isoDate(_dateRange!.start),
        'end_date': _isoDate(_dateRange!.end),
      },
      if (_category != 'All') 'category': _category,
      if (_depot != 'All') 'depot': _depot,
      if (_route.trim().isNotEmpty) 'route': _route.trim(),
      if (_verification != 'All') 'verification': _verification,
      'sort': _sortBy,
    };
  }

  String _isoDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  Future<void> _loadCalendar({bool preserveErrors = false}) async {
    final api = context.read<TransportProvider>().api;
    setState(() {
      _loading = true;
      if (!preserveErrors) _error = null;
    });
    try {
      final data = await api.fetchEventIntelligenceCalendar(_buildQueryParams());
      if (!mounted) return;
      setState(() {
        _calendar = data;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _manualRefresh() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _refreshingFeed = true;
      _error = null;
    });
    try {
      if (provider.isManagerOrAdmin) {
        final res = await provider.api.refreshEventIntelligenceFeed();
        if (mounted && (res['message'] as String?)?.isNotEmpty == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${res['message']}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Feed refresh warning: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _refreshingFeed = false);
      }
    }
    await _loadCalendar(preserveErrors: _error != null);
  }

  void _openAnalysis(Map<String, dynamic> item) {
    final depots = ((item['depots'] as List?) ?? ['HRH'])
        .map((e) => '$e')
        .toList();
    final initialDepot = (_depot == 'HRH' || _depot == 'RMN')
        ? _depot
        : (depots.isNotEmpty ? depots.first : 'HRH');
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EventAnalysisDetailScreen(
          series: item['record_kind'] == 'manual'
              ? null
              : (item['series'] as String?),
          manualEventId: item['record_kind'] == 'manual'
              ? (item['id'] as num?)?.toInt()
              : null,
          eventName: '${item['name'] ?? 'Event'}',
          initialDepot: initialDepot,
          initialStartDate:
              (item['start_date'] ?? item['estimated_start']) as String?,
          initialEndDate:
              (item['end_date'] ?? item['estimated_end']) as String?,
          eventSummary: item,
        ),
      ),
    );
  }

  Future<void> _openVerifyWorkbookDialog(
    Map<String, dynamic> item,
    int year,
  ) async {
    final api = context.read<TransportProvider>().api;
    final latest = item['latest_review'] as Map?;
    final formKey = GlobalKey<FormState>();
    String verification = latest?['verification'] as String? ?? 'Confirmed';
    final startCtrl = TextEditingController(
      text: (latest?['start'] ?? item['start_date'] ?? '$year-01-15').toString(),
    );
    final endCtrl = TextEditingController(
      text: (latest?['end'] ?? item['end_date'] ?? '$year-01-15').toString(),
    );
    final sourceCtrl = TextEditingController(
      text: (latest?['source'] ?? item['information_source'] ?? '').toString(),
    );
    final urlCtrl = TextEditingController(
      text: (latest?['url'] ?? item['source_url'] ?? '').toString(),
    );
    String? submitError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Verify $year Date · ${item['name']}'),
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
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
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
                          'series': item['series'],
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
                        if (mounted) await _loadCalendar();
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

  Future<void> _openManualEventDialog({Map<String, dynamic>? existing}) async {
    final api = context.read<TransportProvider>().api;
    final isEdit = existing != null;
    final formKey = GlobalKey<FormState>();

    final nameCtrl = TextEditingController(
      text: (existing?['name'] ?? '').toString(),
    );
    final categoryCtrl = TextEditingController(
      text: (existing?['event_type'] ?? 'Festival').toString(),
    );
    final locationCtrl = TextEditingController(
      text: (existing?['location_name'] ?? '').toString(),
    );
    final districtCtrl = TextEditingController(
      text: (existing?['district'] ?? '').toString(),
    );
    final startCtrl = TextEditingController(
      text: (existing?['start_date'] ?? '').toString(),
    );
    final endCtrl = TextEditingController(
      text: (existing?['end_date'] ?? '').toString(),
    );
    final routesCtrl = TextEditingController(
      text: ((existing?['routes'] as List?) ?? []).join(', '),
    );
    final attendanceCtrl = TextEditingController(
      text: existing?['estimated_attendance']?.toString() ?? '',
    );
    final sourceCtrl = TextEditingController(
      text: (existing?['information_source'] ?? '').toString(),
    );
    final urlCtrl = TextEditingController(
      text: (existing?['source_url'] ?? '').toString(),
    );
    String verification =
        (existing?['verification_status'] ?? 'UNCONFIRMED').toString().toUpperCase();
    if (!const ['UNCONFIRMED', 'TENTATIVE', 'CONFIRMED', 'CANCELLED']
        .contains(verification)) {
      verification = 'UNCONFIRMED';
    }
    final selectedDepots = <String>{
      for (final d in ((existing?['depots'] as List?) ?? ['RMN', 'HRH']))
        '$d'.toUpperCase(),
    };
    String? submitError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(isEdit ? 'Edit Manual Event' : 'Add Manual Event'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Event Name *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: categoryCtrl,
                    decoration: const InputDecoration(labelText: 'Category'),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: locationCtrl,
                    decoration: const InputDecoration(labelText: 'Location *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: districtCtrl,
                    decoration: const InputDecoration(labelText: 'District'),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: startCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Start Date (YYYY-MM-DD)',
                    ),
                    validator: (v) {
                      final txt = (v ?? '').trim();
                      if (txt.isEmpty && verification == 'CONFIRMED') {
                        return 'Required for CONFIRMED';
                      }
                      if (txt.isNotEmpty &&
                          (DateTime.tryParse(txt) == null || txt.length != 10)) {
                        return 'Use YYYY-MM-DD';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: endCtrl,
                    decoration: const InputDecoration(
                      labelText: 'End Date (YYYY-MM-DD)',
                    ),
                    validator: (v) {
                      final txt = (v ?? '').trim();
                      if (txt.isNotEmpty &&
                          (DateTime.tryParse(txt) == null || txt.length != 10)) {
                        return 'Use YYYY-MM-DD';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Affected Depots *',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final code in const ['RMN', 'HRH'])
                        FilterChip(
                          label: Text(code),
                          selected: selectedDepots.contains(code),
                          onSelected: (sel) => setModalState(() {
                            if (sel) {
                              selectedDepots.add(code);
                            } else if (selectedDepots.length > 1) {
                              selectedDepots.remove(code);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: routesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Routes (comma separated)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: attendanceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Estimated Attendance (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: verification,
                    decoration: const InputDecoration(
                      labelText: 'Verification Status',
                    ),
                    items: const [
                      'UNCONFIRMED',
                      'TENTATIVE',
                      'CONFIRMED',
                      'CANCELLED',
                    ]
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => verification = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: sourceCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Verification Source',
                    ),
                    validator: (v) {
                      if (verification == 'CONFIRMED' &&
                          (v == null || v.trim().isEmpty)) {
                        return 'Source required for CONFIRMED';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Source URL (https://...)',
                    ),
                    validator: (v) {
                      final txt = (v ?? '').trim();
                      if (verification == 'CONFIRMED' && txt.isEmpty) {
                        return 'URL required for CONFIRMED';
                      }
                      if (txt.isNotEmpty) {
                        final uri = Uri.tryParse(txt);
                        if (uri == null ||
                            (uri.scheme != 'http' && uri.scheme != 'https') ||
                            uri.host.isEmpty) {
                          return 'Enter valid http/https URL';
                        }
                      }
                      return null;
                    },
                  ),
                  if (submitError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      submitError!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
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
                      final payload = <String, dynamic>{
                        'name': nameCtrl.text.trim(),
                        'event_type': categoryCtrl.text.trim().isEmpty
                            ? 'Festival'
                            : categoryCtrl.text.trim(),
                        'location_name': locationCtrl.text.trim(),
                        'district': districtCtrl.text.trim(),
                        'start_date': startCtrl.text.trim().isEmpty
                            ? null
                            : startCtrl.text.trim(),
                        'end_date': endCtrl.text.trim().isEmpty
                            ? (startCtrl.text.trim().isEmpty
                                ? null
                                : startCtrl.text.trim())
                            : endCtrl.text.trim(),
                        'depots': selectedDepots.toList(),
                        'routes': routesCtrl.text
                            .split(',')
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .toList(),
                        'estimated_attendance':
                            attendanceCtrl.text.trim().isEmpty
                                ? null
                                : int.tryParse(attendanceCtrl.text.trim()),
                        'verification_status': verification,
                        'information_source': sourceCtrl.text.trim(),
                        'source_url': urlCtrl.text.trim(),
                      };
                      try {
                        if (isEdit) {
                          final id = (existing['id'] as num).toInt();
                          await api.updateManualCalendarEvent(id, payload);
                        } else {
                          await api.createManualCalendarEvent(payload);
                        }
                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                        if (mounted) await _loadCalendar();
                      } catch (e) {
                        setModalState(() {
                          saving = false;
                          submitError = e.toString();
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : (isEdit ? 'Save' : 'Create')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    categoryCtrl.dispose();
    locationCtrl.dispose();
    districtCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    routesCtrl.dispose();
    attendanceCtrl.dispose();
    sourceCtrl.dispose();
    urlCtrl.dispose();
  }

  Future<void> _toggleArchive(Map<String, dynamic> item, bool archive) async {
    final api = context.read<TransportProvider>().api;
    final id = (item['id'] as num).toInt();
    try {
      await api.updateManualCalendarEvent(id, {'is_archived': archive});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            archive
                ? 'Archived "${item['name']}".'
                : 'Restored "${item['name']}".',
          ),
        ),
      );
      await _loadCalendar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    }
  }

  Future<void> _confirmDeleteManual(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Manual Event?'),
        content: Text(
          'Permanently delete "${item['name']}"? Historical workbook records are never deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final api = context.read<TransportProvider>().api;
    try {
      await api.deleteManualCalendarEvent(
        (item['id'] as num).toInt(),
        confirm: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${item['name']}".')),
      );
      await _loadCalendar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final theme = Theme.of(context);
    final cal = _calendar;
    final conn = (cal?['connection_status'] as Map?) ?? const {};
    final confirmed = ((cal?['confirmed_upcoming'] as List?) ?? [])
        .cast<Map<String, dynamic>>();
    final estimated = ((cal?['ai_estimated'] as List?) ?? [])
        .cast<Map<String, dynamic>>();
    final historical = ((cal?['historical'] as List?) ?? [])
        .cast<Map<String, dynamic>>();
    final archived = ((cal?['archived_manual'] as List?) ?? [])
        .cast<Map<String, dynamic>>();
    final filtersMeta = (cal?['available_filters'] as Map?) ?? const {};
    final categories = <String>[
      'All',
      for (final c in ((filtersMeta['categories'] as List?) ?? [])) '$c',
    ];
    final histYears = ((filtersMeta['historical_years'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toList();
    final planYears = ((filtersMeta['planning_years'] as List?) ?? [2027])
        .map((e) => (e as num).toInt())
        .toList();
    final targetYear = (cal?['target_year'] as num?)?.toInt() ?? 2027;

    final connState = _refreshingFeed || _loading
        ? 'UPDATING'
        : (_error != null && cal == null
            ? 'DISCONNECTED'
            : '${conn['connection_status'] ?? 'DATA_UNAVAILABLE'}');

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Upcoming Events'),
          actions: [
            IconButton(
              tooltip: 'Filters',
              onPressed: () => setState(() => _showFilters = !_showFilters),
              icon: Icon(
                _showFilters ? Icons.filter_alt_off_rounded : Icons.filter_alt_rounded,
              ),
            ),
            IconButton(
              tooltip: 'Refresh events',
              onPressed: (_loading || _refreshingFeed) ? null : _manualRefresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Confirmed Upcoming (${confirmed.length})'),
              Tab(text: 'AI-Estimated $targetYear (${estimated.length})'),
              Tab(text: 'Historical (2025–2026) (${historical.length})'),
            ],
          ),
        ),
        floatingActionButton: provider.isManagerOrAdmin
            ? FloatingActionButton.extended(
                onPressed: () => _openManualEventDialog(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Event'),
              )
            : null,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1020),
              child: NestedScrollView(
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ConnectionStatusStrip(
                            connectionState: connState,
                            dashboardRefreshedAt:
                                cal?['dashboard_refreshed_at'] as String?,
                            sourceObservationPeriod:
                                cal?['source_observation_period'] as String?,
                            staleWarning: conn['stale_warning'] == true,
                            detailMessage: _error ?? (conn['message'] as String?),
                            onRefresh: _manualRefresh,
                          ),
                          const SizedBox(height: 8),
                          KsrtcLimitationBanner(
                            message:
                                (cal?['ksrtc_unavailable_message'] as String?) ??
                                    kLiveKsrtcUnavailableMessage,
                          ),
                          const SizedBox(height: 8),
                          _buildSearchAndQuickFilters(
                            theme,
                            categories,
                            histYears,
                            planYears,
                          ),
                          if (_error != null && cal != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'Showing last loaded records. Error: $_error',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: theme.colorScheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (_loading && cal != null)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: LinearProgressIndicator(),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                body: cal == null && _loading
                    ? const Center(child: CircularProgressIndicator())
                    : cal == null && _error != null
                        ? Center(
                            child: TextButton.icon(
                              onPressed: _loadCalendar,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Could not load events. Retry'),
                            ),
                          )
                        : TabBarView(
                            children: [
                              _buildConfirmedTab(
                                theme,
                                provider,
                                confirmed,
                                cal?['empty_confirmed_message'] as String? ??
                                    kEmptyConfirmedEventsMessage,
                                targetYear,
                              ),
                              _buildEstimatedTab(
                                theme,
                                provider,
                                estimated,
                                archived,
                                targetYear,
                              ),
                              _buildHistoricalTab(
                                theme,
                                historical,
                                histYears,
                              ),
                            ],
                          ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchAndQuickFilters(
    ThemeData theme,
    List<String> categories,
    List<int> histYears,
    List<int> planYears,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  labelText: 'Search events, locations, or depots',
                  suffixIcon: _search.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _search = '');
                            _loadCalendar();
                          },
                        )
                      : null,
                ),
                onSubmitted: (v) {
                  setState(() => _search = v.trim());
                  _loadCalendar();
                },
                onChanged: (v) => setState(() => _search = v.trim()),
              ),
            ),
            for (final st in const ['All', 'Upcoming', 'Ongoing', 'Past'])
              ChoiceChip(
                label: Text(st),
                selected: _chronoStatus == st,
                onSelected: (_) {
                  setState(() => _chronoStatus = st);
                  _loadCalendar();
                },
              ),
            OutlinedButton.icon(
              onPressed: () {
                setState(() => _sortBy = _sortBy == 'date' ? 'demand' : 'date');
                _loadCalendar();
              },
              icon: const Icon(Icons.sort_rounded, size: 16),
              label: Text(_sortBy == 'date' ? 'Sort: Date' : 'Sort: Demand'),
            ),
          ],
        ),
        if (_showFilters) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<int?>(
                    initialValue: _planningYear,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Plan Year'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Default')),
                      for (final y in planYears)
                        DropdownMenuItem(value: y, child: Text('$y')),
                    ],
                    onChanged: (v) {
                      setState(() => _planningYear = v);
                      _loadCalendar();
                    },
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: DropdownButtonFormField<int?>(
                    initialValue: _month,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Month'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('All')),
                      for (var i = 0; i < 12; i++)
                        DropdownMenuItem(value: i + 1, child: Text(_months[i])),
                    ],
                    onChanged: (v) {
                      setState(() => _month = v);
                      _loadCalendar();
                    },
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: categories.contains(_category) ? _category : 'All',
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _category = v);
                        _loadCalendar();
                      }
                    },
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: DropdownButtonFormField<String>(
                    initialValue: _depot,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Depot'),
                    items: const ['All', 'RMN', 'HRH']
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _depot = v);
                        _loadCalendar();
                      }
                    },
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    initialValue: _verification,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Verification'),
                    items: const [
                      'All',
                      'CONFIRMED',
                      'AI-Estimated',
                      'Awaiting Announcement',
                      'UNCONFIRMED',
                      'TENTATIVE',
                    ]
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _verification = v);
                        _loadCalendar();
                      }
                    },
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: _routeCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Route filter',
                    ),
                    onSubmitted: (v) {
                      setState(() => _route = v.trim());
                      _loadCalendar();
                    },
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2024, 1, 1),
                      lastDate: DateTime(2030, 12, 31),
                      initialDateRange: _dateRange,
                    );
                    if (picked != null) {
                      setState(() => _dateRange = picked);
                      await _loadCalendar();
                    }
                  },
                  icon: const Icon(Icons.date_range_rounded, size: 16),
                  label: Text(
                    _dateRange == null
                        ? 'Date Range'
                        : '${_isoDate(_dateRange!.start)}–${_isoDate(_dateRange!.end)}',
                  ),
                ),
                if (_dateRange != null)
                  TextButton(
                    onPressed: () {
                      setState(() => _dateRange = null);
                      _loadCalendar();
                    },
                    child: const Text('Clear dates'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildConfirmedTab(
    ThemeData theme,
    TransportProvider provider,
    List<Map<String, dynamic>> items,
    String emptyMessage,
    int targetYear,
  ) {
    if (items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.event_available_outlined,
                size: 42,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 10),
              Text(
                emptyMessage,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (ctx, idx) => _eventCard(
        theme,
        provider,
        items[idx],
        isConfirmedTab: true,
        targetYear: targetYear,
      ),
    );
  }

  Widget _buildEstimatedTab(
    ThemeData theme,
    TransportProvider provider,
    List<Map<String, dynamic>> items,
    List<Map<String, dynamic>> archived,
    int targetYear,
  ) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final item in items)
          _eventCard(
            theme,
            provider,
            item,
            isEstimatedTab: true,
            targetYear: targetYear,
          ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text('No AI-estimated events match your current filters.'),
            ),
          ),
        if (archived.isNotEmpty && provider.isManagerOrAdmin) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => setState(() => _showArchived = !_showArchived),
            icon: Icon(
              _showArchived ? Icons.expand_less : Icons.archive_outlined,
            ),
            label: Text('Archived Manual Events (${archived.length})'),
          ),
          if (_showArchived)
            for (final a in archived)
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  title: Text('${a['name']}'),
                  subtitle: Text(
                    '${a['location_name']} · ${a['start_date'] ?? 'No date'}',
                  ),
                  trailing: TextButton.icon(
                    onPressed: () => _toggleArchive(a, false),
                    icon: const Icon(Icons.restore_rounded, size: 16),
                    label: const Text('Restore'),
                  ),
                ),
              ),
        ],
      ],
    );
  }

  Widget _buildHistoricalTab(
    ThemeData theme,
    List<Map<String, dynamic>> items,
    List<int> histYears,
  ) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Historical Year:',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            ChoiceChip(
              label: const Text('All Years'),
              selected: _historicalYear == null,
              onSelected: (_) {
                setState(() => _historicalYear = null);
                _loadCalendar();
              },
            ),
            for (final y in histYears)
              ChoiceChip(
                label: Text('$y'),
                selected: _historicalYear == y,
                onSelected: (_) {
                  setState(() => _historicalYear = y);
                  _loadCalendar();
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (final item in items)
          _historicalCard(theme, item),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text('No historical event records match your filters.'),
            ),
          ),
      ],
    );
  }

  Widget _eventCard(
    ThemeData theme,
    TransportProvider provider,
    Map<String, dynamic> item, {
    bool isConfirmedTab = false,
    bool isEstimatedTab = false,
    required int targetYear,
  }) {
    final isManual = item['record_kind'] == 'manual';
    final estStatus = '${item['estimation_status'] ?? item['verification_status'] ?? ''}';
    final isAwaiting = estStatus == 'Awaiting Announcement';
    final depots = ((item['depots'] as List?) ?? []).join(', ');
    final routes = ((item['routes'] as List?) ?? []).join(', ');
    final histDates = ((item['historical_dates'] as List?) ?? []).cast<String>();
    final start = item['start_date'] ?? item['estimated_start'];
    final end = item['end_date'] ?? item['estimated_end'];
    final daysRem = item['days_remaining'];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isEstimatedTab)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE65100).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  kAiEstimatedDisclaimer,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFE65100),
                  ),
                ),
              ),
            Text(
              '${item['name'] ?? 'Event'}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (isConfirmedTab)
                  const ProvenanceChip(provenance: 'OFFICIAL_DATA'),
                if (isEstimatedTab && !isAwaiting)
                  const ProvenanceChip(provenance: 'ESTIMATED_DATA'),
                if (isAwaiting)
                  _badge('Awaiting Announcement', const Color(0xFF546E7A)),
                _badge(
                  '${item['chronological_status'] ?? 'Unknown'}',
                  theme.colorScheme.primary,
                ),
                if (item['event_type'] != null)
                  _badge('${item['event_type']}', const Color(0xFF00695C)),
                if (depots.isNotEmpty)
                  _badge('Depots: $depots', const Color(0xFF455A64)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              start != null
                  ? 'Window: $start${end != null && end != start ? ' to $end' : ''}'
                      '${daysRem != null && daysRem >= 0 ? ' ($daysRem days remaining)' : ''}'
                  : 'Window: Awaiting official announcement',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            Text(
              'Location: ${item['location_name'] ?? '—'}',
              style: theme.textTheme.bodySmall,
            ),
            if (routes.isNotEmpty)
              Text('Routes: $routes', style: theme.textTheme.bodySmall),
            if (isConfirmedTab) ...[
              if ((item['information_source'] as String?)?.isNotEmpty == true)
                Text(
                  'Source: ${item['information_source']}',
                  style: theme.textTheme.bodySmall,
                ),
              if ((item['source_url'] as String?)?.isNotEmpty == true)
                Text(
                  'URL: ${item['source_url']}',
                  style: theme.textTheme.bodySmall,
                ),
              if (item['last_verified_date'] != null)
                Text(
                  'Last verified: ${item['last_verified_date']}',
                  style: theme.textTheme.bodySmall,
                ),
            ],
            if (isEstimatedTab) ...[
              if (histDates.isNotEmpty)
                Text(
                  'Historical dates: ${histDates.join(' | ')}',
                  style: theme.textTheme.bodySmall,
                ),
              if (item['estimation_methodology'] != null)
                Text(
                  'Method: ${item['estimation_methodology']}',
                  style: theme.textTheme.bodySmall,
                ),
              if (item['estimation_limitations'] != null)
                Text(
                  'Limitations: ${item['estimation_limitations']}',
                  style: theme.textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAnalysis(item),
                  icon: const Icon(Icons.analytics_outlined, size: 16),
                  label: const Text('View Analysis'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openAnalysis(item),
                  icon: const Icon(Icons.psychology_outlined, size: 16),
                  label: const Text('Predict Demand'),
                ),
                if (!isManual && provider.isSuperAdmin)
                  TextButton.icon(
                    onPressed: () => _openVerifyWorkbookDialog(item, targetYear),
                    icon: const Icon(Icons.verified_outlined, size: 16),
                    label: Text(isConfirmedTab ? 'Edit Revision' : 'Verify Date'),
                  ),
                if (isManual && provider.isManagerOrAdmin) ...[
                  TextButton.icon(
                    onPressed: () => _openManualEventDialog(existing: item),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit'),
                  ),
                  TextButton.icon(
                    onPressed: () => _toggleArchive(item, true),
                    icon: const Icon(Icons.archive_outlined, size: 16),
                    label: const Text('Archive'),
                  ),
                ],
                if (isManual && provider.isSuperAdmin)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: () => _confirmDeleteManual(item),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Delete'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _historicalCard(ThemeData theme, Map<String, dynamic> item) {
    final depots = ((item['depots'] as List?) ?? []).join(', ');
    final surge = item['demand_surge_pct'];
    final normal = item['normal_daily_demand'];
    final eventDaily = item['event_daily_demand'];
    final opsCount = item['special_ops_count'] ?? 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item['name'] ?? 'Historical Event'}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                const ProvenanceChip(provenance: 'HISTORICAL_DATA'),
                ProvenanceChip(
                  provenance: '${item['provenance'] ?? 'SYNTHETIC_DATA'}',
                ),
                if (item['year'] != null)
                  _badge('${item['year']}', const Color(0xFF455A64)),
                if (depots.isNotEmpty)
                  _badge('Depots: $depots', const Color(0xFF00695C)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Dates: ${item['start_date'] ?? '—'} to ${item['end_date'] ?? '—'} · '
              'Location: ${item['location_name'] ?? '—'}',
              style: theme.textTheme.bodySmall,
            ),
            Text(
              'Normal/day: ${normal ?? '—'} · Event/day: ${eventDaily ?? '—'} · '
              'Surge: ${surge != null ? '$surge%' : '—'} · Special ops rows: $opsCount',
              style: theme.textTheme.bodySmall,
            ),
            Text(
              'Source: ${item['dataset_source'] ?? '2_Event_Master'} '
              '(Dataset ${item['dataset_version'] ?? '—'})',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () => _openAnalysis(item),
              icon: const Icon(Icons.analytics_outlined, size: 16),
              label: const Text('View Analysis'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      );
}
