import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/utils/short_time.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:evasion/features/notifications/presentation/notification_text.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A notification: who or what it is about, what happened, when, and a dot
/// when it was [unread] as the screen opened.
class NotificationTile extends StatelessWidget {
  const NotificationTile({
    required this.notification,
    required this.unread,
    this.onTap,
    super.key,
  });

  final AppNotification notification;
  final bool unread;

  /// Opens what it is about; null when there is nothing left to open.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return ListTile(
      onTap: onTap,
      leading: _NotificationAvatar(notification: notification),
      title: Text(
        notificationText(l10n, notification, locale: locale),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: unread ? colors.onSurface : colors.onSurfaceVariant,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 6,
        children: [
          Text(
            shortTime(
              notification.createdAt,
              DateTime.now(),
              locale: locale,
              yesterday: l10n.timeYesterday,
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: unread ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
          if (unread) Badge(backgroundColor: colors.primary),
        ],
      ),
    );
  }
}

/// The photo of the person, else their initials, else an icon of what the
/// notification is about.
class _NotificationAvatar extends StatelessWidget {
  const _NotificationAvatar({required this.notification});

  final AppNotification notification;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final avatar = notification.avatarPath;
    final name = notification.displayName;
    return ClipOval(
      child: SizedBox.square(
        dimension: 44,
        child: switch ((avatar, name)) {
          (final avatar?, _) => StorageImage(
            bucket: StorageBucket.avatars,
            path: avatar,
          ),
          (null, final name?) => CircleAvatar(child: Text(_initials(name))),
          _ => ColoredBox(
            color: colors.surfaceContainerHighest,
            child: Icon(_icon(notification.kind), color: colors.secondary),
          ),
        },
      ),
    );
  }

  static IconData _icon(NotificationKind kind) => switch (kind) {
    NotificationKind.match => Icons.favorite,
    NotificationKind.matchCancelled => Icons.heart_broken_outlined,
    NotificationKind.eventBlockedMemberJoined ||
    NotificationKind.groupBlockedMemberJoined => Icons.block,
    NotificationKind.eventTakenDown ||
    NotificationKind.postTakenDown => Icons.gavel,
    _ when kind.isAboutPrivateGroup => Icons.group_outlined,
    _ => Icons.event_outlined,
  };
}

/// The first letters of the first two words of [name], in capitals.
String _initials(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where((word) => word.isNotEmpty)
    .take(2)
    .map((word) => word.characters.first.toUpperCase())
    .join();
