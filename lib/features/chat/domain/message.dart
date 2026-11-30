import 'package:freezed_annotation/freezed_annotation.dart';

part 'message.freezed.dart';

/// A message of a conversation. A message deleted by its sender stays in the
/// conversation, without its text, for both people.
@freezed
abstract class Message with _$Message {
  const factory Message({
    required String id,
    required String conversationId,
    required String senderId,
    required DateTime sentAt,

    /// The text, or null once deleted.
    String? body,
  }) = _Message;

  const Message._();

  bool get isDeleted => body == null;
}

/// Reads a row of `messages`, from a query or from Realtime, or returns null
/// for one this version of the app cannot show.
Message? messageFromRow(Map<String, dynamic> row) {
  final id = row['id'];
  final conversationId = row['conversation_id'];
  final senderId = row['sender_id'];
  final sentAt = DateTime.tryParse(row['created_at'] as String? ?? '');
  if (id is! String ||
      conversationId is! String ||
      senderId is! String ||
      sentAt == null) {
    return null;
  }
  return Message(
    id: id,
    conversationId: conversationId,
    senderId: senderId,
    sentAt: sentAt,
    // A deleted message has no text, whatever a stale row may hold.
    body: row['deleted_at'] == null ? row['body'] as String? : null,
  );
}
