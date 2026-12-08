import 'package:evasion/features/chat/domain/message.dart';

/// [current] with [incoming] merged in, the oldest first. A message already
/// there, by id, is replaced: received twice, reloaded after a cut, or
/// deleted by its sender, it shows once, as the server last said it.
List<Message> mergeMessages(List<Message> current, Iterable<Message> incoming) {
  final byId = {for (final message in current) message.id: message};
  for (final message in incoming) {
    byId[message.id] = message;
  }
  return byId.values.toList()..sort((a, b) {
    final bySentAt = a.sentAt.compareTo(b.sentAt);
    // Sent at the same time: still the same order every time.
    return bySentAt != 0 ? bySentAt : a.id.compareTo(b.id);
  });
}
