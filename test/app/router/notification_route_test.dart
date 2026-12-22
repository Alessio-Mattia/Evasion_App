import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/app/router/notification_route.dart';
import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AppNotification notification(
    NotificationKind kind, {
    String? userId,
    String? groupId,
  }) => AppNotification(
    id: 'n1',
    kind: kind,
    createdAt: DateTime.utc(2026, 12, 21),
    userId: userId,
    groupId: groupId,
  );

  test('a match opens the profile of the person, over the matches', () {
    expect(
      routeForNotification(notification(NotificationKind.match, userId: 'noe')),
      AppRoutes.likeProfile('noe'),
    );
  });

  test('a cancelled match leads nowhere', () {
    expect(
      routeForNotification(
        notification(NotificationKind.matchCancelled, userId: 'noe'),
      ),
      isNull,
    );
  });

  test('an event or a group still there opens the messages', () {
    for (final kind in [
      NotificationKind.eventRequest,
      NotificationKind.eventAccepted,
      NotificationKind.eventChanged,
      NotificationKind.eventHandedOver,
      NotificationKind.groupHandedOver,
    ]) {
      expect(
        routeForNotification(notification(kind, groupId: 'g1')),
        AppRoutes.messages,
        reason: kind.code,
      );
    }
  });

  test('an invitation to a group opens the private conversations', () {
    expect(
      routeForNotification(
        notification(NotificationKind.groupInvited, groupId: 'g1'),
      ),
      AppRoutes.groupInvitations,
    );
  });

  test('an event or a group gone, or left, leads nowhere', () {
    expect(
      routeForNotification(notification(NotificationKind.eventCancelled)),
      isNull,
    );
    expect(
      routeForNotification(
        notification(NotificationKind.eventRemoved, groupId: 'g1'),
      ),
      isNull,
    );
    expect(
      routeForNotification(
        notification(NotificationKind.groupRemoved, groupId: 'g1'),
      ),
      isNull,
    );
  });

  test('a post taken down leads nowhere: it is gone', () {
    expect(
      routeForNotification(notification(NotificationKind.postTakenDown)),
      isNull,
    );
  });
}
