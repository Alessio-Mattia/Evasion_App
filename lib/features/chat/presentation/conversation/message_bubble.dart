import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// A message: the user's on the right in Aura, the others' on the left.
/// [author] signs the first of a run in a group or an event's chat.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.isMine,
    required this.showTime,
    this.author,
    this.selected = false,
    this.onLongPress,
    super.key,
  });

  final Message message;
  final bool isMine;
  final bool showTime;
  final String? author;

  /// Whether the actions on this message show, in the top bar.
  final bool selected;

  /// Selects the message, unless it was deleted.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = message.body;
    final author = this.author;
    const radius = Radius.circular(20);
    // The corner on the sender's side is tighter, like a speech tail.
    const tail = Radius.circular(6);
    final shape = BorderRadius.only(
      topLeft: radius,
      topRight: radius,
      bottomLeft: isMine ? radius : tail,
      bottomRight: isMine ? tail : radius,
    );

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Column(
          crossAxisAlignment: isMine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (author != null)
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 4, top: 8),
                child: Text(
                  author,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.secondary,
                  ),
                ),
              ),
            GestureDetector(
              onLongPress: onLongPress,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isMine
                      ? colors.secondaryContainer
                      : colors.surfaceContainerHighest,
                  borderRadius: shape,
                ),
                // Drawn over the bubble, so that its text does not move.
                foregroundDecoration: selected
                    ? BoxDecoration(
                        borderRadius: shape,
                        border: Border.all(color: colors.primary, width: 2),
                      )
                    : null,
                child: Text(
                  body ?? l10n.conversationDeletedMessage,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: body == null
                        ? colors.onSurfaceVariant
                        : isMine
                        ? colors.onSecondaryContainer
                        : colors.onSurface,
                    fontStyle: body == null ? FontStyle.italic : null,
                  ),
                ),
              ),
            ),
            if (showTime)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: Text(
                  DateFormat.Hm(Localizations.localeOf(context).toLanguageTag())
                      .format(message.sentAt.toLocal()),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
