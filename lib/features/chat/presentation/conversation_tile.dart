import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/utils/short_time.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A conversation in the list: who or which event it is with, its last
/// message, when, and the user's unread messages. Bolder while unread.
class ConversationTile extends StatelessWidget {
  const ConversationTile({
    required this.conversation,
    this.blocked = const {},
    this.onTap,
    super.key,
  });

  final ConversationSummary conversation;

  /// The people the user blocked: their last message in a group or an
  /// event's chat shows neither their name nor what they wrote.
  final Set<String> blocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unread = conversation.unreadCount;
    final hasUnread = unread > 0;
    final (title, avatar) = switch (conversation.party) {
      FriendParty(:final displayName, :final avatarPath) => (
        displayName,
        _Avatar.person(avatarPath),
      ),
      GroupParty(:final title) => (title, const _Avatar.group()),
      EventParty(:final title) => (title, const _Avatar.event()),
    };

    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: avatar,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: hasUnread ? FontWeight.w700 : null,
        ),
      ),
      subtitle: Text(
        _preview(l10n),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: hasUnread ? colors.onSurface : colors.onSurfaceVariant,
          fontStyle: conversation.lastMessage?.isDeleted ?? false
              ? FontStyle.italic
              : null,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 6,
        children: [
          Text(
            shortTime(
              conversation.lastActivityAt,
              DateTime.now(),
              locale: Localizations.localeOf(context).toLanguageTag(),
              yesterday: l10n.timeYesterday,
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: hasUnread ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
          if (hasUnread)
            Semantics(
              label: l10n.unreadMessages(unread),
              child: ExcludeSemantics(
                child: Badge(label: Text(_count(unread))),
              ),
            ),
        ],
      ),
    );
  }

  String _preview(AppLocalizations l10n) {
    final last = conversation.lastMessage;
    if (!conversation.canWrite) return l10n.conversationCannotWrite;
    if (last == null) return l10n.conversationNoMessage;
    final body = last.body;
    // On one line, like the rest of the preview.
    final text = body == null
        ? l10n.conversationDeletedMessage
        : body.replaceAll(RegExp(r'\s+'), ' ');
    if (last.isMine) return body == null ? text : l10n.conversationYou(text);
    return switch (conversation.party) {
      // The friend is already named above.
      FriendParty() => text,
      GroupParty() || EventParty() when blocked.contains(last.senderId) =>
        l10n.conversationBlockedPreview,
      GroupParty() || EventParty() => l10n.conversationFrom(
        last.senderName ?? l10n.conversationFormerMember,
        text,
      ),
    };
  }
}

/// "99+" beyond 99, so that the badge keeps its size.
String _count(int count) => count > 99 ? '99+' : '$count';

/// A friend's photo, or the sign of a group's or an event's chat.
class _Avatar extends StatelessWidget {
  const _Avatar.person(this.path) : icon = null;
  const _Avatar.group() : path = null, icon = Icons.group_outlined;
  const _Avatar.event() : path = null, icon = Icons.groups_2_outlined;

  final String? path;

  /// The sign of a chat of several people; null for a friend.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final path = this.path;
    return ClipOval(
      child: SizedBox.square(
        dimension: 52,
        child: switch ((icon, path)) {
          (final icon?, _) => ColoredBox(
            color: colors.secondaryContainer,
            child: Icon(icon, color: colors.onSecondaryContainer),
          ),
          (null, final path?) => StorageImage(
            bucket: StorageBucket.avatars,
            path: path,
          ),
          (null, null) => ColoredBox(color: colors.surfaceContainerHighest),
        },
      ),
    );
  }
}
