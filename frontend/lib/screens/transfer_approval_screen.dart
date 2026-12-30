import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class TransferApprovalScreen extends StatefulWidget {
  const TransferApprovalScreen({super.key});

  @override
  State<TransferApprovalScreen> createState() => _TransferApprovalScreenState();
}

class _TransferApprovalScreenState extends State<TransferApprovalScreen> {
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
          ? 'Transfer rejected — generated ${alts.length} alternative OR-Tools transfer plan(s)!'
          : 'Action ${actionPayload['action']} executed cleanly.';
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
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final transfers = (_payload?['transfers'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Manager Approval & Transfer Lifecycle'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadTransfers,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final st in const [
                        'ALL',
                        'PENDING_APPROVAL',
                        'APPROVED',
                        'DISPATCHED',
                        'IN_TRANSIT',
                        'ARRIVED',
                        'ACTIVE',
                        'RETURNED',
                        'REJECTED',
                      ])
                        ChoiceChip(
                          label: Text(st.replaceAll('_', ' ')),
                          selected: _statusFilter == st,
                          onSelected: (_) {
                            setState(() => _statusFilter = st);
                            _loadTransfers();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_isLoading && _payload == null)
                    const BusLoadingWidget(
                      message: 'Loading bus transfer approval queue...',
                    )
                  else if (_error != null && _payload == null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Error: $_error'),
                      ),
                    )
                  else if (transfers.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No bus transfers match this lifecycle state. Run the Allocation Engine or report a crowd surge to generate proposals.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else
                    ...transfers.map((raw) {
                      final t = raw as Map<String, dynamic>;
                      final id = (t['id'] as num).toInt();
                      final st = '${t['lifecycle_status']}';
                      final busNums =
                          (t['assigned_bus_numbers'] as List<dynamic>?) ?? [];

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${t['transfer_code']} · ${t['source_depot_name']} -> ${t['destination_label']} (${t['buses_count']} Buses)',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15.5,
                                      ),
                                    ),
                                  ),
                                  StatusBadge(
                                    label: '${t['priority']}',
                                    compact: true,
                                  ),
                                  const SizedBox(width: 6),
                                  StatusBadge(
                                    label: st.replaceAll('_', ' '),
                                    compact: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Event: ${t['event_name']} · Distance: ${t['distance_km']} km · '
                                'ETA: ${t['estimated_travel_mins']} min (Delay: +${t['delay_mins']}m) · Cost: ₹${t['estimated_cost_inr']}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  Chip(
                                    avatar: Icon(
                                      t['source_approved'] == true
                                          ? Icons.check_circle
                                          : Icons.hourglass_top,
                                      size: 16,
                                      color: t['source_approved'] == true
                                          ? const Color(0xFF2E7D32)
                                          : Colors.orange,
                                    ),
                                    label: const Text('Source Manager'),
                                  ),
                                  Chip(
                                    avatar: Icon(
                                      t['destination_approved'] == true
                                          ? Icons.check_circle
                                          : Icons.hourglass_top,
                                      size: 16,
                                      color: t['destination_approved'] == true
                                          ? const Color(0xFF2E7D32)
                                          : Colors.orange,
                                    ),
                                    label: const Text('Destination Manager'),
                                  ),
                                  if (t['requires_regional_approval'] == true)
                                    Chip(
                                      avatar: Icon(
                                        t['regional_approved'] == true
                                            ? Icons.check_circle
                                            : Icons.hourglass_top,
                                        size: 16,
                                        color: t['regional_approved'] == true
                                            ? const Color(0xFF2E7D32)
                                            : Colors.orange,
                                      ),
                                      label: const Text('Regional Manager'),
                                    ),
                                ],
                              ),
                              if (busNums.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Assigned Vehicles: ${busNums.take(8).join(', ')}${busNums.length > 8 ? ' ...' : ''}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Text(
                                '${t['reason']}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (provider.isManagerOrAdmin &&
                                      (st == 'PROPOSED' ||
                                          st == 'PENDING_APPROVAL')) ...[
                                    FilledButton.icon(
                                      onPressed: () => _runAction(id, {
                                        'action': 'APPROVE',
                                        'approve_all_stages':
                                            provider.isSuperAdmin ||
                                            provider.isRegionalManager,
                                        'comments': 'Approved via Command UI',
                                      }),
                                      icon: const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        provider.isSuperAdmin ||
                                                provider.isRegionalManager
                                            ? 'Approve All Stages'
                                            : 'Approve My Depot Stage',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _openModificationDialog(t),
                                      icon: const Icon(
                                        Icons.tune_rounded,
                                        size: 18,
                                      ),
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
                                        style: TextStyle(
                                          color: Color(0xFFC62828),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (st == 'APPROVED')
                                    FilledButton.icon(
                                      onPressed: () => _runAction(id, {
                                        'action': 'DISPATCH',
                                      }),
                                      icon: const Icon(
                                        Icons.local_shipping_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Dispatch Buses'),
                                    ),
                                  if (st == 'DISPATCHED')
                                    OutlinedButton.icon(
                                      onPressed: () => _runAction(id, {
                                        'action': 'IN_TRANSIT',
                                        'delay_mins': 5,
                                      }),
                                      icon: const Icon(
                                        Icons.alt_route_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Mark In Transit'),
                                    ),
                                  if (st == 'DISPATCHED' || st == 'IN_TRANSIT')
                                    FilledButton.icon(
                                      onPressed: () =>
                                          _runAction(id, {'action': 'ARRIVE'}),
                                      icon: const Icon(
                                        Icons.where_to_vote_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Confirm Arrival'),
                                    ),
                                  if (provider.isManagerOrAdmin &&
                                      st == 'ARRIVED')
                                    FilledButton.icon(
                                      onPressed: () => _runAction(id, {
                                        'action': 'ACTIVATE',
                                      }),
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
                    }),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
