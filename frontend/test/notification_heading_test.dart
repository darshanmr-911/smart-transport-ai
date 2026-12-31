import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_transport_ai/screens/notification_center_screen.dart';
import 'package:smart_transport_ai/core/widgets/status_badge.dart';

void main() {
  testWidgets('Badges leave the notification title full width on phones', (
    tester,
  ) async {
    const title = 'Transfer recommended from Harohalli to Ramanagara';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: NotificationHeading(
              isRead: false,
              notification: {
                'title': title,
                'priority_level': 'HIGH',
                'approval_status': 'PENDING_APPROVAL',
              },
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.text(title)).width, greaterThan(260));
    for (final badge in find.byType(StatusBadge).evaluate()) {
      expect(
        (badge.renderObject as RenderBox).localToGlobal(Offset.zero).dy,
        greaterThan(tester.getBottomLeft(find.text(title)).dy),
      );
    }
    expect(tester.takeException(), isNull);
  });
}
