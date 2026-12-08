import 'dart:async';

import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/utils/short_time.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/chat/domain/chat_member.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_items.dart';
import 'package:evasion/features/chat/presentation/conversation/composer.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_controller.dart';
import 'package:evasion/features/chat/presentation/conversation/message_bubble.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/chat/presentation/messages_empty.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A conversation: with a friend, or the chat of a group or an event. Its
/// details (who, whether the user can still write) come from the list of
/// conversations, already loaded.
class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({
    required this.userId,
    required this.conversationId,
    this.loadMembers,
    this.onOpenProfile,
    super.key,
  });

  /// Provided by the router, so that this feature does not depend on auth.
  final String userId;
  final String conversationId;

  /// Provided by the router, which knows the groups: signs the messages of
  /// a group or an event.
  final ChatMembersLoader? loadMembers;

  /// Opens the profile of the friend of a private conversation.
  final ValueChanged<String>? onOpenProfile;

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  Future<Map<String, ChatMember>>? _members;

  ConversationControllerProvider get _provider =>
      conversationControllerProvider(widget.userId, widget.conversationId);

  /// Loaded once, as soon as it is known to be a group or an event.
  Future<Map<String, ChatMember>>? _membersOf(ConversationParty? party) {
    final load = widget.loadMembers;
    if (party == null || party is FriendParty || load == null) return null;
    return _members ??= load(
      party,
    ).then((members) => {for (final member in members) member.userId: member});
  }

  Future<void> _delete(Message message) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.conversationDeleteTitle),
        content: Text(l10n.conversationDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.conversationDelete),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    final failure = await ref.read(_provider.notifier).delete(message);
    if (failure != null && mounted) showFailureSnackBar(context, failure);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final summary = ref
        .watch(conversationsControllerProvider(widget.userId))
        .value
        ?.where((conversation) => conversation.id == widget.conversationId)
        .firstOrNull;
    final party = summary?.party;
    final members = _membersOf(party);
    final controller = ref.read(_provider.notifier);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: _Header(
          party: party,
          onTap: switch (party) {
            FriendParty(:final friendId) when widget.onOpenProfile != null =>
              () => widget.onOpenProfile!(friendId),
            _ => null,
          },
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: switch (ref.watch(_provider)) {
              AsyncValue(:final value?) => FutureBuilder(
                future: members,
                builder: (context, snapshot) => _Messages(
                  view: value,
                  me: widget.userId,
                  members: members == null ? null : snapshot.data ?? {},
                  onLoadOlder: controller.loadOlder,
                  onDelete: _delete,
                ),
              ),
              AsyncValue(:final error?) => MessagesEmpty(
                message: failureMessage(context, error),
                action: FilledButton(
                  onPressed: () => ref.invalidate(_provider),
                  child: Text(l10n.retry),
                ),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
          if (summary == null || summary.canWrite)
            Composer(onSend: controller.send)
          else
            _Closed(l10n.conversationCannotWrite),
        ],
      ),
    );
  }
}

/// Who or which group the conversation is with.
class _Header extends StatelessWidget {
  const _Header({required this.party, this.onTap});

  final ConversationParty? party;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (title, avatar) = switch (party) {
      FriendParty(:final displayName, :final avatarPath) => (
        displayName,
        avatarPath == null
            ? ColoredBox(color: colors.surfaceContainerHighest)
            : StorageImage(bucket: StorageBucket.avatars, path: avatarPath),
      ),
      GroupParty(:final title) => (title, _icon(context, Icons.group_outlined)),
      EventParty(:final title) => (
        title,
        _icon(context, Icons.groups_2_outlined),
      ),
      null => ('', const SizedBox.shrink()),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          spacing: 12,
          children: [
            ClipOval(child: SizedBox.square(dimension: 40, child: avatar)),
            Flexible(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }

  Widget _icon(BuildContext context, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.secondaryContainer,
      child: Icon(icon, size: 22, color: colors.onSecondaryContainer),
    );
  }
}

/// The messages, from the bottom: the most recent first. Older ones load as
/// the user scrolls up.
class _Messages extends StatelessWidget {
  const _Messages({
    required this.view,
    required this.me,
    required this.members,
    required this.onLoadOlder,
    required this.onDelete,
  });

  final ConversationView view;
  final String me;

  /// Null in a private conversation, which signs no message.
  final Map<String, ChatMember>? members;
  final Future<void> Function() onLoadOlder;
  final ValueChanged<Message> onDelete;

  String _author(Message message, AppLocalizations l10n) =>
      _authorOf(members, message, l10n);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final members = this.members;
    if (view.messages.isEmpty) {
      return MessagesEmpty(message: l10n.conversationEmpty);
    }
    final items = chatItems(
      view.messages,
      me: me,
      showAuthors: members != null,
    );

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final metrics = notification.metrics;
        // Reversed: the top is the end of the list.
        if (metrics.pixels >= metrics.maxScrollExtent - 300) {
          unawaited(onLoadOlder());
        }
        return false;
      },
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: items.length + (view.loadingOlder ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == items.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return switch (items[index]) {
            ChatDay(:final day) => _DaySeparator(day),
            ChatMessage(:final message, :final showAuthor, :final showTime) =>
              Padding(
                padding: EdgeInsets.only(top: showAuthor ? 4 : 2, bottom: 2),
                child: MessageBubble(
                  message: message,
                  isMine: message.senderId == me,
                  showTime: showTime,
                  author: showAuthor ? _author(message, l10n) : null,
                  onLongPress: message.senderId == me && !message.isDeleted
                      ? () => onDelete(message)
                      : null,
                ),
              ),
          };
        },
      ),
    );
  }
}

/// The name of who wrote [message] in a group, or a sign that they are no
/// longer in it.
String _authorOf(
  Map<String, ChatMember>? members,
  Message message,
  AppLocalizations l10n,
) {
  final member = members == null ? null : members[message.senderId];
  return member?.displayName ?? l10n.conversationFormerMember;
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator(this.day);

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Text(
          dayLabel(
            day,
            DateTime.now(),
            locale: Localizations.localeOf(context).toLanguageTag(),
            today: l10n.dayToday,
            yesterday: l10n.timeYesterday,
          ),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// In place of the composer, once the user can no longer write.
class _Closed extends StatelessWidget {
  const _Closed(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
