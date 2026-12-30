import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class AllocationHistoryScreen extends StatefulWidget {
  const AllocationHistoryScreen({super.key});

  @override
  State<AllocationHistoryScreen> createState() =>
      _AllocationHistoryScreenState();
}

class _AllocationHistoryScreenState extends State<AllocationHistoryScreen> {
  Map<String, dynamic>? _payload;
  bool _showAuditTab = false;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHistory());
  }

  Future<void> _loadHistory() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await context
          .read<TransportProvider>()
          .api
          .fetchAllocationHistory();
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = (_payload?['history'] as List<dynamic>?) ?? [];
    final audits = (_payload?['audit_logs'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Allocation History & Security Audit Ledger'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadHistory,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: _isLoading && _payload == null
                ? const BusLoadingWidget(
                    message: 'Loading immutable transfer & approval ledger...',
                  )
                : _error != null && _payload == null
                ? Center(child: Text('Error: $_error'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 10,
                          children: [
                            ChoiceChip(
                              label: Text(
                                'Fleet Movement Ledger (${history.length})',
                              ),
                              selected: !_showAuditTab,
                              onSelected: (_) =>
                                  setState(() => _showAuditTab = false),
                            ),
                            ChoiceChip(
                              label: Text(
                                'Manager & System Audit Logs (${audits.length})',
                              ),
                              selected: _showAuditTab,
                              onSelected: (_) =>
                                  setState(() => _showAuditTab = true),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (!_showAuditTab)
                          if (history.isEmpty)
                            const Card(
                              child: Padding(
                                padding: EdgeInsets.all(20),
                                child: Text('No fleet movements recorded yet.'),
                              ),
                            )
                          else
                            ...history.map((raw) {
                              final h = raw as Map<String, dynamic>;
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.history_edu_rounded,
                                  ),
                                  title: Text(
                                    '${h['from_depot']} -> ${h['to_depot']} (${h['buses_count']} Buses)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Transfer: ${h['transfer_code'] ?? 'Direct'} · Actor: ${h['actor']} · ${h['recorded_at']}\n${h['notes']}',
                                  ),
                                  isThreeLine: true,
                                  trailing: StatusBadge(
                                    label: '${h['action_type']}',
                                    compact: true,
                                  ),
                                ),
                              );
                            })
                        else if (audits.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Text('No audit entries recorded yet.'),
                            ),
                          )
                        else
                          ...audits.map((raw) {
                            final a = raw as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: const Icon(Icons.policy_outlined),
                                title: Text(
                                  '${a['action']} · ${a['entity_type']} #${a['entity_id']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'By ${a['actor']} (${a['role']}) · ${a['created_at']}\n${a['description']}',
                                ),
                                isThreeLine: true,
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
