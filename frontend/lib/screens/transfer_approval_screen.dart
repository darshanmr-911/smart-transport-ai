import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/provenance_banner.dart';
import '../core/widgets/responsive.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'bus_allocation_screen.dart';
import 'crowd_monitoring_screen.dart';

class TransferApprovalScreen extends StatefulWidget {
  const TransferApprovalScreen({super.key});

  @override
  State<TransferApprovalScreen> createState() => _TransferApprovalScreenState();
}

class _TransferApprovalScreenState extends State<TransferApprovalScreen> {
  static const List<String> _lifecycleOrder = [
    'ALL',
    'PENDING_APPROVAL',
    'APPROVED',
    'DISPATCHED',
    'IN_TRANSIT',
    'ARRIVED',
    'ACTIVE',
    'RETURNED',
    'REJECTED',
  ];

  static const Map<String, String> _statusLabels = {
    'ALL': 'All',
    'PENDING_APPROVAL': 'Pending Approval',
    'APPROVED': 'Approved',
    'DISPATCHED': 'Dispatched',
    'IN_TRANSIT': 'In Transit',
    'ARRIVED': 'Arrived',
    'ACTIVE': 'Active',
    'RETURNED': 'Returned',
    'REJECTED': 'Rejected',
  };

  static const Map<String, String> _summaryLabels = {
    'ALL': 'Total Transfers',
    'PENDING_APPROVAL': 'Pending Approval',
    'APPROVED': 'Approved',
    'DISPATCHED': 'Dispatched',
    'IN_TRANSIT': 'In Transit',
    'ARRIVED': 'Arrived',
    'ACTIVE': 'Active',
    'RETURNED': 'Returned',
    'REJECTED': 'Rejected',
  };

