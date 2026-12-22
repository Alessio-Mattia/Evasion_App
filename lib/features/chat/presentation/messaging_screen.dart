import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/core/moderation/blocked_user_ids.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/presentation/conversation_tile.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/chat/presentation/messages_empty.dart';
import 'package:evasion/features/chat/presentation/messages_tab_buttons.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The messages: private conversations, with friends and in private groups,
/// and the chats of the user's events, in two separate tabs so that a public
/// event's chat is never taken for a private one.
class MessagingScreen extends ConsumerWidget {
  const MessagingScreen({
    required this.userId,
    this.privateHeader,
    this.onNewGroup,
    this.onRefresh,
    super.key,
  });

  /// Provided by the router, so that this feature does not depend on auth.
  final String userId;

  /// Above the private conversations, such as the invitations to groups.
  final Widget? privateHeader;

  /// Creates a private group: a round button on the private tab.
  final VoidCallback? onNewGroup;

  /// Loads again, on a pull, what the router added.
  final Future<void> Function()? onRefresh;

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
              CountedTab(label: l10n.messagesTabPrivate, count: unread.private),
              CountedTab(label: l10n.messagesTabEvents, count: unread.events),
            ],
          ),
        ),
        floatingActionButton: switch (onNewGroup) {
          final onNewGroup? => NewGroupButton(onPressed: onNewGroup),
          null => null,
        },
        body: TabBarView(
          children: [
            _ConversationList(
              userId: userId,
              events: false,
              header: privateHeader,
              onRefresh: onRefresh,
            ),
            _ConversationList(userId: userId, events: true),
          ],
        ),
      ),
    );
  }
}

/// The private conversations, or the chats of events.
class _ConversationList extends ConsumerWidget {
  const _ConversationList({
    required this.userId,
    required this.events,
    this.header,
    this.onRefresh,
  });

  final String userId;
  final bool events;
  final Widget? header;
  final Future<void> Function()? onRefresh;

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
          onRefresh: () async {
            await Future.wait([controller.refresh(), ?onRefresh?.call()]);
          },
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
      if (events) return const EventChatsEmpty();
      return switch (header) {
        final header? => Column(
          children: [
            header,
            const Expanded(child: PrivateChatsEmpty()),
          ],
        ),
        null => const PrivateChatsEmpty(),
      };
    }
    final shift = header == null ? 0 : 1;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: conversations.length + shift,
      itemBuilder: (context, index) {
        if (index < shift) return header;
        final conversation = conversations[index - shift];
        return ConversationTile(
          conversation: conversation,
          blocked: blocked,
          onTap: () => context.push(AppRoutes.conversation(conversation.id)),
        );
      },
    );
  }
}
