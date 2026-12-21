import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/chat/domain/message.dart';

/// What a conversation shows, from the most recent: the messages, and the
/// day each day starts.
sealed class ChatItem {
  const ChatItem();
}

/// The start of a day, above its first message.
final class ChatDay extends ChatItem {
  const ChatDay(this.day);

  final DateTime day;
}

final class ChatMessage extends ChatItem {
  const ChatMessage(
    this.message, {
    required this.showAuthor,
    required this.showTime,
  });

  final Message message;

  /// The first of a run by someone else, in a group or an event's chat.
  final bool showAuthor;

  /// The last of a run: the time shows under it.
  final bool showTime;
}

/// Messages that follow each other, the same day, from someone the user
/// blocked, in a group or an event's chat: folded into one item, until the
/// user taps it.
final class ChatFolded extends ChatItem {
  const ChatFolded({
    required this.id,
    required this.count,
    required this.lastSentAt,
  });

  /// The id of its first message, which stays as later ones join it.
  final String id;
  final int count;
  final DateTime lastSentAt;
}

/// The items of [messages], the oldest first, from the most recent: the list
/// starts at the bottom. A run is the messages of one sender the same day,
/// each within `BusinessRules.messageRunGap` of the previous one.
///
/// With [showAuthors], in a group or an event's chat, the messages of
/// [blocked] people are folded, but for the folds whose id is in
/// [revealed].
List<ChatItem> chatItems(
  List<Message> messages, {
  required String me,
  required bool showAuthors,
  Set<String> blocked = const {},
  Set<String> revealed = const {},
}) {
  final items = <ChatItem>[];
  // The end of a fold the user revealed: its messages show one by one.
  var revealedUntil = 0;
  var i = 0;
  while (i < messages.length) {
    final message = messages[i];
    final previous = i > 0 ? messages[i - 1] : null;
    final newDay = previous == null || !_sameDay(previous, message);
    if (newDay) items.add(ChatDay(message.sentAt));

    if (showAuthors &&
        i >= revealedUntil &&
        message.senderId != me &&
        blocked.contains(message.senderId)) {
      var end = i + 1;
      while (end < messages.length &&
          messages[end].senderId == message.senderId &&
          _sameDay(message, messages[end])) {
        end++;
      }
      if (revealed.contains(message.id)) {
        revealedUntil = end;
      } else {
        items.add(
          ChatFolded(
            id: message.id,
            count: end - i,
            lastSentAt: messages[end - 1].sentAt,
          ),
        );
        i = end;
        continue;
      }
    }

    final next = i + 1 < messages.length ? messages[i + 1] : null;
    items.add(
      ChatMessage(
        message,
        showAuthor:
            showAuthors &&
            message.senderId != me &&
            (newDay || !_sameRun(previous, message)),
        showTime: next == null || !_sameRun(message, next),
      ),
    );
    i++;
  }
  return items.reversed.toList();
}

bool _sameRun(Message earlier, Message later) =>
    earlier.senderId == later.senderId &&
    _sameDay(earlier, later) &&
    later.sentAt.difference(earlier.sentAt) <= BusinessRules.messageRunGap;

bool _sameDay(Message a, Message b) {
  final x = a.sentAt.toLocal();
  final y = b.sentAt.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}
