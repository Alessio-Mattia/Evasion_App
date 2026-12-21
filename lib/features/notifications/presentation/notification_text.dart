import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';

/// What [notification] says, in the language of [l10n]: dates in [locale],
/// at the phone's time.
String notificationText(
  AppLocalizations l10n,
  AppNotification notification, {
  required String locale,
}) {
  final name = notification.displayName;
  final title = notification.groupTitle ?? l10n.notificationUntitled;
  final reason = removalReasonText(
    l10n,
    notification.removalReason ?? RemovalReason.rules,
  );
  return switch (notification.kind) {
    // Always with a person: the server sends none without.
    NotificationKind.match => l10n.notificationMatch(name ?? ''),
    NotificationKind.matchCancelled => l10n.notificationMatchCancelled(
      name ?? '',
    ),
    NotificationKind.eventRequest => switch (name) {
      final name? => l10n.notificationEventRequest(name, title),
      null => l10n.notificationEventRequestAnonymous(title),
    },
    NotificationKind.eventAccepted => switch (name) {
      final name? => l10n.notificationEventAccepted(name, title),
      null => l10n.notificationEventAcceptedAnonymous(title),
    },
    NotificationKind.eventChanged => l10n.notificationEventChanged(title),
    // The same for a take-down: only the organizer learns why.
    NotificationKind.eventCancelled => l10n.notificationEventCancelled(title),
    NotificationKind.eventRemoved => l10n.notificationEventRemoved(title),
    NotificationKind.eventBlockedMemberJoined =>
      l10n.notificationEventBlockedMemberJoined(title),
    NotificationKind.eventHandedOver => l10n.notificationEventHandedOver(title),
    NotificationKind.eventTakenDown => l10n.notificationEventTakenDown(
      title,
      reason,
    ),
    NotificationKind.groupInvited => switch (name) {
      final name? => l10n.notificationGroupInvited(name, title),
      null => l10n.notificationGroupInvitedAnonymous(title),
    },
    NotificationKind.groupRemoved => l10n.notificationGroupRemoved(title),
    NotificationKind.groupBlockedMemberJoined =>
      l10n.notificationGroupBlockedMemberJoined(title),
    NotificationKind.groupHandedOver => l10n.notificationGroupHandedOver(title),
    NotificationKind.postTakenDown => switch (notification.postCreatedAt) {
      final createdAt? => l10n.notificationPostTakenDown(
        DateFormat.MMMMd(locale).format(createdAt.toLocal()),
        reason,
      ),
      null => l10n.notificationPostTakenDownUndated(reason),
    },
  };
}

/// Why an event or a post was taken down, inside a sentence.
String removalReasonText(AppLocalizations l10n, RemovalReason reason) =>
    switch (reason) {
      RemovalReason.inappropriate => l10n.removalReasonInappropriate,
      RemovalReason.discrimination => l10n.removalReasonDiscrimination,
      RemovalReason.harassment => l10n.removalReasonHarassment,
      RemovalReason.dangerous => l10n.removalReasonDangerous,
      RemovalReason.spam => l10n.removalReasonSpam,
      RemovalReason.rules => l10n.removalReasonRules,
    };
