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
        final cal = await api.fetchEventIntelligenceCalendar();
        expect(cal['counts']['historical_total'], 48);
        expect(
          (cal['confirmed_upcoming'] as List).any(
            (e) => (e as Map)['series'] == sampleSeries['series'],
          ),
          isTrue,
        );
        expect((cal['ai_estimated'] as List), isNotEmpty);
        expect(
          cal['ksrtc_unavailable_message'],
          'Live KSRTC integration is currently unavailable. Displayed '
          'operational information is based on historical records, estimates, '
          'or simulations.',
        );
        final refresh = await api.refreshEventIntelligenceFeed();
        expect(refresh['connection_status'], 'DATA_UNAVAILABLE');
        final created = await api.createManualCalendarEvent({
          'name': 'Loopback Test Gathering',
          'event_type': 'Cultural',
          'location_name': 'Ramanagara',
          'start_date': '2027-06-15',
          'end_date': '2027-06-16',
          'depots': ['RMN'],
          'verification_status': 'UNCONFIRMED',
        });
        final manualId = (created['id'] as num).toInt();
        final edited = await api.updateManualCalendarEvent(manualId, {
          'start_date': '2027-06-20',
          'end_date': '2027-06-21',
        });
        expect((edited['previous_dates'] as List), hasLength(1));
        final archived = await api.updateManualCalendarEvent(manualId, {
          'is_archived': true,
        });
        expect(archived['is_archived'], isTrue);
        final restored = await api.updateManualCalendarEvent(manualId, {
          'is_archived': false,
        });
        expect(restored['is_archived'], isFalse);
        await api.deleteManualCalendarEvent(manualId, confirm: true);
        final analysis = await api.fetchEventAnalysis({
          'series': sampleSeries['series'],
          'depot': sampleDepot,
          'start_date': '2027-04-12',
          'end_date': '2027-04-13',
        });
        expect(analysis['normal_daily_demand'], isNotNull);
        expect(analysis['predicted_event_daily_demand'], isNotNull);
        expect((analysis['provenance'] as List), isNotEmpty);
        for (final fmt in ['pdf', 'xlsx']) {
          final bytes = await api.downloadEventAnalysisReport(
            series: '${sampleSeries['series']}',
            depot: sampleDepot,
            format: fmt,
            startDate: '2027-04-12',
            endDate: '2027-04-13',
          );
          expect(
            String.fromCharCodes(bytes.take(2)),
            fmt == 'pdf' ? '%P' : 'PK',
          );
        }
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
        final impBefore = await api.fetchAnnualCalendarImports();
        expect(impBefore['imports'], isA<List>());
        final annualPath = Platform.environment['STA_ANNUAL_CALENDAR'];
        if (annualPath != null) {
          final importedCal = await api.uploadAnnualCalendarWorkbook(
            'annual_calendar.xlsx',
            await File(annualPath).readAsBytes(),
          );
          expect(importedCal['monthly_entries_count'], 48);
          expect(importedCal['extracted_events_count'], 144);
          expect(importedCal['unique_events_count'], 49);
          expect((importedCal['discrepancies'] as List), hasLength(1));
          expect(
            ((importedCal['discrepancies'] as List).first as Map)['row_number'],
            29,
          );
          final calBoth = await api.fetchEventIntelligenceCalendar({
            'depot': 'BOTH',
          });
          expect((calBoth['month_counts'] as Map), hasLength(12));
          expect((calBoth['depot_counts'] as Map), isNotEmpty);
          expect((calBoth['confirmed_upcoming'] as List), isNotEmpty);
          final estList = (calBoth['ai_estimated'] as List).cast<Map>();
          expect(estList, isNotEmpty);
          final sampleEst = estList.firstWhere(
            (e) => e['record_kind'] == 'canonical_event',
          );
          final cid = (sampleEst['id'] as num).toInt();
          final canonicalAnalysis = await api.fetchEventAnalysis({
            'canonical_event_id': cid,
            'depot': 'HRH',
            'start_date': '2027-02-14',
            'end_date': '2027-02-14',
          });
          expect(canonicalAnalysis['normal_daily_demand'], isNotNull);
          expect(canonicalAnalysis['available_buses'], isA<int>());
          expect(
            (canonicalAnalysis['depot_breakdown'] as Map).keys,
            containsAll(['HRH', 'RMN']),
          );
          expect(canonicalAnalysis['monthly_historical_context'], isA<List>());
          for (final fmt in ['pdf', 'xlsx']) {
            final bytes = await api.downloadEventAnalysisReport(
              canonicalEventId: cid,
              depot: 'HRH',
              format: fmt,
              startDate: '2027-02-14',
              endDate: '2027-02-14',
            );
            expect(
              String.fromCharCodes(bytes.take(2)),
              fmt == 'pdf' ? '%P' : 'PK',
            );
          }
          final confirmedEv = await api.updateCanonicalCalendarEvent(cid, {
            'verification_status': 'CONFIRMED',
            'confirmed_start_date': '2027-02-14',
            'confirmed_end_date': '2027-02-15',
            'verification_source': 'Loopback Official Test Notice',
            'verification_url': 'https://example.gov.in/test-2027',
          });
          expect(confirmedEv['verification_status'], 'CONFIRMED');
          expect((confirmedEv['previous_dates'] as List), isNotEmpty);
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
