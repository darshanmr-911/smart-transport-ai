// Executed by backend/verify_flutter.py against a disposable loopback server.
import 'dart:io';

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
      final path = Platform.environment['STA_DAILY_PACK'];
      if (path != null) {
        final imported = await api.uploadDataset(
          'daily.xlsx',
          await File(path).readAsBytes(),
          daily: true,
        );
        final model = await api.postJson('/daily/', {
          'action': 'train',
          'dataset': imported['dataset'],
        });
        final snapshot = await api.getJson('/daily/');
        expect(snapshot['active']['version'], model['version']);
        expect(snapshot['status']['state'], 'Completed');
        final r = snapshot['routes'].first;
        final day = DateTime.parse(model['end'])
            .add(const Duration(days: 1))
            .toIso8601String()
            .split('T')
            .first;
        final args = {
          'date': day,
          'minutes': '840',
          'duration': '90',
          'turnaround': '10',
          'lead': '60',
        };
        final pred = await api.postJson('/daily/', {
          ...args,
          'action': 'forecast',
          'depot': r['depot'],
          'schedule': r['schedule'],
          'trips': r['trips'],
          'seats': r['seats'],
          'available': 0,
        });
        expect(pred['version'], model['version']);
        expect(pred['shakthi'] + pred['paid'], pred['passengers']);
        final evidence = (snapshot['evidence'] as List?) ?? [];
        expect(evidence, isNotEmpty);
        final sampleSeries = evidence.first as Map<String, dynamic>;
        final review = await api.postJson('/daily/', {
          'action': 'review_event',
          'series': sampleSeries['series'],
          'year': 2027,
          'verification': 'Confirmed',
          'start': '2027-04-12',
          'end': '2027-04-13',
          'source': 'Loopback Integration Test Gazette',
          'url': 'https://example.gov.in/loopback-2027',
        });
        expect(review['revision'], 1);
        final sampleDepot = ((sampleSeries['depots'] as List?)?.first ?? 'HRH')
            .toString();
        final surgePlan = await api.postJson('/daily/', {
          'action': 'event_plan',
          'series': sampleSeries['series'],
          'depot': sampleDepot,
          'start': '2027-04-12',
          'end': '2027-04-13',
          'minutes': 840,
          'duration': 90,
          'turnaround': 10,
          'lead': 60,
        });
        expect(surgePlan['read_only'], isTrue);
        expect(surgePlan['latest_review']['verification'], 'Confirmed');
        final plan = await api.postJson('/daily/', {
          ...args,
          'action': 'network',
        });
        expect(plan['depots'], hasLength(2));
        for (final kind in [
          'events',
          'event_evidence',
          'training',
          'backtest',
          'comparison',
          'validation',
          'routes',
          'yearly',
          'monthly',
          'depot',
          'recommendations',
          'transfers',
          'fleet',
        ]) {
          final preview = await api.getJson('/daily/', {
            ...args,
            'report': kind,
          });
          expect(preview['rows'], isNotEmpty);
          for (final fmt in ['pdf', 'xlsx']) {
            final bytes = await api.dailyReport(kind, fmt, args);
            expect(
              String.fromCharCodes(bytes.take(2)),
              fmt == 'pdf' ? '%P' : 'PK',
            );
          }
        }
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
