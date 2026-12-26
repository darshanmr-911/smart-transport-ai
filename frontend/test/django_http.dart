// Executed by backend/verify_flutter.py against a disposable loopback server.
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';

void main() {
  test(
    'Flutter signs in, refreshes, loads operations and previews a match',
    () async {
      const port = int.fromEnvironment('STA_TEST_PORT');
      expect(port, greaterThan(0));
      final api = ApiService(baseUrl: 'http://127.0.0.1:$port/api');
      await api.login(
        username: 'superadmin',
        password: 'local-integration-only',
      );
      api.setTokens(access: 'expired', refresh: api.refreshToken);
      expect((await api.fetchCurrentUser())['role'], 'SUPER_ADMIN');
      expect(
        (await api.fetchDashboardSummary(
          depot: 'All',
          weather: 'Normal',
        ))['kpis'],
        isNotEmpty,
      );
      expect((await api.fetchMapOverview())['route_corridors'], isNotEmpty);
      for (final load in [
        api.fetchDepots,
        () => api.fetchBuses(),
        () => api.fetchManagedRoutes(),
        api.fetchManagedEvents,
        api.fetchAllocationRecommendations,
        api.fetchReallocationStatus,
        api.fetchAllocationHistory,
        api.fetchDatasetProvenance,
        api.fetchDatasetImportLogs,
        api.fetchSystemSettings,
        api.fetchSimulationPresets,
      ]) {
        expect(await load(), isNotEmpty);
      }
      final before = await api.fetchNotifications();
      final result = await api.runSimulation({'preset': 'rcb_match'});
      expect(result['kpis']['bus_shortage'], 25);
      expect(result['operational_records_modified'], false);
      expect(
        (await api.fetchNotifications())['total_count'],
        before['total_count'],
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
