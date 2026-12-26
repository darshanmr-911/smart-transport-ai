import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/services/api_service.dart';

class TransportProvider extends ChangeNotifier {
  TransportProvider({ApiService? apiService, this.autoFetchOnInit = true})
    : _apiService = apiService ?? ApiService() {
    _apiService.onExpired = logout;
    _apiService.onRefreshed = _saveSession;
    if (autoFetchOnInit) {
      _initializeSession();
    }
  }

  static const _kAccessKey = 'st_jwt_access';
  static const _kRefreshKey = 'st_jwt_refresh';
  static const _kUserJsonKey = 'st_user_profile';
  static const _kApiBaseUrlKey = 'st_api_base_url';

  final ApiService _apiService;
  final bool autoFetchOnInit;

  ApiService get api => _apiService;

  Map<String, dynamic>? _currentUser;
  Map<String, dynamic>? get currentUser => _currentUser;

  bool _sessionRestored = false;
  bool get sessionRestored => _sessionRestored;

  bool get isAuthenticated => _apiService.hasToken && _currentUser != null;

  String get userRole => (_currentUser?['role'] as String?) ?? 'GUEST';

  String get userRoleDisplay =>
      (_currentUser?['role_display'] as String?) ?? 'Unauthenticated';

  String get username => (_currentUser?['username'] as String?) ?? 'Guest';

  String get fullName => (_currentUser?['full_name'] as String?) ?? username;

  String? get assignedDepotName =>
      _currentUser?['assigned_depot_name'] as String?;

  bool get isSuperAdmin => userRole == 'SUPER_ADMIN';
  bool get isRegionalManager => userRole == 'REGIONAL_MANAGER';
  bool get isDepotManager => userRole == 'DEPOT_MANAGER';
  bool get isDriver => userRole == 'DRIVER';
  bool get isManagerOrAdmin =>
      isSuperAdmin || isRegionalManager || isDepotManager;

  int _unreadNotificationsCount = 0;
  int get unreadNotificationsCount => _unreadNotificationsCount;

  String _selectedDepotLabel = 'All Depots';
  String get selectedDepotLabel => _selectedDepotLabel;

  String get apiDepot =>
      _selectedDepotLabel == 'All Depots' ? 'All' : _selectedDepotLabel;

  String _selectedWeather = 'Normal';
  String get selectedWeather => _selectedWeather;

  int _selectedYear = 2026;
  int get selectedYear => _selectedYear;

  int _selectedMonth = 10;
  int get selectedMonth => _selectedMonth;

  Map<String, dynamic>? _dashboardData;
  Map<String, dynamic>? get dashboardData => _dashboardData;

  bool _isLoadingDashboard = false;
  bool get isLoadingDashboard => _isLoadingDashboard;

  String? _dashboardError;
  String? get dashboardError => _dashboardError;

  static const _storage = FlutterSecureStorage();
  static const _sessionKey = 'transport.session.v2';

  Future<void> _saveSession() async {
    try {
      await _storage.write(
        key: _sessionKey,
        value: jsonEncode({
          'origin': api.baseUrl,
          'access': api.accessToken,
          'refresh': api.refreshToken,
        }),
      );
    } catch (_) {
      debugPrint('Secure storage unavailable. Session is in memory only.');
    }
  }

  Future<void> _initializeSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_kApiBaseUrlKey);
      if (savedUrl != null && savedUrl.isNotEmpty) api.baseUrl = savedUrl;
      for (final key in [_kAccessKey, _kRefreshKey, _kUserJsonKey]) {
        await prefs.remove(key);
      }
      final saved = await _storage.read(key: _sessionKey);
      if (saved != null) {
        final session = jsonDecode(saved) as Map<String, dynamic>;
        if (session['origin'] == api.baseUrl) {
          api.setTokens(access: session['access'], refresh: session['refresh']);
          _currentUser = await api.fetchCurrentUser();
        }
      }
    } catch (_) {
      api.clearTokens();
    }

    _sessionRestored = true;
    notifyListeners();

    await refreshDashboard();
    if (isAuthenticated) {
      await refreshUnreadNotifications();
    }
  }

  Future<void> login(String usernameInput, String passwordInput) async {
    final res = await _apiService.login(
      username: usernameInput.trim(),
      password: passwordInput,
    );
    _currentUser = res['user'] as Map<String, dynamic>?;
    final depotAssigned = assignedDepotName;
    if (depotAssigned != null &&
        (depotAssigned == 'Ramanagara' || depotAssigned == 'Harohalli')) {
      _selectedDepotLabel = depotAssigned;
    }

    await _saveSession();
    notifyListeners();
    await Future.wait([refreshDashboard(), refreshUnreadNotifications()]);
  }

  Future<void> logout() async {
    _apiService.clearTokens();
    _currentUser = null;
    _unreadNotificationsCount = 0;
    _dashboardData = null;
    try {
      await _storage.delete(key: _sessionKey);
    } catch (_) {
      debugPrint('Could not remove secure session.');
    }
    notifyListeners();
  }

  Future<void> refreshUnreadNotifications() async {
    if (!isAuthenticated) return;
    try {
      final res = await _apiService.fetchNotifications();
      _unreadNotificationsCount = (res['unread_count'] as num?)?.toInt() ?? 0;
      notifyListeners();
    } catch (_) {}
  }

  void setDepot(String depotLabel) {
    if (_selectedDepotLabel == depotLabel) return;
    _selectedDepotLabel = depotLabel;
    notifyListeners();
    refreshDashboard();
  }

  void setWeather(String weather) {
    if (_selectedWeather == weather) return;
    _selectedWeather = weather;
    notifyListeners();
    refreshDashboard();
  }

  void setPeriod({int? year, int? month}) {
    var changed = false;
    if (year != null && year != _selectedYear) {
      _selectedYear = year;
      changed = true;
    }
    if (month != null && month != _selectedMonth) {
      _selectedMonth = month;
      changed = true;
    }
    if (changed) {
      notifyListeners();
      refreshDashboard();
    }
  }

  Future<void> updateApiBaseUrl(String newUrl) async {
    if (newUrl.trim() != api.baseUrl) await logout();
    _apiService.baseUrl = newUrl.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kApiBaseUrlKey, _apiService.baseUrl);
    } catch (_) {}
    notifyListeners();
    await refreshDashboard();
  }

  Future<void> refreshDashboard() async {
    _isLoadingDashboard = true;
    _dashboardError = null;
    notifyListeners();

    try {
      _dashboardData = await _apiService.fetchDashboardSummary(
        depot: apiDepot,
        weather: _selectedWeather,
        year: _selectedYear,
        month: _selectedMonth,
      );
    } catch (e) {
      _dashboardError = e.toString();
    } finally {
      _isLoadingDashboard = false;
      notifyListeners();
    }
  }
}
