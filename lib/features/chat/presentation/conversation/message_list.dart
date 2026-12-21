import 'dart:async';

import 'package:evasion/core/utils/short_time.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_authors.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_items.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_controller.dart';
import 'package:evasion/features/chat/presentation/conversation/folded_messages.dart';
import 'package:evasion/features/chat/presentation/conversation/message_bubble.dart';
import 'package:evasion/features/chat/presentation/messages_empty.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The messages, from the bottom: the most recent first. Older ones load as
/// the user scrolls up.
class MessageList extends StatelessWidget {
  const MessageList({
    required this.view,
    required this.me,
    required this.authors,
    required this.onLoadOlder,
    required this.onSelect,
    required this.onReveal,
    this.selectedId,
    this.blocked = const {},
    this.revealed = const {},
    super.key,
  });

  final ConversationView view;
  final String me;

  /// Null in a private conversation, which signs no message.
  final ChatAuthors? authors;
  final Future<void> Function() onLoadOlder;

  /// Selects a message, to delete or report it.
  final ValueChanged<Message> onSelect;
  final String? selectedId;

  /// The people the user blocked, whose messages fold in a group or an
  /// event's chat, but for the folds in [revealed].
  final Set<String> blocked;
  final Set<String> revealed;

  /// Shows the messages of a fold, by its id.
  final ValueChanged<String> onReveal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (view.messages.isEmpty) {
      return MessagesEmpty(message: l10n.conversationEmpty);
    }
    final items = chatItems(
      view.messages,
      me: me,
      showAuthors: authors != null,
      blocked: blocked,
      revealed: revealed,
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
            ChatDay(:final day) => DaySeparator(day),
            ChatFolded(:final id, :final count) => FoldedMessages(
              key: ValueKey(id),
              count: count,
              onShow: () => onReveal(id),
            ),
            ChatMessage(:final message, :final showAuthor, :final showTime) =>
              Padding(
                padding: EdgeInsets.only(top: showAuthor ? 4 : 2, bottom: 2),
                child: MessageBubble(
                  message: message,
                  isMine: message.senderId == me,
                  showTime: showTime,
                  author: showAuthor ? _author(message, l10n) : null,
                  selected: message.id == selectedId,
                  onLongPress: message.isDeleted
                      ? null
                      : () => onSelect(message),
                ),
              ),
          };
        },
      ),
    );
  }

  /// The name of who wrote [message], a sign that they left, or nothing
  /// while unknown.
  String? _author(Message message, AppLocalizations l10n) =>
      switch (authors?.labelOf(message.senderId)) {
        AuthorName(:final name) => name,
        FormerAuthor() => l10n.conversationFormerMember,
        null => null,
      };
}

/// The day a part of the conversation starts.
class DaySeparator extends StatelessWidget {
  const DaySeparator(this.day, {super.key});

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