  Map<String, dynamic>? _payload;
  String _statusFilter = 'ALL';
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTransfers());
  }

  Future<void> _loadTransfers() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await context.read<TransportProvider>().api.fetchTransfers(
        status: _statusFilter,
      );
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _isPermissionError(String error) {
    final lower = error.toLowerCase();
    return lower.contains('401') ||
        lower.contains('403') ||
        lower.contains('permission') ||
        lower.contains('unauthorized') ||
        lower.contains('forbidden') ||
        lower.contains('authentication');
  }

  int _countForStatus(String status, List<dynamic> transfers) {
    final rawCounts = _payload?['status_counts'];
    if (rawCounts is Map) {
      final val = rawCounts[status];
      if (val is num) return val.toInt();
    }
    if (status == 'ALL') {
      final total = _payload?['total_count'];
      if (total is num) return total.toInt();
      final count = _payload?['count'];
      if (count is num) return count.toInt();
      return transfers.length;
    }
    return transfers.where((raw) {
      final st = '${(raw as Map)['lifecycle_status'] ?? ''}'.toUpperCase();
      if (status == 'PENDING_APPROVAL') {
        return st == 'PENDING_APPROVAL' || st == 'PROPOSED';
      }
      return st == status;
    }).length;
  }

  Future<void> _openRouteAndReload(Widget screen) async {
    await Navigator.of(context).push(SmoothSlideFadeRoute(page: screen));
    if (mounted) {
      await _loadTransfers();
    }
  }

  Future<void> _runAction(
    int transferId,
    Map<String, dynamic> actionPayload,
  ) async {
    final provider = context.read<TransportProvider>();
    try {
      final res = await provider.api.executeTransferAction(
        transferId,
        actionPayload,
      );
      await provider.refreshUnreadNotifications();
      if (!mounted) return;
      final alts = (res['alternative_transfers_generated'] as List?) ?? [];
      final msg = alts.isNotEmpty
          ? 'Transfer rejected — generated ${alts.length} alternative OR-Tools transfer plan(s).'
          : 'Action ${actionPayload['action']} executed successfully.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      await _loadTransfers();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Authorization / workflow check: $e')),
      );
    }
  }

  Future<void> _openModificationDialog(Map<String, dynamic> trf) async {
    final countCtrl = TextEditingController(text: '${trf['buses_count']}');
    final notesCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Modify ${trf['transfer_code']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: countCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Adjusted Bus Count',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Modification Notes / Justification',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _runAction((trf['id'] as num).toInt(), {
                'action': 'REQUEST_MODIFICATION',
                'modified_buses_count': int.tryParse(countCtrl.text) ?? 1,
                'comments': notesCtrl.text.trim(),
              });
            },
            child: const Text('Submit Modification'),
          ),
        ],
      ),
    );
    countCtrl.dispose();
    notesCtrl.dispose();
  }

  String _formatDateTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '—';
    final normalized = raw.replaceFirst('T', ' ');
    return normalized.length > 16 ? normalized.substring(0, 16) : normalized;
  }

  Color _summaryAccent(String status) {
    switch (status) {
      case 'PENDING_APPROVAL':
        return const Color(0xFFEF6C00);
      case 'APPROVED':
        return const Color(0xFF1565C0);
      case 'DISPATCHED':
        return const Color(0xFF00838F);
      case 'IN_TRANSIT':
        return const Color(0xFF6A1B9A);
      case 'ARRIVED':
        return const Color(0xFF00695C);
      case 'ACTIVE':
        return const Color(0xFF2E7D32);
      case 'RETURNED':
        return const Color(0xFF455A64);
      case 'REJECTED':
        return const Color(0xFFC62828);
      default:
        return AppTheme.ksrtcRed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final theme = Theme.of(context);
    final isCompactTitle = MediaQuery.sizeOf(context).width < 600;
    final transfers = (_payload?['transfers'] as List<dynamic>?) ?? [];
    final totalCount = _countForStatus('ALL', transfers);

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: Text(
          isCompactTitle
              ? 'Transfer Approvals'
              : 'Manager Approval & Transfer Tracking',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh transfers',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadTransfers,
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: RefreshIndicator(
              onRefresh: _loadTransfers,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSummarySection(theme, transfers),
                    const SizedBox(height: 10),
                    _buildLifecycleFilterBar(theme, transfers),
                    if (_isLoading && _payload != null) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(),
                    ],
                    const SizedBox(height: 12),
                    if (_isLoading && _payload == null)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: BusLoadingWidget(
                            message: 'Loading bus transfer approval queue...',
                            compact: true,
                          ),
                        ),
                      )
                    else if (_error != null && _payload == null)
                      _buildErrorState(theme, _error!)
                    else if (transfers.isEmpty)
                      _buildEmptyState(theme, totalCount)
                    else
                      _buildTransferCardsLayout(theme, provider, transfers),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummarySection(ThemeData theme, List<dynamic> transfers) {
    final isWide = MediaQuery.sizeOf(context).width >= 780;
    final tiles = _lifecycleOrder.map((st) {
      final count = _countForStatus(st, transfers);
      final selected = _statusFilter == st;
      final accent = AppTheme.accentText(theme, _summaryAccent(st));
      final bg = selected
          ? AppTheme.ksrtcRed.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.28 : 0.10,
            )
          : (theme.cardTheme.color ?? theme.colorScheme.surface);
      final borderColor = selected
          ? AppTheme.ksrtcRed
          : theme.dividerColor;

      return Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            setState(() => _statusFilter = st);
            _loadTransfers();
          },
          child: Container(
            constraints: BoxConstraints(minWidth: isWide ? 116 : 108),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor, width: selected ? 1.4 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: selected ? AppTheme.ksrtcRed : accent,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _summaryLabels[st] ?? st,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }).toList();

    if (isWide) {
      return Wrap(spacing: 8, runSpacing: 8, children: tiles);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            tiles[i],
            if (i < tiles.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildLifecycleFilterBar(ThemeData theme, List<dynamic> transfers) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final st in _lifecycleOrder)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(
                  '${_statusLabels[st] ?? st} (${_countForStatus(st, transfers)})',
                  style: AppTheme.chipLabelStyle(
                    theme,
                    selected: _statusFilter == st,
                  ),
                ),
                selected: _statusFilter == st,
                showCheckmark: false,
                color: WidgetStatePropertyAll(
                  AppTheme.chipBackground(
                    theme,
                    selected: _statusFilter == st,
                  ),
                ),
                selectedColor: AppTheme.chipBackground(theme, selected: true),
                backgroundColor: AppTheme.chipBackground(
                  theme,
                  selected: false,
                ),
                side: AppTheme.chipBorder(
                  theme,
                  selected: _statusFilter == st,
                ),
                labelStyle: AppTheme.chipLabelStyle(
                  theme,
                  selected: _statusFilter == st,
                ),
                onSelected: (_) {
                  setState(() => _statusFilter = st);
                  _loadTransfers();
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorState(ThemeData theme, String error) {
    final isPerm = _isPermissionError(error);
    final accent = isPerm ? const Color(0xFFEF6C00) : theme.colorScheme.error;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              isPerm ? Icons.lock_outline_rounded : Icons.cloud_off_rounded,
              size: 38,
              color: accent,
            ),
            const SizedBox(height: 10),
            Text(
              isPerm
                  ? 'Permission Required'
                  : 'Unable to Connect to Transfer API',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isPerm
                  ? 'Sign in with an authorized manager, admin, or assigned driver account to view transfer proposals. ($error)'
                  : 'Could not retrieve transfer records from the Django backend. Check server status and retry. ($error)',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _loadTransfers,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(isPerm ? 'Refresh Transfers' : 'Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, int totalCount) {
    final isFilteredEmpty = totalCount > 0 && _statusFilter != 'ALL';
    final statusName = _statusLabels[_statusFilter] ?? _statusFilter;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              isFilteredEmpty
                  ? Icons.filter_list_off_rounded
                  : Icons.swap_horiz_rounded,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 10),
            Text(
              isFilteredEmpty
                  ? 'No $statusName Transfers'
                  : 'No Transfer Proposals Available',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isFilteredEmpty
                  ? 'No transfers currently in $statusName state. Switch to All to inspect the remaining $totalCount transfer record(s).'
                  : 'No transfer proposals available. Run fleet optimization or report a crowd surge to generate transfer recommendations.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: isFilteredEmpty
                  ? [
                      FilledButton.icon(
                        onPressed: () {
                          setState(() => _statusFilter = 'ALL');
                          _loadTransfers();
                        },
                        icon: const Icon(Icons.list_rounded, size: 18),
                        label: const Text('Show All Transfers'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loadTransfers,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Refresh Transfers'),
                      ),
                    ]
                  : [
                      FilledButton.icon(
                        onPressed: () =>
                            _openRouteAndReload(const BusAllocationScreen()),
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                        label: const Text('Run Allocation Engine'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            _openRouteAndReload(const CrowdMonitoringScreen()),
                        icon: const Icon(Icons.groups_rounded, size: 18),
                        label: const Text('Report Crowd Surge'),
                      ),
                      TextButton.icon(
                        onPressed: _loadTransfers,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Refresh Transfers'),
                      ),
                    ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransferCardsLayout(
    ThemeData theme,
    TransportProvider provider,
    List<dynamic> transfers,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoColumns = constraints.maxWidth >= 860;
        if (!useTwoColumns) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final raw in transfers)
                _buildTransferCard(
                  theme,
                  provider,
                  raw as Map<String, dynamic>,
                ),
            ],
          );
        }
        final cardWidth = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final raw in transfers)
              SizedBox(
                width: cardWidth,
                child: _buildTransferCard(
                  theme,
                  provider,
                  raw as Map<String, dynamic>,
                  inGrid: true,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildTransferCard(
    ThemeData theme,
    TransportProvider provider,
    Map<String, dynamic> t, {
    bool inGrid = false,
  }) {
    final id = (t['id'] as num).toInt();
    final st = '${t['lifecycle_status'] ?? 'PENDING_APPROVAL'}';
    final busNums = (t['assigned_bus_numbers'] as List<dynamic>?) ?? [];
    final approvals = (t['approvals'] as List<dynamic>?) ?? [];
    final requested = t['buses_requested'] ?? t['buses_count'] ?? 0;
    final approved = t['buses_approved'] ?? 0;
    final demand = (t['predicted_demand'] as num?) ?? 0;
    final existingSnap = (t['existing_buses_snapshot'] as num?)?.toInt() ?? 0;
    final requiredSnap = (t['required_buses_snapshot'] as num?)?.toInt() ?? 0;
    final shortageBuses = t['capacity_shortage_buses'] ??
        (requiredSnap > existingSnap ? requiredSnap - existingSnap : 0);
    final shortagePax = t['capacity_shortage_pax'] ??
        (demand > existingSnap * 50 ? demand - existingSnap * 50 : 0);
    final provenance = '${t['provenance'] ?? 'SOURCE_DERIVED'}';
    final provenanceLabel =
        '${t['provenance_label'] ?? 'Operational Optimization'}';

    return Card(
      margin: EdgeInsets.only(bottom: inGrid ? 0 : 12),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${t['transfer_code'] ?? 'TRF-$id'}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                StatusBadge(
                  label: '${t['priority'] ?? 'HIGH'}',
                  compact: true,
                ),
                StatusBadge(
                  label: st.replaceAll('_', ' '),
                  compact: true,
                ),
                ProvenanceChip(provenance: provenance),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${t['source_depot_name'] ?? '—'} → ${t['destination_label'] ?? t['destination_depot_name'] ?? '—'}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Event: ${t['event_name'] ?? 'Dynamic Operations'} · $provenanceLabel',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _metricPill(theme, 'Requested', '$requested buses'),
                _metricPill(theme, 'Approved', '$approved buses'),
                _metricPill(
                  theme,
                  'Demand',
                  '${AppFormatters.number(demand)} pax',
                ),
                _metricPill(
                  theme,
                  'Shortage',
                  '$shortageBuses buses (${AppFormatters.number(shortagePax is num ? shortagePax : null)} pax)',
                ),
                _metricPill(
                  theme,
                  'Distance / ETA',
                  '${t['distance_km'] ?? 0} km · ${t['estimated_travel_mins'] ?? 0}m',
                ),
                _metricPill(
                  theme,
                  'Est. Cost',
                  '₹${t['estimated_cost_inr'] ?? 0}',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Requested: ${_formatDateTime(t['created_at'] as String?)}'
              '${(t['delay_mins'] as num? ?? 0) > 0 ? ' · Delay: +${t['delay_mins']}m' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _stagePill(
                  theme,
                  'Source Manager',
                  t['source_approved'] == true,
                ),
                _stagePill(
                  theme,
                  'Destination Manager',
                  t['destination_approved'] == true,
                ),
                if (t['requires_regional_approval'] == true)
                  _stagePill(
                    theme,
                    'Regional Manager',
                    t['regional_approved'] == true,
                  ),
              ],
            ),
            if (busNums.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Assigned Vehicles: ${busNums.take(8).join(', ')}${busNums.length > 8 ? ' ...' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Reason: ${t['reason'] ?? '—'}',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 4),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 6),
              title: Text(
                'Approval History (${approvals.length})',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              children: approvals.isEmpty
                  ? [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'No approval decisions recorded yet.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ]
                  : [
                      for (final rawAp in approvals)
                        if (rawAp is Map)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '• ${rawAp['action']} · ${rawAp['stage']} by '
                                '${rawAp['approver']} (${rawAp['role']}) at '
                                '${_formatDateTime(rawAp['decided_at'] as String?)}'
                                '${(rawAp['comments'] as String?)?.isNotEmpty == true ? ' — ${rawAp['comments']}' : ''}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ),
                    ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (provider.isManagerOrAdmin &&
                    (st == 'PROPOSED' || st == 'PENDING_APPROVAL')) ...[
                  FilledButton.icon(
                    onPressed: () => _runAction(id, {
                      'action': 'APPROVE',
                      'approve_all_stages':
                          provider.isSuperAdmin || provider.isRegionalManager,
                      'comments': 'Approved via Command UI',
                    }),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      provider.isSuperAdmin || provider.isRegionalManager
                          ? 'Approve All Stages'
                          : 'Approve My Depot Stage',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openModificationDialog(t),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Modify'),
                  ),
                  TextButton.icon(
                    onPressed: () => _runAction(id, {
                      'action': 'REJECT',
                      'comments': 'Rejected — compute alternative donor depot',
                    }),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFFC62828),
                    ),
                    label: const Text(
                      'Reject (Auto-Alt Plan)',
                      style: TextStyle(color: Color(0xFFC62828)),
                    ),
                  ),
                ],
                if (st == 'APPROVED')
                  FilledButton.icon(
                    onPressed: () => _runAction(id, {'action': 'DISPATCH'}),
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: const Text('Dispatch Buses'),
                  ),
                if (st == 'DISPATCHED')
                  OutlinedButton.icon(
                    onPressed: () => _runAction(id, {
                      'action': 'IN_TRANSIT',
                      'delay_mins': 5,
                    }),
                    icon: const Icon(Icons.alt_route_rounded, size: 18),
                    label: const Text('Mark In Transit'),
                  ),
                if (st == 'DISPATCHED' || st == 'IN_TRANSIT')
                  FilledButton.icon(
                    onPressed: () => _runAction(id, {'action': 'ARRIVE'}),
                    icon: const Icon(Icons.where_to_vote_rounded, size: 18),
                    label: const Text('Confirm Arrival'),
                  ),
                if (provider.isManagerOrAdmin && st == 'ARRIVED')
                  FilledButton.icon(
                    onPressed: () => _runAction(id, {'action': 'ACTIVATE'}),
                    icon: const Icon(
                      Icons.play_circle_outline_rounded,
                      size: 18,
                    ),
                    label: Text(
                      t['is_return_transfer'] == true
                          ? 'Complete Return to Home Depot'
                          : 'Activate on Destination Route',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricPill(ThemeData theme, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(9),
      ),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 11.5,
            color: theme.colorScheme.onSurface,
          ),
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stagePill(ThemeData theme, String label, bool approved) {
    final fg = approved ? const Color(0xFF2E7D32) : const Color(0xFFEF6C00);
    final textColor = AppTheme.accentText(theme, fg);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: theme.brightness == Brightness.dark ? 0.22 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: textColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            approved ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
            size: 13.5,
            color: textColor,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}
