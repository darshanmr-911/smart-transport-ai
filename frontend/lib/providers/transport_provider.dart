import 'package:flutter/foundation.dart';
import '../data/services/api_service.dart';

class TransportProvider extends ChangeNotifier {
  TransportProvider({ApiService? apiService, this.autoFetchOnInit = true})
      : _apiService = apiService ?? ApiService() {
    if (autoFetchOnInit) {
      refreshDashboard();
    }
  }

  final ApiService _apiService;
  final bool autoFetchOnInit;

  ApiService get api => _apiService;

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

  void updateApiBaseUrl(String newUrl) {
    _apiService.baseUrl = newUrl.trim();
    notifyListeners();
    refreshDashboard();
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
