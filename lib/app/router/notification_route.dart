import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/features/notifications/domain/app_notification.dart';

/// Where tapping [notification] in the list leads, or null when nothing is
/// left to open: a cancelled match, an event or a group the user left or
/// that is gone, a post taken down.
///
/// Until the screens of events exist, those about an event or a group lead
/// to the messages, where their chat is.
String? routeForNotification(AppNotification notification) =>
    switch (notification.kind) {
      NotificationKind.match => switch (notification.userId) {
        final id? => AppRoutes.likeProfile(id),
        null => null,
      },
      NotificationKind.eventRemoved || NotificationKind.groupRemoved => null,
      // Answered above the private conversations.
      NotificationKind.groupInvited when notification.groupId != null =>
        AppRoutes.groupInvitations,
      final kind when kind.isAboutEvent || kind.isAboutPrivateGroup =>
        notification.groupId == null ? null : AppRoutes.messages,
      _ => null,
    };
