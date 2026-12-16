import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/domain/message_event.dart';

/// Whether the server accepts [body] as a message: from 1 to
/// `BusinessRules.messageMaxLength` code points once trimmed.
bool isValidMessageBody(String body) {
  final length = body.trim().runes.length;
  return length > 0 && length <= BusinessRules.messageMaxLength;
}

/// Conversations: private ones between friends, and the chats of events.
///
/// Only friends can write to each other; once they are no longer friends,
/// the history stays readable but nobody can write, and a block hides the
/// conversation from both. In the chat of an event, every accepted member
/// writes and reads what was said since they arrived, blocks aside; leaving
/// the event leaves the chat (`Event.conversationId` gives its id). Nobody
/// learns whether the others read their messages. Every method throws an
/// `AppFailure` on error.
abstract interface class MessagesRepository {
  /// The id of the conversation of the user with [friendId], created the
  /// first time. Fails with `PermissionDeniedFailure` if [friendId] is not a
  /// friend.
  Future<String> openConversation(String friendId);

  /// Sends [body], trimmed, and returns the id of the message.
  ///
  /// Fails with:
  /// - `InvalidInputFailure`, without calling the server, for an empty or
  ///   too long text (see [isValidMessageBody]);
  /// - `PermissionDeniedFailure` when the user can no longer write there:
  ///   no longer friends, a block, or no longer in the event.
  Future<String> sendMessage(String conversationId, String body);

  /// Deletes a message of the user: it shows as deleted for both. A message
  /// of someone else, or already deleted, is left as it is.
  Future<void> deleteMessage(String messageId);

  /// Marks the conversation as read by the user, up to now.
  Future<void> markAsRead(String conversationId);

  /// The user's conversations, the most recently active first. The messages
  /// they reported are left out of the last message and the unread count.
  Future<List<ConversationSummary>> fetchConversations();

  /// A page of at most `BusinessRules.messagesPageSize` messages of the
  /// conversation, the most recent first: the latest ones, or with [before],
  /// those sent before it (the `sentAt` of the oldest message loaded).
  Future<List<Message>> fetchMessages(
    String conversationId, {
    DateTime? before,
  });

  /// The messages of the conversation sent or deleted from now on, live.
  /// Starts with `LiveConnected`, sent again after each reconnection and
  /// `BusinessRules.liveMessagesCatchUpDelay` after each connection; a cut
  /// is reported as a `NetworkFailure` error, and the stream goes on. The
  /// connection closes when the subscription is cancelled.
  Stream<MessageEvent> watchMessages(String conversationId);

  /// The same as [watchMessages], for all the user's conversations: to keep
  /// the list of conversations and the unread count up to date.
  Stream<MessageEvent> watchAllMessages();
}
