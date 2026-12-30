import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:smart_transport_ai/core/theme/app_theme.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';
import 'package:smart_transport_ai/providers/transport_provider.dart';
import 'package:smart_transport_ai/screens/transfer_approval_screen.dart';

class _AdminProvider extends TransportProvider {
  _AdminProvider(ApiService api) : super(apiService: api, autoFetchOnInit: false);

  @override
  bool get isSuperAdmin => true;

  @override
  bool get isManagerOrAdmin => true;
}

class _StubTransferApi extends ApiService {
  _StubTransferApi({
    this.transfers = const [],
    this.totalCount,
    this.errorToThrow,
  });

  final List<Map<String, dynamic>> transfers;
  final int? totalCount;
  final Object? errorToThrow;

  final List<String> requestedStatuses = [];
  final List<Map<String, dynamic>> submittedActions = [];

  @override
  Future<Map<String, dynamic>> fetchTransfers({String status = 'ALL'}) async {
    requestedStatuses.add(status);
    if (errorToThrow != null) throw errorToThrow!;
    final effectiveTotal = totalCount ?? transfers.length;
    final filtered = status == 'ALL'
        ? transfers
        : transfers.where((t) {
            final st = '${t['lifecycle_status']}';
            if (status == 'PENDING_APPROVAL') {
              return st == 'PENDING_APPROVAL' || st == 'PROPOSED';
            }
            return st == status;
          }).toList();
    return {
      'count': filtered.length,
      'total_count': effectiveTotal,
      'status_counts': {
        'ALL': effectiveTotal,
        'PENDING_APPROVAL': transfers
            .where((t) => t['lifecycle_status'] == 'PENDING_APPROVAL')
            .length,
        'APPROVED': transfers
            .where((t) => t['lifecycle_status'] == 'APPROVED')
            .length,
        'DISPATCHED': transfers
            .where((t) => t['lifecycle_status'] == 'DISPATCHED')
            .length,
        'IN_TRANSIT': 0,
        'ARRIVED': 0,
        'ACTIVE': 0,
        'RETURNED': 0,
        'REJECTED': 0,
      },
      'transfers': filtered,
    };
  }

  @override
  Future<Map<String, dynamic>> executeTransferAction(
    int transferId,
    Map<String, dynamic> payload,
  ) async {
    submittedActions.add({'id': transferId, ...payload});
    return {'transfer': transfers.first};
  }
}

Map<String, dynamic> _sampleTransfer({
  int id = 1,
  String code = 'TRF-2027-001',
  String status = 'PENDING_APPROVAL',
  int busesApproved = 0,
}) {
  return {
    'id': id,
    'transfer_code': code,
    'event_name': 'Kengal Anjaneya Swamy Festival',
    'source_depot_name': 'Harohalli',
    'destination_depot_name': 'Ramanagara',
    'destination_label': 'Kengal — Ramanagara',
    'buses_count': 4,
    'buses_requested': 4,
    'buses_approved': busesApproved,
    'predicted_demand': 2400,
    'existing_buses_snapshot': 20,
    'required_buses_snapshot': 24,
    'capacity_shortage_buses': 4,
    'capacity_shortage_pax': 1400,
    'distance_km': 26.5,
    'estimated_travel_mins': 42,
    'delay_mins': 0,
    'estimated_cost_inr': 3180,
    'priority': 'HIGH',
    'lifecycle_status': status,
    'provenance': 'ESTIMATED_DATA',
    'provenance_label': 'Estimated Event Scenario (Synthetic-Trained)',
    'reason': '[AI-Estimated Scenario] Shortage of 4 buses at Ramanagara.',
    'source_approved': busesApproved > 0,
    'destination_approved': busesApproved > 0,
    'regional_approved': false,
    'requires_regional_approval': false,
    'assigned_bus_numbers': ['KA-42-F-101', 'KA-42-F-102'],
    'created_at': '2026-12-30T19:00:00+05:30',
    'approvals': [
      {
        'approver': 'harohalli_mgr',
        'role': 'DEPOT_MANAGER',
        'stage': 'SOURCE_DEPOT',
        'action': 'APPROVE',
        'comments': 'Spare buses verified.',
        'decided_at': '2026-12-30T19:15:00+05:30',
      },
    ],
  };
}

