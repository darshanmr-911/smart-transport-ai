import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({String? baseUrl}) : _baseUrl = baseUrl ?? defaultBaseUrl();

  String _baseUrl;
  String? _accessToken;
  String? _refreshToken;

  String get baseUrl => _baseUrl;
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  bool get hasToken => _accessToken != null && _accessToken!.isNotEmpty;

  set baseUrl(String value) {
    _baseUrl = value.endsWith('/')
        ? value.substring(0, value.length - 1)
        : value;
  }

  void setTokens({String? access, String? refresh}) {
    _accessToken = access;
    _refreshToken = refresh;
  }

  void clearTokens() {
    _accessToken = null;
    _refreshToken = null;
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

  Map<String, String> _headers({bool jsonBody = false}) {
    return {
      'Accept': 'application/json',
      if (jsonBody) 'Content-Type': 'application/json',
      if (hasToken) 'Authorization': 'Bearer $_accessToken',
    };
  }

  Uri _buildUri(String endpoint, [Map<String, String>? queryParams]) {
    final cleanEndpoint = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final raw = '$_baseUrl$cleanEndpoint';
    final uri = Uri.parse(raw);
    if (queryParams == null || queryParams.isEmpty) return uri;
    return uri.replace(queryParameters: queryParams);
  }

  Future<bool>? _refreshing;
  Future<void> Function()? onExpired;
  Future<void> Function()? onRefreshed;

  Future<bool> _refresh(String token) async {
    try {
      final result = await postJson('/auth/refresh/', {'refresh': token});
      if (_refreshToken != token) return false;
      setTokens(
        access: result['access'] as String,
        refresh: result['refresh'] as String? ?? token,
      );
      await onRefreshed?.call();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode != 401 || _refreshToken != token) rethrow;
      clearTokens();
      await onExpired?.call();
      return false;
    }
  }

  Future<http.Response> _send(
    String endpoint,
    Future<http.Response> Function() request,
  ) async {
    final access = _accessToken;
    final token = _refreshToken;
    final origin = _baseUrl;
    try {
      final response = await request();
      if (response.statusCode != 401 ||
          token == null ||
          endpoint == '/auth/login/' ||
          endpoint == '/auth/refresh/' ||
          origin != _baseUrl ||
          token != _refreshToken) {
        return response;
      }
      if (access == _accessToken) {
        final pending = _refreshing ??= _refresh(token)
            .whenComplete(() => _refreshing = null);
        if (!await pending) return response;
      }
      if (origin != _baseUrl || !hasToken) return response;
      return await request();
    } on http.ClientException {
      throw const ApiException(
        0,
        'Cannot reach the server. Check your connection and API address.',
      );
    } on TimeoutException {
      throw const ApiException(
        0,
        'The server timed out. Check your connection and try again.',
      );
    }
  }

  String _extractError(http.Response response, String endpoint) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        if (decoded['detail'] != null) return '${decoded['detail']}';
        return decoded.entries.map((e) => '${e.key}: ${e.value}').join('; ');
      }
    } catch (_) {}
    return 'API Error (${response.statusCode}) on $endpoint';
  }

  Future<Map<String, dynamic>> getJson(
    String endpoint, [
    Map<String, String>? params,
  ]) async {
    final uri = _buildUri(endpoint, params);
    final response = await _send(
      endpoint,
      () => http
          .get(uri, headers: _headers())
          .timeout(const Duration(seconds: 25)),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(response.statusCode, _extractError(response, endpoint));
  }

  Future<Map<String, dynamic>> postJson(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final uri = _buildUri(endpoint);
    final response = await _send(
      endpoint,
      () => http
          .post(uri, headers: _headers(jsonBody: true), body: jsonEncode(body))
          .timeout(const Duration(seconds: 30)),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(response.statusCode, _extractError(response, endpoint));
  }

  Future<Map<String, dynamic>> patchJson(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final uri = _buildUri(endpoint);
    final response = await _send(
      endpoint,
      () => http
          .patch(uri, headers: _headers(jsonBody: true), body: jsonEncode(body))
          .timeout(const Duration(seconds: 25)),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(response.statusCode, _extractError(response, endpoint));
  }

  Future<Map<String, dynamic>> deleteJson(
    String endpoint, [
    Map<String, String>? params,
  ]) async {
    final uri = _buildUri(endpoint, params);
    final response = await _send(
      endpoint,
      () => http
          .delete(uri, headers: _headers())
          .timeout(const Duration(seconds: 25)),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.trim().isEmpty) return <String, dynamic>{};
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw ApiException(response.statusCode, _extractError(response, endpoint));
  }

  // ===========================================================================
  // Authentication & RBAC Endpoints
  // ===========================================================================

  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    final data = await postJson('/auth/login/', {
      'username': username,
      'password': password,
    });
    setTokens(
      access: data['access'] as String?,
      refresh: data['refresh'] as String?,
    );
    return data;
  }

  Future<Map<String, dynamic>> fetchDemoRoles() => getJson('/auth/demo-roles/');

  Future<Map<String, dynamic>> fetchCurrentUser() => getJson('/auth/me/');

  Future<Map<String, dynamic>> fetchUsers() => getJson('/users/');

  Future<Map<String, dynamic>> createUser(Map<String, dynamic> payload) =>
      postJson('/users/', payload);

  // ===========================================================================
  // Preserved Core v1 Endpoints
  // ===========================================================================

  Future<Map<String, dynamic>> fetchDashboardSummary({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return getJson('/dashboard/', {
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
    return getJson('/calendar/', {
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
    return getJson('/events/', {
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
    return getJson('/routes/', {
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
    return getJson('/fleet/', {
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
    return getJson('/recommendations/', {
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
    return getJson('/occupancy/', {'depot': depot, 'status': status});
  }

  Future<Map<String, dynamic>> simulateLiveOccupancy({
    required String depot,
    required String weather,
    String status = 'All',
  }) {
    return postJson('/occupancy/simulate/', {
      'depot': depot,
      'weather': weather,
      'status': status,
    });
  }

  Future<Map<String, dynamic>> fetchAlerts({
    required String depot,
    required String weather,
    int year = 2026,
    int month = 10,
  }) {
    return getJson('/alerts/', {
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
    return getJson('/reports/', {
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

  // ===========================================================================
  // v2 Dynamic Fleet Optimization, ML, Notifications, Approvals & Simulation
  // ===========================================================================

  Future<Map<String, dynamic>> fetchMLModels() => getJson('/ml/models/');

  Future<Map<String, dynamic>> retrainMLModels() =>
      postJson('/ml/retrain/', {});

  Future<Map<String, dynamic>> predictIntervalDemand(
    Map<String, dynamic> payload,
  ) => postJson('/ml/predict/', payload);

  Future<Map<String, dynamic>> fetchDemandBandRoutes({
    required String band,
    String depot = 'All',
    String weather = 'Normal',
    String timeSlot = 'FULL_DAY',
  }) {
    return getJson('/routes/demand-band/', {
      'band': band,
      'depot': depot,
      'weather': weather,
      'time_slot': timeSlot,
    });
  }

  Future<Map<String, dynamic>> fetchDatasetProvenance() =>
      getJson('/datasets/provenance/');

  Future<Map<String, dynamic>> uploadDataset(
    String name,
    Uint8List bytes, {
    required bool daily,
    bool dryRun = true,
    String sheet = '',
  }) async {
    final endpoint = daily ? '/daily/' : '/datasets/import/';
    final response = await _send(endpoint, () async {
      final request = http.MultipartRequest('POST', _buildUri(endpoint))
        ..headers.addAll(_headers())
        ..fields.addAll(
          daily
              ? {'action': 'upload'}
              : {'dry_run': dryRun.toString(), 'sheet_name': sheet},
        )
        ..files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: name),
        );
      return http.Response.fromStream(
        await request.send().timeout(const Duration(minutes: 2)),
      );
    });
    if (response.statusCode >= 400) {
      throw ApiException(
        response.statusCode,
        _extractError(response, endpoint),
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Uint8List> dailyReport(
    String kind,
    String format, [
    Map<String, String> filters = const {},
  ]) async {
    const endpoint = '/daily/';
    final response = await _send(
      endpoint,
      () => http
          .get(
            _buildUri(endpoint, {...filters, 'report': kind, 'export': format}),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 30)),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        response.statusCode,
        _extractError(response, endpoint),
      );
    }
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> fetchDatasetImportLogs() =>
      getJson('/datasets/import/');

  Future<Map<String, dynamic>> importCsvDataset({
    required String csvContent,
    required String fileName,
    String? depot,
    bool dryRun = false,
    bool skipDuplicates = true,
  }) {
    return postJson('/datasets/import/', {
      'csv_content': csvContent,
      'file_name': fileName,
      if (depot != null && depot.isNotEmpty) 'depot': depot,
      'dry_run': dryRun,
      'skip_duplicates': skipDuplicates,
    });
  }

  Future<Map<String, dynamic>> fetchMapOverview() =>
      getJson('/v2/map-overview/');

  Future<Map<String, dynamic>> fetchDepots() => getJson('/v2/depots/');

  Future<Map<String, dynamic>> createDepot(Map<String, dynamic> payload) =>
      postJson('/v2/depots/', payload);

  Future<Map<String, dynamic>> updateDepot(
    int depotId,
    Map<String, dynamic> payload,
  ) => patchJson('/v2/depots/$depotId/', payload);

  Future<Map<String, dynamic>> fetchBuses({
    String depot = 'All',
    String status = 'All',
    bool displacedOnly = false,
  }) {
    return getJson('/v2/buses/', {
      'depot': depot,
      'status': status,
      if (displacedOnly) 'displaced': 'true',
    });
  }

  Future<Map<String, dynamic>> createBus(Map<String, dynamic> payload) =>
      postJson('/v2/buses/', payload);

  Future<Map<String, dynamic>> updateBus(
    int busId,
    Map<String, dynamic> payload,
  ) => patchJson('/v2/buses/$busId/', payload);

  Future<Map<String, dynamic>> fetchManagedRoutes({
    String depot = 'All',
    String search = '',
  }) {
    return getJson('/v2/routes/', {
      'depot': depot,
      if (search.trim().isNotEmpty) 'search': search.trim(),
    });
  }

  Future<Map<String, dynamic>> createManagedRoute(
    Map<String, dynamic> payload,
  ) => postJson('/v2/routes/', payload);

  Future<Map<String, dynamic>> updateManagedRoute(
    int routeId,
    Map<String, dynamic> payload,
  ) => patchJson('/v2/routes/$routeId/', payload);

  Future<Map<String, dynamic>> fetchManagedEvents() => getJson('/v2/events/');

  Future<Map<String, dynamic>> createManagedEvent(
    Map<String, dynamic> payload,
  ) => postJson('/v2/events/', payload);

  Future<Map<String, dynamic>> updateManagedEvent(
    int eventId,
    Map<String, dynamic> payload,
  ) => patchJson('/v2/events/$eventId/', payload);

  Future<Map<String, dynamic>> fetchCrowdObservations() =>
      getJson('/v2/crowd/');

  Future<Map<String, dynamic>> reportCrowdObservation(
    Map<String, dynamic> payload,
  ) => postJson('/v2/crowd/', payload);

  Future<Map<String, dynamic>> fetchAllocationRecommendations() =>
      getJson('/v2/allocations/optimize/');

  Future<Map<String, dynamic>> runDynamicOptimization(
    Map<String, dynamic> payload,
  ) => postJson('/v2/allocations/optimize/', payload);

  Future<Map<String, dynamic>> fetchReallocationStatus() =>
      getJson('/v2/reallocation/evaluate/');

  Future<Map<String, dynamic>> triggerReallocationEvaluation(
    Map<String, dynamic> payload,
  ) => postJson('/v2/reallocation/evaluate/', payload);

  Future<Map<String, dynamic>> fetchTransfers({String status = 'ALL'}) =>
      getJson('/v2/transfers/', {'status': status});

  Future<Map<String, dynamic>> executeTransferAction(
    int transferId,
    Map<String, dynamic> payload,
  ) => postJson('/v2/transfers/$transferId/action/', payload);

  Future<Map<String, dynamic>> fetchDriverAssignments() =>
      getJson('/v2/driver/assignments/');

  Future<Map<String, dynamic>> updateDriverTripStatus({
    required int scheduleId,
    required String tripStatus,
  }) {
    return postJson('/v2/driver/assignments/', {
      'schedule_id': scheduleId,
      'trip_status': tripStatus,
    });
  }

  Future<Map<String, dynamic>> fetchNotifications({bool unreadOnly = false}) =>
      getJson('/v2/notifications/', {if (unreadOnly) 'unread_only': 'true'});

  Future<Map<String, dynamic>> markNotificationRead(int notificationId) =>
      postJson('/v2/notifications/$notificationId/read/', {});

  Future<Map<String, dynamic>> markAllNotificationsRead() =>
      postJson('/v2/notifications/read-all/', {});

  Future<Map<String, dynamic>> retryNotification(int notificationId) =>
      postJson('/v2/notifications/$notificationId/retry/', {});

  Future<Map<String, dynamic>> decideFromNotification(
    int notificationId,
    Map<String, dynamic> payload,
  ) => postJson('/v2/notifications/$notificationId/decision/', payload);

  Future<Map<String, dynamic>> fetchAllocationHistory() =>
      getJson('/v2/allocation-history/');

  Future<Map<String, dynamic>> fetchSimulationPresets() =>
      getJson('/v2/simulation/');

  Future<Map<String, dynamic>> runSimulation(Map<String, dynamic> payload) =>
      postJson('/v2/simulation/', payload);

  Future<Map<String, dynamic>> fetchSystemSettings() =>
      getJson('/v2/settings/');

  Future<Map<String, dynamic>> updateSystemSettings(
    Map<String, dynamic> payload,
  ) => patchJson('/v2/settings/', payload);

  // ===========================================================================
  // 2027 Event-Based Real-Time Intelligence Endpoints
  // ===========================================================================

  Future<Map<String, dynamic>> fetchEventIntelligenceCalendar([
    Map<String, String>? params,
  ]) => getJson('/v2/event-intelligence/calendar/', params);

  Future<Map<String, dynamic>> refreshEventIntelligenceFeed() =>
      postJson('/v2/event-intelligence/refresh/', {});

  Future<Map<String, dynamic>> createManualCalendarEvent(
    Map<String, dynamic> payload,
  ) => postJson('/v2/event-intelligence/manual-events/', payload);

  Future<Map<String, dynamic>> updateManualCalendarEvent(
    int eventId,
    Map<String, dynamic> payload,
  ) => patchJson('/v2/event-intelligence/manual-events/$eventId/', payload);

  Future<Map<String, dynamic>> deleteManualCalendarEvent(
    int eventId, {
    bool confirm = true,
  }) => deleteJson('/v2/event-intelligence/manual-events/$eventId/', {
    'confirm': confirm ? 'true' : 'false',
  });

  Future<Map<String, dynamic>> fetchEventAnalysis(
    Map<String, dynamic> payload,
  ) => postJson('/v2/event-intelligence/analysis/', payload);

  Future<Map<String, dynamic>> fetchAnnualCalendarImports() =>
      getJson('/v2/event-intelligence/import-calendar/');

  Future<Map<String, dynamic>> uploadAnnualCalendarWorkbook(
    String name,
    Uint8List bytes, {
    int targetYear = 2027,
  }) async {
    const endpoint = '/v2/event-intelligence/import-calendar/';
    final response = await _send(endpoint, () async {
      final request = http.MultipartRequest('POST', _buildUri(endpoint))
        ..headers.addAll(_headers())
        ..fields['target_year'] = '$targetYear'
        ..files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: name),
        );
      return http.Response.fromStream(
        await request.send().timeout(const Duration(minutes: 2)),
      );
    });
    if (response.statusCode >= 400) {
      throw ApiException(
        response.statusCode,
        _extractError(response, endpoint),
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateCanonicalCalendarEvent(
    int eventId,
    Map<String, dynamic> payload,
  ) => patchJson('/v2/event-intelligence/canonical-events/$eventId/', payload);

  Future<Map<String, dynamic>> proposeEventTransfer(
    Map<String, dynamic> payload,
  ) => postJson('/v2/event-intelligence/propose-transfer/', payload);

  Future<Uint8List> downloadEventAnalysisReport({
    String? series,
    int? canonicalEventId,
    int? manualEventId,
    required String depot,
    required String format,
    String? startDate,
    String? endDate,
    int minutes = 840,
    int duration = 90,
    int turnaround = 10,
    int lead = 60,
  }) async {
    const endpoint = '/v2/event-intelligence/analysis/';
    final params = <String, String>{
      if (series != null && series.isNotEmpty) 'series': series,
      if (canonicalEventId != null) 'canonical_event_id': '$canonicalEventId',
      if (manualEventId != null) 'manual_event_id': '$manualEventId',
      'depot': depot,
      if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
      if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
      'minutes': '$minutes',
      'duration': '$duration',
      'turnaround': '$turnaround',
      'lead': '$lead',
      'export': format,
    };
    final response = await _send(
      endpoint,
      () => http
          .get(_buildUri(endpoint, params), headers: _headers())
          .timeout(const Duration(seconds: 30)),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        response.statusCode,
        _extractError(response, endpoint),
      );
    }
    return response.bodyBytes;
  }
}
