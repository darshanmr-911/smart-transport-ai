import '../core/widgets/responsive.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.isDarkMode = false,
    this.onToggleTheme,
    this.onOpenLogin,
  });

  final bool isDarkMode;
  final VoidCallback? onToggleTheme;
  final VoidCallback? onOpenLogin;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, dynamic>? _settings;
  Map<String, dynamic>? _usersPayload;
  bool _isLoading = true;
  bool _isSaving = false;

  late final TextEditingController _apiCtrl;
  final _capCtrl = TextEditingController(text: '50');
  final _dropCtrl = TextEditingController(text: '20');
  final _minDurCtrl = TextEditingController(text: '90');
  final _cooldownCtrl = TextEditingController(text: '60');
  final _regThreshCtrl = TextEditingController(text: '10');

  @override
  void initState() {
    super.initState();
    _apiCtrl = TextEditingController(
      text: context.read<TransportProvider>().api.baseUrl,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSettings());
  }

  @override
  void dispose() {
    _apiCtrl.dispose();
    _capCtrl.dispose();
    _dropCtrl.dispose();
    _minDurCtrl.dispose();
    _cooldownCtrl.dispose();
    _regThreshCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final provider = context.read<TransportProvider>();
    setState(() => _isLoading = true);
    try {
      if (provider.isAuthenticated) {
        final s = await provider.api.fetchSystemSettings();
        Map<String, dynamic>? u;
        if (provider.isSuperAdmin) {
          u = await provider.api.fetchUsers();
        }
        if (!mounted) return;
        setState(() {
          _settings = s;
          _usersPayload = u;
          _capCtrl.text = '${s['bus_default_capacity']}';
          _dropCtrl.text = '${s['demand_drop_threshold_pct']}';
          _minDurCtrl.text = '${s['min_assignment_duration_mins']}';
          _cooldownCtrl.text = '${s['transfer_cooldown_mins']}';
          _regThreshCtrl.text = '${s['regional_approval_bus_threshold']}';
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _saveOptimizationSettings() async {
    setState(() => _isSaving = true);
    try {
      final res = await context
          .read<TransportProvider>()
          .api
          .updateSystemSettings({
            'bus_default_capacity': int.tryParse(_capCtrl.text) ?? 50,
            'demand_drop_threshold_pct':
                double.tryParse(_dropCtrl.text) ?? 20.0,
            'min_assignment_duration_mins':
                int.tryParse(_minDurCtrl.text) ?? 90,
            'transfer_cooldown_mins': int.tryParse(_cooldownCtrl.text) ?? 60,
            'regional_approval_bus_threshold':
                int.tryParse(_regThreshCtrl.text) ?? 10,
          });
      if (!mounted) return;
      setState(() => _settings = res);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('AI & optimization parameters updated.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Save error: $e')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final users = (_usersPayload?['users'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('System, AI & RBAC Settings'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: _isLoading
                ? const BusLoadingWidget(message: 'Loading system settings...')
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
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    const Icon(Icons.account_circle_outlined),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      child: Text(
                                        provider.isAuthenticated
                                            ? '${provider.fullName} (@${provider.username})'
                                            : 'Not Signed In',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    StatusBadge(
                                      label: provider.userRoleDisplay,
                                      compact: true,
                                    ),
                                  ],
                                ),
                                if (provider.assignedDepotName != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Assigned Depot: ${provider.assignedDepotName}',
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  children: [
                                    if (provider.isAuthenticated)
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await provider.logout();
                                          if (!context.mounted) return;
                                          widget.onOpenLogin?.call();
                                        },
                                        icon: const Icon(Icons.logout_rounded),
                                        label: const Text(
                                          'Sign Out / Switch Role',
                                        ),
                                      )
                                    else if (widget.onOpenLogin != null)
                                      FilledButton.icon(
                                        onPressed: widget.onOpenLogin,
                                        icon: const Icon(Icons.login_rounded),
                                        label: const Text('Sign In'),
                                      ),
                                    if (widget.onToggleTheme != null)
                                      OutlinedButton.icon(
                                        onPressed: widget.onToggleTheme,
                                        icon: Icon(
                                          widget.isDarkMode
                                              ? Icons.light_mode_rounded
                                              : Icons.dark_mode_rounded,
                                        ),
                                        label: Text(
                                          widget.isDarkMode
                                              ? 'Switch to Light Theme'
                                              : 'Switch to Dark Theme',
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Backend Connectivity & Runtime Status',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15.5,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FormColumns(
                                  children: [
                                    SizedBox(
                                      child: TextField(
                                        controller: _apiCtrl,
                                        decoration: const InputDecoration(
                                          labelText: 'Django REST API Base URL',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        provider.updateApiBaseUrl(
                                          _apiCtrl.text,
                                        );
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'API endpoint updated.',
                                                ),
                                              ),
                                            );
                                      },
                                      child: const Text('Apply'),
                                    ),
                                  ],
                                ),
                                if (_settings != null) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      StatusBadge(
                                        label:
                                            'DB: ${_settings!['database_backend']}',
                                        compact: true,
                                      ),
                                      StatusBadge(
                                        label:
                                            'Celery Eager: ${_settings!['celery_eager_mode']}',
                                        compact: true,
                                      ),
                                      StatusBadge(
                                        label:
                                            'FCM Project: ${_settings!['fcm_project_configured']}',
                                        compact: true,
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (_settings != null) ...[
                          const SizedBox(height: 14),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Dynamic Fleet Optimization & Anti-Thrashing Thresholds',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15.5,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      SizedBox(
                                        width: 170,
                                        child: TextField(
                                          controller: _capCtrl,
                                          enabled: provider.isSuperAdmin,
                                          decoration: const InputDecoration(
                                            labelText: 'Bus Capacity',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 185,
                                        child: TextField(
                                          controller: _dropCtrl,
                                          enabled: provider.isSuperAdmin,
                                          decoration: const InputDecoration(
                                            labelText: 'Demand Drop % Trigger',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 185,
                                        child: TextField(
                                          controller: _minDurCtrl,
                                          enabled: provider.isSuperAdmin,
                                          decoration: const InputDecoration(
                                            labelText: 'Min Assignment (min)',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 185,
                                        child: TextField(
                                          controller: _cooldownCtrl,
                                          enabled: provider.isSuperAdmin,
                                          decoration: const InputDecoration(
                                            labelText: 'Cooldown (min)',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 185,
                                        child: TextField(
                                          controller: _regThreshCtrl,
                                          enabled: provider.isSuperAdmin,
                                          decoration: const InputDecoration(
                                            labelText:
                                                'Regional Sign-off Buses',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (provider.isSuperAdmin) ...[
                                    const SizedBox(height: 12),
                                    FilledButton.icon(
                                      onPressed: _isSaving
                                          ? null
                                          : _saveOptimizationSettings,
                                      icon: const Icon(
                                        Icons.save_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Save Parameters'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (provider.isSuperAdmin && users.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'RBAC Users Directory (${users.length} Staff Accounts)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15.5,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  ...users.map((raw) {
                                    final u = raw as Map<String, dynamic>;
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        '${u['full_name']} (@${u['username']})',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: Text(
                                        'Depot: ${u['assigned_depot_name'] ?? 'All Depots'} · Operator: ${u['operator_code']}',
                                      ),
                                      trailing: StatusBadge(
                                        label: '${u['role_display']}',
                                        compact: true,
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ),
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
