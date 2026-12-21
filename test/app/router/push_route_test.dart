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
      AppRoutes.friendProfile('noe'),
    );
  });

  test('a match without the person opens the messages', () {
    expect(
      routeForPush({'type': 'match', 'notification_id': 'n1'}),
      AppRoutes.messages,
    );
  });

  test('every event and group notification opens the messages', () {
    for (final type in [
      'event_request',
      'event_accepted',
      'event_changed',
      'event_cancelled',
      'event_handed_over',
      'event_taken_down',
      'group_invited',
      'group_handed_over',
    ]) {
      expect(
        routeForPush({'type': type, 'notification_id': 'n1', 'group_id': 'g1'}),
        AppRoutes.messages,
        reason: type,
      );
    }
  });

  test('a post taken down opens the map', () {
    expect(
      routeForPush({'type': 'post_taken_down', 'notification_id': 'n1'}),
      AppRoutes.map,
    );
  });

  test('an unknown kind, or none, only opens the app', () {
    expect(routeForPush({'type': 'post_expiring_soon'}), isNull);
    expect(routeForPush({}), isNull);
  });
}
