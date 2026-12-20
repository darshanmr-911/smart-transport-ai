import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiService {
  ApiService({String? baseUrl}) : _baseUrl = baseUrl ?? defaultBaseUrl();

  String _baseUrl;
  String get baseUrl => _baseUrl;

  set baseUrl(String value) {
    _baseUrl = value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }

  static String defaultBaseUrl() {
    const envUrl = String.fromEnvironment('API_BASE_URL');
    if (envUrl.isNotEmpty) return envUrl;
    if (kIsWeb) return 'http://127.0.0.1:8000/api';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000/api';
    }
    return 'http://127.0.0.1:8000/api';
  }

  Uri _buildUri(String endpoint, Map<String, String> queryParams) {
    final cleanEndpoint = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final raw = '$_baseUrl$cleanEndpoint';
    return Uri.parse(raw).replace(queryParameters: queryParams);
  }

  Future<Map<String, dynamic>> _getJson(
    String endpoint,
    Map<String, String> params,
  ) async {
    final uri = _buildUri(endpoint, params);
    final response = await http
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('API Error (${response.statusCode}) on $endpoint');
  }

  Future<Map<String, dynamic>> fetchDashboardSummary({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/dashboard/', {
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }

  Future<Map<String, dynamic>> fetchDemandCalendar({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/calendar/', {
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }

  Future<Map<String, dynamic>> fetchEvents({
    required String depot,
    required String weather,
    int year = 2026,
  }) {
    return _getJson('/events/', {
      'depot': depot,
      'weather': weather,
      'year': '$year',
    });
  }

  Future<Map<String, dynamic>> fetchRoutes({
    required String depot,
    required String serviceType,
    required String weather,
    String search = '',
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/routes/', {
      'depot': depot,
      'service_type': serviceType,
      'weather': weather,
      'year': '$year',
      'month': '$month',
      if (search.trim().isNotEmpty) 'search': search.trim(),
    });
  }

  Future<Map<String, dynamic>> fetchFleet({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/fleet/', {
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }

  Future<Map<String, dynamic>> fetchRecommendations({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/recommendations/', {
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }

  Future<Map<String, dynamic>> fetchLiveOccupancy({
    required String depot,
    String status = 'All',
  }) {
    return _getJson('/occupancy/', {
      'depot': depot,
      'status': status,
    });
  }

  Future<Map<String, dynamic>> simulateLiveOccupancy({
    required String depot,
    required String weather,
    String status = 'All',
  }) async {
    final uri = _buildUri('/occupancy/simulate/', {});
    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'depot': depot,
            'weather': weather,
            'status': status,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Simulation failed (${response.statusCode})');
  }

  Future<Map<String, dynamic>> fetchAlerts({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/alerts/', {
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }

  Future<Map<String, dynamic>> fetchReportPreview({
    required String reportType,
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _getJson('/reports/', {
      'report_type': reportType,
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }

  Uri buildReportExportUri({
    required String reportType,
    required String format,
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return _buildUri('/reports/export/', {
      'report_type': reportType,
      'format': format,
      'depot': depot,
      'weather': weather,
      'year': '$year',
      'month': '$month',
    });
  }
}
