import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'conversations_controller.g.dart';

/// The conversations of the signed-in user [userId], the most recently active
/// first, kept up to date live: each message sent, deleted or received, and
/// each reconnection, reloads them, since only the server knows the unread
/// counts. A burst of messages within
/// `BusinessRules.conversationsReloadDelay` reloads them once.
///
/// Keyed by user, so that another account signing in on the same phone
/// starts from nothing, never from the previous one's conversations. The
/// tab bar keeps it alive while the tabs show, for the unread badge; it is
/// disposed, with its live connection, once the user signs out.
@riverpod
class ConversationsController extends _$ConversationsController {
  /// The load under way, if any: whoever asks for another one meanwhile
  /// waits for it, and for the one after it.
  Future<void>? _reloading;
  bool _loadAgain = false;
  Timer? _reloadTimer;

  @override
  Future<List<ConversationSummary>> build(String userId) async {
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

  /// The id of the conversation with [friendId], created the first time,
  /// once it is in the list: its screen takes its details from there.
  /// Throws an `AppFailure`, such as `PermissionDeniedFailure` for someone
  /// who is no longer a friend.
  Future<String> open(String friendId) async {
    final id = await ref
        .read(messagesRepositoryProvider)
        .openConversation(friendId);
    final known = state.value?.any((conversation) => conversation.id == id);
    if (!(known ?? false)) await _reload();
    return id;
  }

  /// Messages often come in bursts: one load at a time, and one more after
  /// it if anything came meanwhile. Completes once the list includes
  /// everything up to the call.
  Future<void> _reload() {
    if (_reloading case final reloading?) {
      _loadAgain = true;
      return reloading;
    }
    return _reloading = _load().whenComplete(() => _reloading = null);
  }

  Future<void> _load() async {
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
    }
  }
}

/// Unread messages of the user, in their private conversations (with friends
/// and in private groups) and in the chats of their events.
typedef UnreadCounts = ({int private, int events});

/// The unread messages of the signed-in user [userId].
@riverpod
UnreadCounts unreadCounts(Ref ref, String userId) {
  final conversations =
      ref.watch(conversationsControllerProvider(userId)).value ??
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
