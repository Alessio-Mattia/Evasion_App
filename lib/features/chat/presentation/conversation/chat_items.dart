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

/// The items of [messages], the oldest first, from the most recent: the list
/// starts at the bottom. A run is the messages of one sender the same day,
/// each within `BusinessRules.messageRunGap` of the previous one.
List<ChatItem> chatItems(
  List<Message> messages, {
  required String me,
  required bool showAuthors,
}) {
  final items = <ChatItem>[];
  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    final previous = i > 0 ? messages[i - 1] : null;
    final next = i + 1 < messages.length ? messages[i + 1] : null;
    final newDay = previous == null || !_sameDay(previous, message);
    if (newDay) items.add(ChatDay(message.sentAt));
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
