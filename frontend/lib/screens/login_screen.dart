import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/app_logo.dart';
import '../providers/transport_provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.isDarkMode = false,
    this.onToggleTheme,
    this.onLoginSuccess,
  });

  final bool isDarkMode;
  final VoidCallback? onToggleTheme;
  final VoidCallback? onLoginSuccess;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController(
    text: kDebugMode ? 'superadmin' : '',
  );
  final _passwordCtrl = TextEditingController(
    text: kDebugMode ? 'Transport@2026' : '',
  );

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _error;
  List<Map<String, dynamic>> _demoAccounts = [];

  static const List<Map<String, String>> _fallbackRoles = [
    {
      'username': 'superadmin',
      'role_display': 'Super Admin',
      'depot': 'All Depots',
    },
    {
      'username': 'regional_mgr',
      'role_display': 'Regional Manager',
      'depot': 'All Divisions',
    },
    {
      'username': 'ramanagara_mgr',
      'role_display': 'Depot Manager',
      'depot': 'Ramanagara',
    },
    {
      'username': 'harohalli_mgr',
      'role_display': 'Depot Manager',
      'depot': 'Harohalli',
    },
    {
      'username': 'kanakapura_mgr',
      'role_display': 'Depot Manager',
      'depot': 'Kanakapura',
    },
    {
      'username': 'mysuru_mgr',
      'role_display': 'Depot Manager',
      'depot': 'Mysuru',
    },
    {
      'username': 'stadium_mgr',
      'role_display': 'Depot Manager',
      'depot': 'Chinnaswamy Stadium',
    },
    {'username': 'driver_ravi', 'role_display': 'Driver', 'depot': 'Harohalli'},
  ];

  @override
  void initState() {
    super.initState();
    if (kDebugMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadDemoRoles());
    }
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDemoRoles() async {
    try {
      final res = await context.read<TransportProvider>().api.fetchDemoRoles();
      final raw = (res['accounts'] as List<dynamic>?) ?? [];
      if (!mounted) return;
      setState(() {
        _demoAccounts = raw.cast<Map<String, dynamic>>();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _demoAccounts = _fallbackRoles;
      });
    }
  }

  Future<void> _submitLogin() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      await context.read<TransportProvider>().login(
        _usernameCtrl.text,
        _passwordCtrl.text,
      );
      if (!mounted) return;
      widget.onLoginSuccess?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _openApiDialog(BuildContext context, TransportProvider provider) {
    final ctrl = TextEditingController(text: provider.api.baseUrl);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Configure Backend API URL'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Django REST Base URL',
            hintText: 'http://127.0.0.1:8000/api',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              provider.updateApiBaseUrl(ctrl.text);
              Navigator.pop(ctx);
              _loadDemoRoles();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final theme = Theme.of(context);
    final accounts = _demoAccounts.isNotEmpty ? _demoAccounts : _fallbackRoles;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            AppLogo(size: 32, borderWidth: 1),
            SizedBox(width: 10),
            Text('Smart Transport AI — Operations Sign In'),
          ],
        ),
        actions: [
          if (widget.onToggleTheme != null)
            IconButton(
              tooltip: 'Toggle Light/Dark Theme',
              icon: Icon(
                widget.isDarkMode
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
              ),
              onPressed: widget.onToggleTheme,
            ),
          IconButton(
            tooltip: 'Configure Backend API URL',
            icon: const Icon(Icons.settings_ethernet_rounded),
            onPressed: () => _openApiDialog(context, provider),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: AppTheme.brandGradient,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Row(
                            children: [
                              AppLogo(size: 52, borderWidth: 1.5),
                              SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Intelligent Dynamic Fleet Control',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'JWT Role-Based Access: Super Admin, Regional Manager, Depot Manager & Driver',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (_error != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.ksrtcRed.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.ksrtcRed.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: AppTheme.ksrtcRed,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        TextFormField(
                          controller: _usernameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          validator: (val) =>
                              (val == null || val.trim().isEmpty)
                              ? 'Enter your operational username'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                            ),
                          ),
                          validator: (val) => (val == null || val.isEmpty)
                              ? 'Enter your password'
                              : null,
                          onFieldSubmitted: (_) => _submitLogin(),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _isSubmitting ? null : _submitLogin,
                          icon: _isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded),
                          label: Text(
                            _isSubmitting
                                ? 'Authenticating...'
                                : 'Sign In to Fleet Command',
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (kDebugMode) ...[
                          Divider(color: theme.dividerColor),
                          const SizedBox(height: 10),
                          Text(
                            'Quick-Select Operational Role (Demo Accounts)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: accounts.map((acc) {
                              final uname = '${acc['username']}';
                              final roleLbl = '${acc['role_display']}';
                              final depotLbl = '${acc['depot']}';
                              final isSelected = _usernameCtrl.text == uname;
                              return ActionChip(
                                avatar: Icon(
                                  uname.startsWith('driver')
                                      ? Icons.sports_motorsports_outlined
                                      : Icons.verified_user_outlined,
                                  size: 15,
                                  color: isSelected
                                      ? theme.colorScheme.primary
                                      : null,
                                ),
                                label: Text(
                                  '$roleLbl ($depotLbl)',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onPressed: () {
                                  setState(() {
                                    _usernameCtrl.text = uname;
                                    _passwordCtrl.text = 'Transport@2026';
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
