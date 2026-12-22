import 'package:evasion/core/moderation/blocked_user_ids.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/chat/domain/chat_member.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_authors.dart';
import 'package:evasion/features/chat/presentation/conversation/composer.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_controller.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_header.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_listing.dart';
import 'package:evasion/features/chat/presentation/conversation/message_actions_bar.dart';
import 'package:evasion/features/chat/presentation/conversation/message_list.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/chat/presentation/messages_empty.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A conversation: with a friend, or the chat of a group or an event. Its
/// details (who, whether the user can still write) come from the list of
/// conversations, already loaded.
class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({
    required this.userId,
    required this.conversationId,
    this.loadMembers,
    this.onOpenProfile,
    this.onOpenGroup,
    this.onReport,
    super.key,
  });

  /// Provided by the router, so that this feature does not depend on auth.
  final String userId;
  final String conversationId;

  /// Provided by the router, which knows the groups: signs the messages of
  /// a group or an event.
  final ChatMembersLoader? loadMembers;

  /// Opens the profile of the friend of a private conversation.
  final ValueChanged<String>? onOpenProfile;

  /// Provided by the router, which knows the groups: opens the page of the
  /// private group of this chat.
  final ValueChanged<String>? onOpenGroup;

  /// Provided by the router, which knows the moderation: reports a message
  /// of someone else. True once the report is sent.
  final Future<bool> Function(String messageId)? onReport;

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen>
    with ConversationListing {
  /// Who signs the messages, once known to be a group's or an event's chat.
  ChatAuthors? _authors;

  /// The message whose actions show in the top bar.
  Message? _selected;

  /// The folds of messages of people blocked that the user chose to show,
  /// until the conversation closes.
  final Set<String> _revealed = {};

  ConversationControllerProvider get _provider =>
      conversationControllerProvider(widget.userId, widget.conversationId);

  ConversationSummary? _summary() => ref
      .read(conversationsControllerProvider(widget.userId))
      .value
      ?.where((conversation) => conversation.id == widget.conversationId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    // The messages and the details both decide whose names are needed.
    ref
      ..listenManual(_provider, (_, _) => _seeAuthors(), fireImmediately: true)
      ..listenManual(
        conversationsControllerProvider(widget.userId),
        (_, _) => _seeAuthors(),
        fireImmediately: true,
      );
    checkListing();
  }

  /// Loads the names of the members the first time, and again when someone
  /// unknown writes.
  void _seeAuthors() {
    final party = _summary()?.party;
    final load = widget.loadMembers;
    final messages = ref.read(_provider).value?.messages;
    if (party == null || party is FriendParty || load == null) return;
    _authors ??= ChatAuthors(
      load: () => load(party),
      me: widget.userId,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    if (messages != null) _authors!.see(messages);
  }

  void _select(Message? message) => setState(() => _selected = message);

  Future<void> _delete(Message message) async {
    _select(null);
    if (!await confirmMessageDeletion(context) || !mounted) return;
    final failure = await ref.read(_provider.notifier).delete(message);
    if (failure != null && mounted) showFailureSnackBar(context, failure);
  }

  /// Reports [message], then takes it out of the conversation.
  Future<void> _report(Message message) async {
    _select(null);
    final sent = await widget.onReport!(message.id);
    if (sent && mounted) await ref.read(_provider.notifier).hide(message.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final listed = ref
        .watch(conversationsControllerProvider(widget.userId))
        .value;
    final summary = listed
        ?.where((conversation) => conversation.id == widget.conversationId)
        .firstOrNull;
    final party = summary?.party;
    final controller = ref.read(_provider.notifier);
    final selected = _selected;
    final mine = selected?.senderId == widget.userId;
    // Waited for in a group or an event's chat, so that no message of
    // someone blocked shows before it folds. Nobody when it cannot load.
    final blocked = ref.watch(blockedUserIdsProvider);
    final waitBlocked =
        party is! FriendParty && !blocked.hasValue && !blocked.hasError;

    return PopScope(
      // Back first closes the actions on a selected message.
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(null);
      },
      child: Scaffold(
        appBar: selected != null
            ? MessageActionsBar(
                onClose: () => _select(null),
                onDelete: mine ? () => _delete(selected) : null,
                onReport: !mine && widget.onReport != null
                    ? () => _report(selected)
                    : null,
              )
            : AppBar(
                titleSpacing: 0,
                title: ConversationHeader(
                  party: party,
                  onTap: switch (party) {
                    FriendParty(:final friendId)
                        when widget.onOpenProfile != null =>
                      () => widget.onOpenProfile!(friendId),
                    GroupParty(:final groupId)
                        when widget.onOpenGroup != null =>
                      () => widget.onOpenGroup!(groupId),
                    _ => null,
                  },
                ),
              ),
        body: Column(
          children: [
            Expanded(
              child: switch (ref.watch(_provider)) {
                AsyncValue(:final value?) when !waitBlocked => MessageList(
                  view: value,
                  me: widget.userId,
                  authors: party is FriendParty ? null : _authors,
                  onLoadOlder: controller.loadOlder,
                  selectedId: selected?.id,
                  onSelect: _select,
                  blocked: blocked.value ?? const {},
                  revealed: _revealed,
                  onReveal: (id) => setState(() => _revealed.add(id)),
                ),
                AsyncValue(:final error?) => MessagesEmpty(
                  message: failureMessage(context, error),
                  action: FilledButton(
                    onPressed: () => ref.invalidate(_provider),
                    child: Text(l10n.retry),
                  ),
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
            // No longer among the user's conversations.
            if (listingChecked && listed != null && summary == null)
              ClosedComposer(l10n.conversationGone)
            else if (summary == null || summary.canWrite)
              Composer(onSend: send)
            else
              ClosedComposer(l10n.conversationCannotWrite),
          ],
        ),
      ),
    );
  }
}
