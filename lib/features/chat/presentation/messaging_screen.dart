import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/core/moderation/blocked_user_ids.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/presentation/conversation_tile.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/chat/presentation/messages_empty.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The messages: private conversations, with friends and in private groups,
/// and the chats of the user's events, in two separate tabs so that a public
/// event's chat is never taken for a private one.
class MessagingScreen extends ConsumerWidget {
  const MessagingScreen({required this.userId, super.key});

  /// Provided by the router, so that this feature does not depend on auth.
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unread = ref.watch(unreadCountsProvider(userId));

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.tabMessages),
          actions: [
            IconButton(
              icon: const Icon(Icons.favorite_border),
              tooltip: l10n.likesTitle,
              onPressed: () => context.push(AppRoutes.likes),
            ),
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: l10n.friendsWrite,
              onPressed: () => context.push(AppRoutes.friends),
            ),
            IconButton(
              icon: const Icon(Icons.qr_code_2),
              tooltip: l10n.connectOpen,
              onPressed: () => context.push(AppRoutes.connect),
            ),
          ],
          bottom: TabBar(
            tabs: [
              _CountedTab(
                label: l10n.messagesTabPrivate,
                count: unread.private,
              ),
              _CountedTab(label: l10n.messagesTabEvents, count: unread.events),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _ConversationList(userId: userId, events: false),
            _ConversationList(userId: userId, events: true),
          ],
        ),
      ),
    );
  }
}

/// A tab and its unread messages, if any.
class _CountedTab extends StatelessWidget {
  const _CountedTab({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text(label),
          if (count > 0)
            Semantics(
              label: AppLocalizations.of(context).unreadMessages(count),
              child: ExcludeSemantics(
                child: Badge(label: Text(count > 99 ? '99+' : '$count')),
              ),
            ),
        ],
      ),
    );
  }
}

/// The private conversations, or the chats of events.
class _ConversationList extends ConsumerWidget {
  const _ConversationList({required this.userId, required this.events});

  final String userId;
  final bool events;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = conversationsControllerProvider(userId);
    final controller = ref.read(provider.notifier);
    final blocked = ref.watch(blockedUserIdsProvider);
    return switch (ref.watch(provider)) {
      AsyncValue(:final value?) => switch (value
          .where(
            (conversation) =>
                conversation.isListed &&
                (conversation.party is EventParty) == events,
          )
          .toList()) {
        // Waited for when a group or an event's chat shows, so that no
        // preview of someone blocked shows before it folds. Nobody when it
        // cannot load.
        final conversations
            when !blocked.hasValue &&
                !blocked.hasError &&
                conversations.any(
                  (conversation) => conversation.party is! FriendParty,
                ) =>
          const Center(child: CircularProgressIndicator()),
        final conversations => RefreshIndicator(
          onRefresh: controller.refresh,
          child: _list(conversations, blocked.value ?? const {}),
        ),
      },
      AsyncValue(:final error?) => MessagesEmpty(
        message: failureMessage(context, error),
        action: FilledButton(
          onPressed: () => ref.invalidate(provider),
          child: Text(AppLocalizations.of(context).retry),
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _list(List<ConversationSummary> conversations, Set<String> blocked) {
    if (conversations.isEmpty) {
      return events ? const EventChatsEmpty() : const PrivateChatsEmpty();
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: conversations.length,
      itemBuilder: (context, index) {
        final conversation = conversations[index];
        return ConversationTile(
          conversation: conversation,
          blocked: blocked,
          onTap: () => context.push(AppRoutes.conversation(conversation.id)),
        );
      },
    );
  }
}
