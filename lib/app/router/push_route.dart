import 'package:evasion/app/router/app_routes.dart';

/// Where tapping a push notification holding [data] leads, as `send-push`
/// fills it, or null to only open the app: for a kind this version of the
/// app does not know, or data missing.
///
/// Every kind `send-push` pushes today is listed. Until the screens of
/// notifications, matches and events exist, some lead to the closest tab.
String? routeForPush(Map<String, String> data) => switch (data['type']) {
  'message' => switch (data['conversation_id']) {
    final id? when id.isNotEmpty => AppRoutes.conversation(id),
    _ => AppRoutes.messages,
  },
  // Only given when the user may see the person.
  'match' => switch (data['other_user_id']) {
    final id? when id.isNotEmpty => AppRoutes.friendProfile(id),
    _ => AppRoutes.messages,
  },
  // Their chats are in the messages tab.
  'event_request' ||
  'event_accepted' ||
  'event_changed' ||
  'event_cancelled' ||
  'event_handed_over' ||
  'event_taken_down' ||
  'group_invited' ||
  'group_handed_over' => AppRoutes.messages,
  // The post is gone.
  'post_taken_down' => AppRoutes.map,
  _ => null,
};
