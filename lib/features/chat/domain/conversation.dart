import 'package:freezed_annotation/freezed_annotation.dart';

part 'conversation.freezed.dart';

/// Who a conversation of the signed-in user is with.
@freezed
sealed class ConversationParty with _$ConversationParty {
  /// A private conversation with a friend, or a former friend.
  const factory ConversationParty.friend({
    required String friendId,
    required String displayName,

    /// Path in the `avatars` bucket.
    String? avatarPath,
  }) = FriendParty;

  /// The chat of an event the user takes part in. Its members, with their
  /// names, come from `EventsRepository.fetchMembers`; a sender who is no
  /// longer among them shows as a former participant.
  const factory ConversationParty.event({
    required String eventId,
    required String title,
  }) = EventParty;

  /// The chat of a private group of friends the user is a member of. Its
  /// members come from `GroupsRepository.fetchMembers`, as for an event.
  const factory ConversationParty.group({
    required String groupId,
    required String title,
  }) = GroupParty;
}

/// A conversation of the signed-in user, as shown in their list of
/// conversations: with a friend, or the chat of one of their events.
@freezed
abstract class ConversationSummary with _$ConversationSummary {
  const factory ConversationSummary({
    required String id,
    required ConversationParty party,

    /// False once they are no longer friends: the history stays readable,
    /// but nobody can write. Always true in the chat of an event or a
    /// group, which the user leaves with it.
    required bool canWrite,

    /// When the last message was sent, or the conversation opened (for an
    /// event: when the user arrived).
    required DateTime lastActivityAt,

    /// Messages of the others the user has not read yet. The others never
    /// learn whether the user read them.
    required int unreadCount,

    /// Null while nobody has written yet.
    LastMessage? lastMessage,
  }) = _ConversationSummary;

  const ConversationSummary._();

  /// Whether it shows in the list of conversations. A conversation with a
  /// friend exists as soon as one of the two opens it, but neither sees it
  /// in their list before the first message: opening it without writing
  /// leaves no empty conversation behind. The chat of an event or a group
  /// shows from the start, as the place to talk about it.
  bool get isListed => party is! FriendParty || lastMessage != null;
}

/// The last message of a conversation, for its preview.
@freezed
abstract class LastMessage with _$LastMessage {
  const factory LastMessage({
    required bool isMine,

    /// The text, or null once deleted.
    String? body,

    /// Who wrote it; null from a server that does not tell.
    String? senderId,

    /// Their name, for the preview of a group or an event ("Léa : …").
    /// Null in a private conversation, which already names the friend, and
    /// once the sender is no longer a member: a former participant.
    String? senderName,
  }) = _LastMessage;

  const LastMessage._();

  bool get isDeleted => body == null;
}

/// Reads a row of `my_conversations`, or returns null for one this version
/// of the app cannot show, such as one without a name.
ConversationSummary? conversationFromRow(Map<String, dynamic> row) {
  final id = row['conversation_id'];
  final lastActivityAt = DateTime.tryParse(
    row['last_message_at'] as String? ?? '',
  );
  final party = _partyFromRow(row);
  if (id is! String || lastActivityAt == null || party == null) return null;
  // Only set when the conversation has a message.
  final isMine = row['last_message_is_mine'] as bool?;
  return ConversationSummary(
    id: id,
    party: party,
    canWrite: row['can_write'] as bool? ?? false,
    lastActivityAt: lastActivityAt,
    unreadCount: row['unread_count'] as int? ?? 0,
    lastMessage: isMine == null
        ? null
        : LastMessage(
            isMine: isMine,
            body: row['last_message_body'] as String?,
            senderId: row['last_message_sender_id'] as String?,
            senderName: row['last_message_sender_name'] as String?,
          ),
  );
}

ConversationParty? _partyFromRow(Map<String, dynamic> row) {
  switch (row['kind'] ?? 'private') {
    case 'private':
      final friendId = row['user_id'];
      final displayName = row['display_name'];
      if (friendId is! String || displayName is! String) return null;
      return ConversationParty.friend(
        friendId: friendId,
        displayName: displayName,
        avatarPath: row['avatar_path'] as String?,
      );
    case 'group':
      final groupId = row['group_id'];
      final title = row['group_title'];
      if (groupId is! String || title is! String) return null;
      return switch (row['group_kind'] ?? 'event') {
        'event' => ConversationParty.event(eventId: groupId, title: title),
        'private' => ConversationParty.group(groupId: groupId, title: title),
        // A kind of group added later.
        _ => null,
      };
    default:
      // A kind added later.
      return null;
  }
}
