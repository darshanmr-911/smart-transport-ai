import '../core/widgets/responsive.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'alerts_screen.dart';
import 'transfer_approval_screen.dart';

class NotificationCenterScreen extends StatefulWidget {
  const NotificationCenterScreen({super.key});

  @override
  State<NotificationCenterScreen> createState() =>
      _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen> {
  Map<String, dynamic>? _payload;
  bool _unreadOnly = false;
  bool _isLoading = true;
  String? _error;

  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true && !_isLoading) {
        _loadNotifications();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadNotifications());
  }

  Future<void> _loadNotifications() async {
    final provider = context.read<TransportProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await provider.api.fetchNotifications(
        unreadOnly: _unreadOnly,
      );
      await provider.refreshUnreadNotifications();
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _decideInline(int notifId, String action) async {
    final provider = context.read<TransportProvider>();
    try {
      await provider.api.decideFromNotification(notifId, {
        'action': action,
        'approve_all_stages':
            provider.isSuperAdmin || provider.isRegionalManager,
        'comments': 'Actioned from Notification Center',
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Notification action ($action) processed.')),
      );
      await _loadNotifications();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Decision error: $e')));
    }
  }

  Future<void> _retryPush(int notifId) async {
    try {
      final res = await context.read<TransportProvider>().api.retryNotification(
        notifId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Retry completed: status=${res['delivery_status']}'),
        ),
      );
      await _loadNotifications();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Retry error: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final items = (_payload?['notifications'] as List<dynamic>?) ?? [];
    final unread = (_payload?['unread_count'] as num?)?.toInt() ?? 0;

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: Text('Manager Notification Center ($unread Unread)'),
        actions: [
          BarAction(
            onPressed: () {
              Navigator.of(context)
                  .push(SmoothSlideFadeRoute<void>(page: const AlertsScreen()));
            },
            icon: const Icon(Icons.warning_amber_rounded, size: 18),
            label: const Text('System Alerts'),
          ),
          IconButton(
            tooltip: 'Mark All Read',
            icon: const Icon(Icons.done_all_rounded),
            onPressed: unread == 0
                ? null
                : () async {
                    await provider.api.markAllNotificationsRead();
                    await _loadNotifications();
                  },
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadNotifications,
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
                      FilterChip(
                        label: const Text('Unread Only'),
                        selected: _unreadOnly,
                        onSelected: (v) {
                          setState(() => _unreadOnly = v);
                          _loadNotifications();
                        },
                      ),
                      const SizedBox(width: 10),
                      StatusBadge(
                        label: _payload?['fcm_push_configured'] == true
                            ? 'In-App + FCM Push Enabled'
                            : 'In-App REST Active (FCM Optional)',
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_isLoading && _payload == null)
                    const BusLoadingWidget(
                      message: 'Loading operational manager notifications...',
                    )
                  else if (_error != null && _payload == null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Error: $_error'),
                      ),
                    )
                  else if (items.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No notifications yet. Triggering an optimization run or crowd surge automatically alerts all concerned depot and regional managers.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else
                    ...items.map((raw) {
                      final n = raw as Map<String, dynamic>;
                      final id = (n['id'] as num).toInt();
                      final isRead = n['is_read'] == true;
                      final actions =
                          (n['available_actions'] as List<dynamic>?) ?? [];
                      final attempts =
                          (n['delivery_attempts'] as List<dynamic>?) ?? [];

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              NotificationHeading(
                                notification: n,
                                isRead: isRead,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 14,
                                runSpacing: 6,
                                children: [
                                  Text('Event: ${n['event_name']}'),
                                  Text('Source: ${n['source_depot']}'),
                                  Text(
                                    'Destination: ${n['destination_depot_or_route']}',
                                  ),
                                  Text(
                                    'Predicted Pax: ${n['predicted_passenger_demand']}',
                                  ),
                                  Text('Existing: ${n['existing_bus_count']}'),
                                  Text('Required: ${n['required_bus_count']}'),
                                  Text(
                                    'Transfer Count: ${n['recommended_transfer_count']}',
                                  ),
                                  Text(
                                    'ETA: ${n['estimated_transfer_time_mins']} min',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Reason: ${n['reason']}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Timestamp: ${n['timestamp']} · Delivery: ${n['delivery_status']} '
                                '(${attempts.map((a) => '${(a as Map)['channel']}:${a['status']}').join(', ')})',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (provider.isManagerOrAdmin &&
                                      actions.contains('APPROVE')) ...[
                                    FilledButton.icon(
                                      onPressed: () =>
                                          _decideInline(id, 'APPROVE'),
                                      icon: const Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Approve'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _decideInline(id, 'REJECT'),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Reject'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () => _decideInline(
                                        id,
                                        'REQUEST_MODIFICATION',
                                      ),
                                      icon: const Icon(
                                        Icons.tune_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Request Modification'),
                                    ),
                                  ],
                                  if (n['transfer_id'] != null)
                                    TextButton.icon(
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          SmoothSlideFadeRoute<void>(
                                            page:
                                                const TransferApprovalScreen(),
                                          ),
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'View Allocation Details',
                                      ),
                                    ),
                                  if (!isRead)
                                    TextButton(
                                      onPressed: () async {
                                        await provider.api.markNotificationRead(
                                          id,
                                        );
                                        await _loadNotifications();
                                      },
                                      child: const Text('Mark Read'),
                                    ),
                                  if (provider.isManagerOrAdmin &&
                                      (n['delivery_status'] == 'RETRYING' ||
                                          n['delivery_status'] == 'FAILED'))
                                    OutlinedButton.icon(
                                      onPressed: () => _retryPush(id),
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Retry Push'),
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

class NotificationHeading extends StatelessWidget {
  const NotificationHeading({
    super.key,
    required this.notification,
    required this.isRead,
  });
  final Map notification;
  final bool isRead;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final title = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isRead)
            const Padding(
              padding: EdgeInsets.only(top: 5, right: 8),
              child: Icon(Icons.circle, size: 9, color: Color(0xFFC62828)),
            ),
          Expanded(
            child: Text(
              '${notification['title']}',
              style: TextStyle(
                fontWeight: isRead ? FontWeight.w700 : FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
        ],
      );
      final badges = Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final key in ['priority_level', 'approval_status'])
            StatusBadge(label: '${notification[key]}', compact: true),
        ],
      );
      if (box.maxWidth < MediaQuery.textScalerOf(context).scale(640)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [title, const SizedBox(height: 8), badges],
        );
      }
      return Row(
        children: [
          Expanded(child: title),
          const SizedBox(width: 12),
          Flexible(child: badges),
        ],
      );
    },
  );
}
