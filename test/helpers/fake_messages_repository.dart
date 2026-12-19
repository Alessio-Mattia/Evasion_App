import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/domain/message_event.dart';
import 'package:evasion/features/chat/domain/messages_repository.dart';

/// In-memory conversations of the signed-in user [me], for tests of
/// controllers and screens. Like the server, only friends can open a
/// conversation and write, a message is deleted only by its sender, and the
/// live streams start with `LiveConnected`. [receive] stands for a message
/// the friend sends.
class FakeMessagesRepository implements MessagesRepository {
  FakeMessagesRepository({this.me = 'user-1', DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final String me;
  final DateTime Function() _now;

  /// The user's friends, by id: their name.
  final Map<String, String> friends = {};

  /// The names of the other members of the group and event chats, by id.
  final Map<String, String> names = {};

  /// Conversation ids, by friend id.
  final Map<String, String> conversations = {};

  /// The chats of the user's events: their title, by conversation id.
  final Map<String, String> eventChats = {};

  /// The chats of the user's private groups: their title, by conversation
  /// id.
  final Map<String, String> groupChats = {};

  /// How many times the conversations were read.
  int fetches = 0;

  /// Every message, the oldest first.
  final List<Message> messages = [];

  /// When the user last read each conversation, by conversation id.
  final Map<String, DateTime> readAt = {};

  /// Set to make the next calls fail.
  AppFailure? failure;

  /// Set to make sending take this long, as on a slow network.
  Duration? sendDelay;

  /// Set to make reading the conversations take this long.
  Duration? fetchDelay;

  final _events = StreamController<MessageEvent>.broadcast();
  var _ids = 0;

  /// Adds a message of [friendId] to their conversation, opened if needed,
  /// and sends it to the live streams.
  Message receive(String friendId, String body) {
    final conversationId = conversations.putIfAbsent(
      friendId,
      () => 'conversation-$friendId',
    );
    return _add(conversationId, friendId, body);
  }

  /// Adds a message of [senderId] to the chat [conversationId] of an event
  /// in [eventChats] or a group in [groupChats], and sends it to the live
  /// streams.
  Message receiveInGroupChat(
    String conversationId,
    String senderId,
    String body,
  ) => _add(conversationId, senderId, body);

  /// Deletes [messageId] as its sender would, whoever it is, and sends the
  /// change to the live streams.
  void deleteAsSender(String messageId) {
    final index = messages.indexWhere((message) => message.id == messageId);
    final deleted = messages[index].copyWith(body: null);
    messages[index] = deleted;
    _events.add(MessageReceived(deleted));
  }

  /// Reports a cut of the live connection to the streams.
  void cutLiveConnection() => _events.addError(const NetworkFailure());

  /// Reports that the live connection is up again.
  void reconnect() => _events.add(const LiveConnected());

  @override
  Future<String> openConversation(String friendId) async {
    _throwIfFailing();
    if (!friends.containsKey(friendId)) throw const PermissionDeniedFailure();
    return conversations.putIfAbsent(friendId, () => 'conversation-$friendId');
  }

  @override
  Future<String> sendMessage(String conversationId, String body) async {
    if (sendDelay case final delay?) await Future<void>.delayed(delay);
    _throwIfFailing();
    if (!isValidMessageBody(body)) throw const InvalidInputFailure();
    if (!_canWrite(conversationId)) throw const PermissionDeniedFailure();
    final message = _add(conversationId, me, body.trim());
    readAt[conversationId] = message.sentAt;
    return message.id;
  }

  @override
  Future<void> deleteMessage(String messageId) async {
    _throwIfFailing();
    final index = messages.indexWhere(
      (message) => message.id == messageId && message.senderId == me,
    );
    if (index == -1 || messages[index].isDeleted) return;
    final deleted = messages[index].copyWith(body: null);
    messages[index] = deleted;
    _events.add(MessageReceived(deleted));
  }

  @override
  Future<void> markAsRead(String conversationId) async {
    _throwIfFailing();
    readAt[conversationId] = _now();
  }

  @override
  Future<List<ConversationSummary>> fetchConversations() async {
    fetches++;
    if (fetchDelay case final delay?) await Future<void>.delayed(delay);
    _throwIfFailing();
    final summaries = [
      for (final MapEntry(key: friendId, value: id) in conversations.entries)
        _summary(
          id,
          ConversationParty.friend(
            friendId: friendId,
            displayName: friends[friendId] ?? 'Ancien ami',
          ),
          canWrite: friends.containsKey(friendId),
        ),
      for (final MapEntry(key: id, value: title) in eventChats.entries)
        _summary(
          id,
          ConversationParty.event(eventId: 'event-$id', title: title),
          canWrite: true,
        ),
      for (final MapEntry(key: id, value: title) in groupChats.entries)
        _summary(
          id,
          ConversationParty.group(groupId: 'group-$id', title: title),
          canWrite: true,
        ),
    ]..sort((a, b) => b.lastActivityAt.compareTo(a.lastActivityAt));
    return summaries;
  }

  @override
  Future<List<Message>> fetchMessages(
    String conversationId, {
    DateTime? before,
  }) async {
    _throwIfFailing();
    return messages.reversed
        .where(
          (message) =>
              message.conversationId == conversationId &&
              (before == null || message.sentAt.isBefore(before)),
        )
        .take(BusinessRules.messagesPageSize)
        .toList();
  }

  @override
  Stream<MessageEvent> watchMessages(String conversationId) =>
      _watch((message) => message.conversationId == conversationId);

  @override
  Stream<MessageEvent> watchAllMessages() => _watch((_) => true);

  Stream<MessageEvent> _watch(bool Function(Message message) shows) async* {
    yield const LiveConnected();
    yield* _events.stream.where(
      (event) => switch (event) {
        MessageReceived(:final message) => shows(message),
        LiveConnected() => true,
      },
    );
  }

  Message _add(String conversationId, String senderId, String body) {
    final message = Message(
      id: 'message-${++_ids}',
      conversationId: conversationId,
      senderId: senderId,
      // Strictly increasing, as on the server.
      sentAt: _now().add(Duration(microseconds: _ids)),
      body: body,
    );
    messages.add(message);
    _events.add(MessageReceived(message));
    return message;
  }

  bool _canWrite(String conversationId) =>
      eventChats.containsKey(conversationId) ||
      groupChats.containsKey(conversationId) ||
      conversations.entries.any(
        (entry) =>
            entry.value == conversationId && friends.containsKey(entry.key),
      );

  ConversationSummary _summary(
    String id,
    ConversationParty party, {
    required bool canWrite,
  }) {
    final own = messages.where((message) => message.conversationId == id);
    final last = own.lastOrNull;
    final read = readAt[id];
    return ConversationSummary(
      id: id,
      party: party,
      canWrite: canWrite,
      lastActivityAt: last?.sentAt ?? DateTime(2026),
      unreadCount: own
          .where(
            (message) =>
                message.senderId != me &&
                !message.isDeleted &&
                (read == null || message.sentAt.isAfter(read)),
          )
          .length,
      lastMessage: last == null
          ? null
          : LastMessage(
              isMine: last.senderId == me,
              body: last.body,
              senderId: last.senderId,
              senderName: names[last.senderId] ?? friends[last.senderId],
            ),
    );
  }

  void _throwIfFailing() {
    if (failure case final failure?) throw failure;
  }
}
