import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/domain/message_event.dart';
import 'package:evasion/features/chat/domain/message_merge.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'conversation_controller.g.dart';

/// The messages of an open conversation, the oldest first.
@immutable
class ConversationView {
  const ConversationView({
    required this.messages,
    required this.hasOlder,
    this.loadingOlder = false,
  });

  final List<Message> messages;

  /// Whether older messages may be left to load.
  final bool hasOlder;
  final bool loadingOlder;

  ConversationView copyWith({
    List<Message>? messages,
    bool? hasOlder,
    bool? loadingOlder,
  }) => ConversationView(
    messages: messages ?? this.messages,
    hasOlder: hasOlder ?? this.hasOlder,
    loadingOlder: loadingOlder ?? this.loadingOlder,
  );
}

/// The conversation [conversationId] of the signed-in user [userId], open on
/// screen: its latest messages, then older ones on demand, kept up to date
/// live and marked as read while it shows.
///
/// After each (re)connection the latest page is loaded again, since messages
/// sent meanwhile are never sent live; every message is merged by id.
@riverpod
class ConversationController extends _$ConversationController {
  /// Live events that came before the first page: applied after it.
  final List<MessageEvent> _early = [];

  /// The messages the user reported while the conversation is open. A load
  /// or a live change may still bring one back, if it left before the
  /// report reached the server: they stay out until the screen closes.
  final Set<String> _hidden = {};
  bool _loaded = false;
  Timer? _readTimer;

  @override
  Future<ConversationView> build(String userId, String conversationId) async {
    _early.clear();
    _loaded = false;
    final repository = ref.watch(messagesRepositoryProvider);
    // Listened to before the first page, so that nothing sent meanwhile is
    // missed.
    final subscription = repository
        .watchMessages(conversationId)
        .listen(
          _onEvent,
          // A cut: the stream reconnects by itself, and says so.
          onError: (Object _) {},
        );
    ref.onDispose(() {
      _readTimer?.cancel();
      unawaited(subscription.cancel());
    });

    final latest = await repository.fetchMessages(conversationId);
    var messages = mergeMessages(const [], latest);
    for (final event in _early) {
      if (event case MessageReceived(:final message)) {
        messages = mergeMessages(messages, [message]);
      }
    }
    _early.clear();
    _loaded = true;
    _markAsReadSoon();
    return ConversationView(
      messages: _visible(messages),
      hasOlder: latest.length >= BusinessRules.messagesPageSize,
    );
  }

  /// Loads the page of messages before the oldest one shown.
  Future<void> loadOlder() async {
    final view = state.value;
    if (view == null ||
        !view.hasOlder ||
        view.loadingOlder ||
        view.messages.isEmpty) {
      return;
    }
    state = AsyncData(view.copyWith(loadingOlder: true));
    try {
      final older = await ref
          .read(messagesRepositoryProvider)
          .fetchMessages(conversationId, before: view.messages.first.sentAt);
      _update(
        (current) => current.copyWith(
          messages: mergeMessages(current.messages, older),
          hasOlder: older.length >= BusinessRules.messagesPageSize,
          loadingOlder: false,
        ),
      );
    } on AppFailure {
      // Scrolling up again tries again.
      _update((current) => current.copyWith(loadingOlder: false));
    }
  }

  /// Sends [body] and shows it at once. Returns why it failed, if it did:
  /// the text then stays with the user.
  Future<AppFailure?> send(String body) async {
    try {
      final id = await ref
          .read(messagesRepositoryProvider)
          .sendMessage(conversationId, body);
      // The live event of the server replaces it, with the server's time.
      final sent = Message(
        id: id,
        conversationId: conversationId,
        senderId: userId,
        sentAt: DateTime.now(),
        body: body.trim(),
      );
      _update(
        (current) =>
            current.copyWith(messages: mergeMessages(current.messages, [sent])),
      );
      return null;
    } on AppFailure catch (failure) {
      return failure;
    }
  }

  /// Takes [messageId] out of the conversation once the user reported it,
  /// as the server already does for every later load. The list of
  /// conversations reloads too, in case it was the last message.
  Future<void> hide(String messageId) async {
    _hidden.add(messageId);
    // Filtered out by _update.
    _update((current) => current);
    await ref.read(conversationsControllerProvider(userId).notifier).refresh();
  }

  /// Deletes a message of the user, for everyone. Returns why it failed, if
  /// it did.
  Future<AppFailure?> delete(Message message) async {
    try {
      await ref.read(messagesRepositoryProvider).deleteMessage(message.id);
      _update(
        (current) => current.copyWith(
          messages: mergeMessages(current.messages, [
            message.copyWith(body: null),
          ]),
        ),
      );
      return null;
    } on AppFailure catch (failure) {
      return failure;
    }
  }

  void _onEvent(MessageEvent event) {
    if (!_loaded) {
      _early.add(event);
      return;
    }
    switch (event) {
      case MessageReceived(:final message):
        _update(
          (current) => current.copyWith(
            messages: mergeMessages(current.messages, [message]),
          ),
        );
        if (message.senderId != userId) _markAsReadSoon();
      case LiveConnected():
        unawaited(_catchUp());
    }
  }

  /// Loads the latest page again, for the messages sent while the live
  /// connection was down.
  Future<void> _catchUp() async {
    try {
      final latest = await ref
          .read(messagesRepositoryProvider)
          .fetchMessages(conversationId);
      _update(
        (current) =>
            current.copyWith(messages: mergeMessages(current.messages, latest)),
      );
      _markAsReadSoon();
    } on AppFailure {
      // The next reconnection tries again.
    }
  }

  /// Marks the conversation as read once messages stop coming, then updates
  /// the list of conversations and its unread badges.
  void _markAsReadSoon() {
    _readTimer?.cancel();
    _readTimer = Timer(BusinessRules.markAsReadDelay, () async {
      try {
        await ref.read(messagesRepositoryProvider).markAsRead(conversationId);
        if (!ref.mounted) return;
        await ref
            .read(conversationsControllerProvider(userId).notifier)
            .refresh();
      } on AppFailure {
        // Read later: the badge waits until the next time.
      }
    });
  }

  void _update(ConversationView Function(ConversationView current) change) {
    final current = state.value;
    if (current == null || !ref.mounted) return;
    final changed = change(current);
    state = AsyncData(changed.copyWith(messages: _visible(changed.messages)));
  }

  /// [messages] without those the user reported.
  List<Message> _visible(List<Message> messages) => [
    for (final message in messages)
      if (!_hidden.contains(message.id)) message,
  ];
}
