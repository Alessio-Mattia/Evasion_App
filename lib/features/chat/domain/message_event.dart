import 'package:evasion/features/chat/domain/message.dart';

/// What the live connection to the messages reports.
sealed class MessageEvent {
  const MessageEvent();
}

/// The live connection is up, for the first time or again after a cut, and
/// once more a few seconds later. Messages sent while it was down, or while
/// Realtime was still waking up, are never sent again: on this event, load
/// the latest page again to fill the gap.
final class LiveConnected extends MessageEvent {
  const LiveConnected();
}

/// A message was sent, or deleted by its sender: replace the message with
/// the same id, or add it.
final class MessageReceived extends MessageEvent {
  const MessageReceived(this.message);

  final Message message;
}
