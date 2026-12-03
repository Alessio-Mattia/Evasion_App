import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'conversations_controller.g.dart';

/// The user's conversations, the most recently active first, kept up to date
/// live: each message sent, deleted or received, and each reconnection,
/// reloads them, since only the server knows the unread counts. A burst of
/// messages within `BusinessRules.conversationsReloadDelay` reloads them
/// once. Kept while the tabs show, for the unread badge of the messages tab.
@Riverpod(keepAlive: true)
class ConversationsController extends _$ConversationsController {
  bool _loading = false;
  bool _loadAgain = false;
  Timer? _reloadTimer;

  @override
  Future<List<ConversationSummary>> build() async {
    final repository = ref.watch(messagesRepositoryProvider);
    final subscription = repository.watchAllMessages().listen(
      (_) => _reloadSoon(),
      // A cut of the live connection: it reconnects by itself, and says so.
      onError: (Object _) {},
    );
    ref.onDispose(() {
      _reloadTimer?.cancel();
      unawaited(subscription.cancel());
    });
    return repository.fetchConversations();
  }

  void _reloadSoon() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(
      BusinessRules.conversationsReloadDelay,
      () => unawaited(_reload()),
    );
  }

  /// Loads the conversations again, for example on a pull to refresh. A
  /// failure keeps the ones shown.
  Future<void> refresh() => _reload();

  /// Messages often come in bursts: one load at a time, and one more after
  /// it if anything came meanwhile.
  Future<void> _reload() async {
    if (_loading) {
      _loadAgain = true;
      return;
    }
    _loading = true;
    try {
      do {
        _loadAgain = false;
        final conversations = await ref
            .read(messagesRepositoryProvider)
            .fetchConversations();
        if (!ref.mounted) return;
        state = AsyncData(conversations);
      } while (_loadAgain);
    } on AppFailure {
      // The next message or reconnection tries again.
    } finally {
      _loading = false;
    }
  }
}

/// Unread messages of the user, in their private conversations (with friends
/// and in private groups) and in the chats of their events.
typedef UnreadCounts = ({int private, int events});

@Riverpod(keepAlive: true)
UnreadCounts unreadCounts(Ref ref) {
  final conversations =
      ref.watch(conversationsControllerProvider).value ??
      const <ConversationSummary>[];
  var private = 0;
  var events = 0;
  for (final conversation in conversations) {
    switch (conversation.party) {
      case FriendParty() || GroupParty():
        private += conversation.unreadCount;
      case EventParty():
        events += conversation.unreadCount;
    }
  }
  return (private: private, events: events);
}
