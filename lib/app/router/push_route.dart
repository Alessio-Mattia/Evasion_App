import 'package:evasion/app/router/app_routes.dart';

/// Where tapping a push notification holding [data] leads, as `send-push`
/// fills it, or null to only open the app: for a kind this version of the
/// app does not know, or data missing.
///
/// Every kind `send-push` pushes today is listed. Until the screens of
/// events exist, those about events, groups and posts lead to the
/// notifications, which tell what happened.
String? routeForPush(Map<String, String> data) => switch (data['type']) {
  'message' => switch (data['conversation_id']) {
    final id? when id.isNotEmpty => AppRoutes.conversation(id),
    _ => AppRoutes.messages,
  },
  // Only given when the user may see the person.
  'match' => switch (data['other_user_id']) {
    final id? when id.isNotEmpty => AppRoutes.likeProfile(id),
    _ => AppRoutes.likes,
  },
  // Answered above the private conversations.
  'group_invited' => AppRoutes.groupInvitations,
  final String type when isNotificationPush(type) => AppRoutes.notifications,
  _ => null,
};

/// Whether a push of [type] comes with a notification kept in the app,
/// which then changes. Messages are not kept there.
bool isNotificationPush(String? type) => switch (type) {
  'match' ||
  'event_request' ||
  'event_accepted' ||
  'event_changed' ||
  'event_cancelled' ||
  'event_handed_over' ||
  'event_taken_down' ||
  'group_invited' ||
  'group_handed_over' ||
  'post_taken_down' => true,
  _ => false,
};