void main() {
  testWidgets(
    'Empty transfer list aligns directly under AppBar with exact message, mobile title, and 3 action buttons',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _StubTransferApi();
      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          create: (_) => _AdminProvider(api),
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const TransferApprovalScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Responsive mobile title
      expect(find.text('Transfer Approvals'), findsOneWidget);

      // Summary sits directly below the AppBar (top < 140px, NOT centered vertically!)
      final summaryTop = tester.getTopLeft(find.text('Total Transfers')).dy;
      expect(summaryTop, lessThan(140));

      // Exact empty-state copy & 3 functional buttons
      expect(
        find.text(
          'No transfer proposals available. Run fleet optimization or report a crowd surge to generate transfer recommendations.',
        ),
        findsOneWidget,
      );
      expect(find.text('Run Allocation Engine'), findsOneWidget);
      expect(find.text('Report Crowd Surge'), findsOneWidget);
      expect(find.text('Refresh Transfers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Filter-specific empty state offers Show All Transfers and refreshes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _StubTransferApi(
        transfers: [_sampleTransfer(status: 'PENDING_APPROVAL')],
        totalCount: 1,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          create: (_) => _AdminProvider(api),
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const TransferApprovalScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Full desktop title
      expect(find.text('Manager Approval & Transfer Tracking'), findsOneWidget);

      await tester.tap(find.text('Approved (0)'));
      await tester.pumpAndSettle();
      expect(api.requestedStatuses.last, 'APPROVED');
      expect(find.text('No Approved Transfers'), findsOneWidget);
      expect(find.text('Show All Transfers'), findsOneWidget);

      await tester.tap(find.text('Show All Transfers'));
      await tester.pumpAndSettle();
      expect(api.requestedStatuses.last, 'ALL');
      expect(find.text('TRF-2027-001'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Populated transfer cards display all required fields, approval history, actions, Light/Dark contrast, and zero overflow',
    (tester) async {
      for (final (size, theme) in [
        (const Size(360, 800), AppTheme.lightTheme()),
        (const Size(390, 844), AppTheme.darkTheme()),
        (const Size(1280, 900), AppTheme.darkTheme()),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final api = _StubTransferApi(
          transfers: [
            _sampleTransfer(id: 1, code: 'TRF-2027-001', status: 'PENDING_APPROVAL'),
            _sampleTransfer(id: 2, code: 'TRF-2027-002', status: 'APPROVED', busesApproved: 4),
          ],
        );
        await tester.pumpWidget(
          ChangeNotifierProvider<TransportProvider>(
            key: ValueKey('${size.width}-${theme.brightness}'),
            create: (_) => _AdminProvider(api),
            child: MaterialApp(
              theme: theme,
              home: const TransferApprovalScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('TRF-2027-001'), findsOneWidget);
        expect(find.text('Harohalli → Kengal — Ramanagara'), findsWidgets);
        expect(find.textContaining('Kengal Anjaneya Swamy Festival'), findsWidgets);
        expect(find.textContaining('Estimated Event Scenario'), findsWidgets);
        expect(find.text('Pending Approval (1)'), findsOneWidget);
        expect(find.text('Approved (1)'), findsOneWidget);
        expect(find.text('Approval History (1)'), findsWidgets);
        expect(find.text('Approve All Stages'), findsOneWidget);
        expect(find.text('Dispatch Buses'), findsOneWidget);

        // Expand approval history
        final histTile = find.text('Approval History (1)').first;
        await tester.ensureVisible(histTile);
        await tester.tap(histTile);
        await tester.pumpAndSettle();
        expect(find.textContaining('harohalli_mgr'), findsWidgets);

        expect(tester.takeException(), isNull);
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  testWidgets(
    'Distinguishes permission error (403) and connection failure states',
    (tester) async {
      final permApi = _StubTransferApi(
        errorToThrow: Exception('HTTP 403 Forbidden: Manager role required'),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          create: (_) => _AdminProvider(permApi),
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const TransferApprovalScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Permission Required'), findsOneWidget);

      final netApi = _StubTransferApi(
        errorToThrow: Exception('SocketException: Connection refused'),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<TransportProvider>(
          key: const ValueKey('net'),
          create: (_) => _AdminProvider(netApi),
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const TransferApprovalScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unable to Connect to Transfer API'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    },
  );
}
