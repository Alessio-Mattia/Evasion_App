import 'package:freezed_annotation/freezed_annotation.dart';

part 'conversation.freezed.dart';

/// A private conversation of the signed-in user with a friend, as shown in
/// their list of conversations.
@freezed
abstract class ConversationSummary with _$ConversationSummary {
  const factory ConversationSummary({
    required String id,
    required String friendId,
    required String displayName,

    /// False once they are no longer friends: the history stays readable,
    /// but nobody can write.
    required bool canWrite,

    /// When the last message was sent, or the conversation opened.
    required DateTime lastActivityAt,

    /// Messages of the friend the user has not read yet. The friend never
    /// learns whether the user read them.
    required int unreadCount,

    /// Path in the `avatars` bucket.
    String? avatarPath,

    /// Null while nobody has written yet.
    LastMessage? lastMessage,
  }) = _ConversationSummary;
}

/// The last message of a conversation, for its preview.
@freezed
abstract class LastMessage with _$LastMessage {
  const factory LastMessage({
    required bool isMine,

    /// The text, or null once deleted.
    String? body,
  }) = _LastMessage;

  const LastMessage._();

  bool get isDeleted => body == null;
}

/// Reads a row of `my_conversations`, or returns null for one this version
/// of the app cannot show, such as one without a name.
ConversationSummary? conversationFromRow(Map<String, dynamic> row) {
  final id = row['conversation_id'];
  final friendId = row['user_id'];
  final displayName = row['display_name'];
  final lastActivityAt = DateTime.tryParse(
    row['last_message_at'] as String? ?? '',
  );
  if (id is! String ||
      friendId is! String ||
      displayName is! String ||
      lastActivityAt == null) {
    return null;
  }
  // Only set when the conversation has a message.
  final isMine = row['last_message_is_mine'] as bool?;
  return ConversationSummary(
    id: id,
    friendId: friendId,
    displayName: displayName,
    canWrite: row['can_write'] as bool? ?? false,
    lastActivityAt: lastActivityAt,
    unreadCount: row['unread_count'] as int? ?? 0,
    avatarPath: row['avatar_path'] as String?,
    lastMessage: isMine == null
        ? null
        : LastMessage(
            isMine: isMine,
            body: row['last_message_body'] as String?,
          ),
  );
}
