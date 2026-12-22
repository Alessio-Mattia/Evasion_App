import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/app/router/push_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a message opens its conversation', () {
    expect(
      routeForPush({
        'type': 'message',
        'conversation_id': 'c1',
        'group_id': 'g1',
        'group_kind': 'event',
      }),
      AppRoutes.conversation('c1'),
    );
  });

  test('a message without its conversation opens the messages', () {
    expect(routeForPush({'type': 'message'}), AppRoutes.messages);
    expect(
      routeForPush({'type': 'message', 'conversation_id': ''}),
      AppRoutes.messages,
    );
  });

  test('a match opens the profile of the person', () {
    expect(
      routeForPush({
        'type': 'match',
        'notification_id': 'n1',
        'other_user_id': 'noe',
      }),
      AppRoutes.likeProfile('noe'),
    );
  });

  test('a match without the person opens the matches', () {
    expect(
      routeForPush({'type': 'match', 'notification_id': 'n1'}),
      AppRoutes.likes,
    );
  });

  test('every event, group and post notification opens the notifications', () {
    for (final type in [
      'event_request',
      'event_accepted',
      'event_changed',
      'event_cancelled',
      'event_handed_over',
      'event_taken_down',
      'group_handed_over',
      'post_taken_down',
    ]) {
      expect(
        routeForPush({'type': type, 'notification_id': 'n1', 'group_id': 'g1'}),
        AppRoutes.notifications,
        reason: type,
      );
    }
  });

  test('an invitation to a group opens the private conversations', () {
    expect(
      routeForPush({'type': 'group_invited', 'group_id': 'g1'}),
      AppRoutes.groupInvitations,
    );
  });

  test('only the pushes kept as notifications change them', () {
    expect(isNotificationPush('match'), isTrue);
    expect(isNotificationPush('event_cancelled'), isTrue);
    expect(isNotificationPush('message'), isFalse);
    expect(isNotificationPush('post_expiring_soon'), isFalse);
    expect(isNotificationPush(null), isFalse);
  });

  test('an unknown kind, or none, only opens the app', () {
    expect(routeForPush({'type': 'post_expiring_soon'}), isNull);
    expect(routeForPush({}), isNull);
  });
}
