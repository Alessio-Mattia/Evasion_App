import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:evasion/features/notifications/presentation/notification_tile.dart';
import 'package:evasion/features/notifications/presentation/notifications_button.dart';
import 'package:evasion/features/notifications/presentation/notifications_screen.dart';
import 'package:evasion/features/posts/presentation/map/posts_map_screen.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_notifications_repository.dart';
import '../../../helpers/fake_push_messaging.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeNotificationsRepository notifications;

  setUp(() {
    notifications = FakeNotificationsRepository()
      ..notifications = [
        testNotification(id: 'n3', name: 'Léa'),
        AppNotification(
          id: 'n2',
          kind: NotificationKind.eventCancelled,
          createdAt: DateTime.utc(2026, 11, 27, 12),
          groupTitle: 'Pique-nique',
        ),
        testNotification(
          id: 'n1',
          kind: NotificationKind.matchCancelled,
          name: 'Tom',
          readAt: DateTime.utc(2026, 11, 28),
        ),
      ];
  });

  Finder bellCount(String count) => find.descendant(
    of: find.byType(NotificationsButton),
    matching: find.text(count),
  );

  Finder dots() => find.descendant(
    of: find.byType(NotificationTile),
    matching: find.byType(Badge),
  );

  Future<void> openNotifications(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
  }

  testWidgets('the bell on the map counts the unread notifications; opening '
      'them marks them read, their dot staying meanwhile', (tester) async {
    await pumpEvasionApp(tester, notifications: notifications);
    expect(bellCount('2'), findsOneWidget);

    await openNotifications(tester);
    expect(find.byType(NotificationsScreen), findsOneWidget);
    expect(find.byType(NotificationTile), findsNWidgets(3));
    expect(find.textContaining('Léa'), findsOneWidget);
    expect(find.text('« Pique-nique » a été annulé'), findsOneWidget);
    expect(dots(), findsNWidgets(2));
    expect(notifications.notifications.where((n) => n.readAt == null), isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PostsMapScreen), findsOneWidget);
    expect(bellCount('2'), findsNothing);
  });

  testWidgets('a match opens the profile of the person; what is gone cannot '
      'be opened', (tester) async {
    await pumpEvasionApp(tester, notifications: notifications);
    await openNotifications(tester);

    ListTile tile(String text) => tester.widget<ListTile>(
      find.ancestor(
        of: find.textContaining(text),
        matching: find.byType(ListTile),
      ),
    );
    expect(tile('Pique-nique').onTap, isNull);
    expect(tile('Tom').onTap, isNull);

    await tester.tap(find.textContaining('Léa'));
    await tester.pumpAndSettle();
    expect(find.byType(OtherProfileScreen), findsOneWidget);
  });

  testWidgets('without notifications, the screen says so', (tester) async {
    notifications.notifications = [];
    await pumpEvasionApp(tester, notifications: notifications);
    await openNotifications(tester);

    expect(find.text("Aucune notification pour l'instant"), findsOneWidget);
  });

  testWidgets('a failure to load can be retried', (tester) async {
    notifications.failure = const NetworkFailure();
    await pumpEvasionApp(tester, notifications: notifications);
    await openNotifications(tester);
    expect(find.byType(NotificationTile), findsNothing);

    notifications.failure = null;
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationTile), findsNWidgets(3));
  });

  testWidgets('a push arriving while the app is open updates the bell, '
      'unless it is a message', (tester) async {
    final push = FakePushMessaging();
    await pumpEvasionApp(tester, notifications: notifications, push: push);
    expect(bellCount('2'), findsOneWidget);
    notifications.notifications = [
      testNotification(id: 'n4', name: 'Sam'),
      ...notifications.notifications,
    ];

    push.receive({'type': 'message', 'conversation_id': 'c1'});
    await tester.pumpAndSettle();
    expect(bellCount('2'), findsOneWidget);

    push.receive({'type': 'match', 'other_user_id': 'user-n4'});
    await tester.pumpAndSettle();
    expect(bellCount('3'), findsOneWidget);
  });
}
