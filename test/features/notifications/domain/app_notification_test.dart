import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row([Map<String, dynamic> changes = const {}]) => {
  'id': 'notification-1',
  'kind': 'match',
  'user_id': 'user-2',
  'display_name': 'Noah',
  'avatar_path': 'user-2/a.jpg',
  'created_at': '2026-11-27T14:00:00+00:00',
  'read_at': null,
  ...changes,
};

void main() {
  test('reads a match notification', () {
    final notification = notificationFromRow(row())!;

    expect(notification.kind, NotificationKind.match);
    expect(notification.userId, 'user-2');
    expect(notification.displayName, 'Noah');
    expect(notification.createdAt, DateTime.utc(2026, 11, 27, 14));
    expect(notification.readAt, isNull);
  });

  test('reads a cancelled match, already read', () {
    final notification = notificationFromRow(
      row({'kind': 'match_cancelled', 'read_at': '2026-11-27T15:00:00+00:00'}),
    )!;

    expect(notification.kind, NotificationKind.matchCancelled);
    expect(notification.readAt, DateTime.utc(2026, 11, 27, 15));
  });

  test('reads the event of a notification about an event', () {
    final accepted = notificationFromRow(
      row({
        'kind': 'event_accepted',
        'group_id': 'event-1',
        'group_title': 'Dîner',
      }),
    )!;
    expect(accepted.kind, NotificationKind.eventAccepted);
    expect((accepted.groupId, accepted.groupTitle), ('event-1', 'Dîner'));

    // A cancelled event is deleted: only its title remains.
    final cancelled = notificationFromRow(
      row({'kind': 'event_cancelled', 'group_title': 'Dîner'}),
    )!;
    expect(cancelled.kind, NotificationKind.eventCancelled);
    expect((cancelled.groupId, cancelled.groupTitle), (null, 'Dîner'));
  });

  test('knows every kind about events', () {
    for (final code in [
      'event_request',
      'event_accepted',
      'event_changed',
      'event_cancelled',
      'event_removed',
      'event_blocked_member_joined',
      'event_handed_over',
      'event_taken_down',
    ]) {
      expect(NotificationKind.fromCode(code)?.code, code);
      expect(NotificationKind.fromCode(code)!.isAboutEvent, isTrue);
    }
    expect(NotificationKind.match.isAboutEvent, isFalse);
  });

  test('reads the kinds about private groups', () {
    for (final code in [
      'group_invited',
      'group_removed',
      'group_blocked_member_joined',
      'group_handed_over',
    ]) {
      expect(NotificationKind.fromCode(code)?.code, code);
      expect(NotificationKind.fromCode(code)!.isAboutPrivateGroup, isTrue);
      expect(NotificationKind.fromCode(code)!.isAboutEvent, isFalse);
    }
    expect(NotificationKind.eventRemoved.isAboutPrivateGroup, isFalse);
  });

  test('keeps a notification about a group without a person', () {
    final notification = notificationFromRow(
      row({
        'kind': 'group_handed_over',
        'user_id': null,
        'display_name': null,
        'avatar_path': null,
        'group_id': 'group-1',
        'group_title': 'Révisions',
      }),
    )!;

    expect(notification.kind, NotificationKind.groupHandedOver);
    expect(notification.groupTitle, 'Révisions');
  });

  test('keeps a notification about an event without a person', () {
    final notification = notificationFromRow(
      row({
        'kind': 'event_blocked_member_joined',
        'user_id': null,
        'display_name': null,
        'avatar_path': null,
        'group_id': 'event-1',
        'group_title': 'Pique-nique',
      }),
    )!;

    expect(notification.kind, NotificationKind.eventBlockedMemberJoined);
    expect((notification.userId, notification.displayName), (null, null));
    expect(notification.groupTitle, 'Pique-nique');
  });

  test('reads why an event was taken down', () {
    AppNotification takenDown(String reason) => notificationFromRow(
      row({
        'kind': 'event_taken_down',
        'user_id': null,
        'display_name': null,
        'avatar_path': null,
        'group_title': 'Dîner',
        'reason': reason,
      }),
    )!;

    final notification = takenDown('discrimination');
    expect(notification.kind, NotificationKind.eventTakenDown);
    expect(notification.groupTitle, 'Dîner');
    expect(notification.removalReason, RemovalReason.discrimination);

    for (final reason in RemovalReason.values) {
      expect(takenDown(reason.code).removalReason, reason);
    }
    // Added to the server after this version of the app.
    expect(takenDown('new').removalReason, RemovalReason.rules);
    expect(notificationFromRow(row())!.removalReason, isNull);
  });

  test('reads why a post was taken down, and which one', () {
    final notification = notificationFromRow(
      row({
        'kind': 'post_taken_down',
        'user_id': null,
        'display_name': null,
        'avatar_path': null,
        'reason': 'spam',
        'post_created_at': '2026-12-08T14:00:00+00:00',
      }),
    )!;

    expect(notification.kind, NotificationKind.postTakenDown);
    expect(notification.removalReason, RemovalReason.spam);
    expect(notification.postCreatedAt, DateTime.utc(2026, 12, 8, 14));
    expect(NotificationKind.postTakenDown.isAboutPost, isTrue);
    expect(NotificationKind.eventTakenDown.isAboutPost, isFalse);
  });

  test('skips a match without a person', () {
    expect(
      notificationFromRow(row({'user_id': null, 'display_name': null})),
      isNull,
    );
  });

  test('skips a kind this app does not know', () {
    expect(notificationFromRow(row({'kind': 'new_message'})), isNull);
  });
}
