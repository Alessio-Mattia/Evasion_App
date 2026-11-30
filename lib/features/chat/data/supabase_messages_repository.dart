import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/errors/failure_mapper.dart';
import 'package:evasion/core/supabase/supabase_client_provider.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/domain/message_event.dart';
import 'package:evasion/features/chat/domain/messages_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_messages_repository.g.dart';

@Riverpod(keepAlive: true)
MessagesRepository messagesRepository(Ref ref) =>
    SupabaseMessagesRepository(ref.watch(supabaseClientProvider));

/// Writes through the SQL functions of the messaging schema, which check
/// friendships and blocks; reads `messages` directly, filtered by its Row
/// Level Security policy, which Realtime applies too.
class SupabaseMessagesRepository implements MessagesRepository {
  SupabaseMessagesRepository(this._client);

  final SupabaseClient _client;

  /// Makes each Realtime channel name unique: two screens watching the same
  /// conversation each get their own channel, closed independently.
  static int _channelCount = 0;

  static const _messageColumns =
      'id, conversation_id, sender_id, body, created_at, deleted_at';

  @override
  Future<String> openConversation(String friendId) => guard(
    () => _client.rpc<String>(
      'open_private_conversation',
      params: {'friend_id': friendId},
    ),
  );

  @override
  Future<String> sendMessage(String conversationId, String body) =>
      guard(() async {
        if (!isValidMessageBody(body)) throw const InvalidInputFailure();
        return _client.rpc<String>(
          'send_message',
          params: {'conversation_id': conversationId, 'body': body.trim()},
        );
      });

  @override
  Future<void> deleteMessage(String messageId) => guard(
    () =>
        _client.rpc<void>('delete_message', params: {'message_id': messageId}),
  );

  @override
  Future<void> markAsRead(String conversationId) => guard(
    () => _client.rpc<void>(
      'mark_conversation_read',
      params: {'conversation_id': conversationId},
    ),
  );

  @override
  Future<List<ConversationSummary>> fetchConversations() => guard(() async {
    final rows = await _client.rpc<List<dynamic>>('my_conversations');
    // Already sorted by the server, the most recently active first.
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        ?conversationFromRow(row),
    ];
  });

  @override
  Future<List<Message>> fetchMessages(
    String conversationId, {
    DateTime? before,
  }) => guard(() async {
    var query = _client
        .from('messages')
        .select(_messageColumns)
        .eq('conversation_id', conversationId);
    if (before != null) {
      query = query.lt('created_at', before.toUtc().toIso8601String());
    }
    final rows = await query
        .order('created_at', ascending: false)
        .limit(BusinessRules.messagesPageSize);
    return [for (final row in rows) ?messageFromRow(row)];
  });

  @override
  Stream<MessageEvent> watchMessages(String conversationId) => _watch(
    'messages:$conversationId',
    PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'conversation_id',
      value: conversationId,
    ),
  );

  @override
  Stream<MessageEvent> watchAllMessages() => _watch('messages:all', null);

  /// Opens a Realtime channel on `messages` when the stream is listened to,
  /// and removes it when the subscription is cancelled. The server only
  /// sends the rows the user can read.
  Stream<MessageEvent> _watch(String topic, PostgresChangeFilter? filter) {
    RealtimeChannel? channel;
    Timer? catchUp;
    late final StreamController<MessageEvent> controller;

    void reportConnected() {
      if (!controller.isClosed) controller.add(const LiveConnected());
    }

    void onChange(PostgresChangePayload payload) {
      // A message is never deleted, only emptied (an update); a row only
      // disappears with an account, and the conversation with it.
      if (payload.eventType == PostgresChangeEvent.delete) return;
      final message = messageFromRow(payload.newRecord);
      if (message != null && !controller.isClosed) {
        controller.add(MessageReceived(message));
      }
    }

    void onStatus(RealtimeSubscribeStatus status, Object? error) {
      if (controller.isClosed) return;
      switch (status) {
        // Also after each reconnection. Reported again a little later: a
        // message sent while Realtime was still waking up is never
        // delivered, and the app reloading then finds it.
        case RealtimeSubscribeStatus.subscribed:
          reportConnected();
          catchUp?.cancel();
          catchUp = Timer(
            BusinessRules.liveMessagesCatchUpDelay,
            reportConnected,
          );
        // The client keeps trying to reconnect.
        case RealtimeSubscribeStatus.channelError ||
            RealtimeSubscribeStatus.timedOut:
          controller.addError(
            NetworkFailure(cause: error, stackTrace: StackTrace.current),
          );
        case RealtimeSubscribeStatus.closed:
          break;
      }
    }

    controller = StreamController<MessageEvent>(
      onListen: () {
        channel = _client
            .channel('$topic:${_channelCount++}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'messages',
              filter: filter,
              callback: onChange,
            )
            .subscribe(onStatus);
      },
      onCancel: () async {
        catchUp?.cancel();
        final opened = channel;
        channel = null;
        if (opened != null) await _client.removeChannel(opened);
        await controller.close();
      },
    );
    return controller.stream;
  }
}
