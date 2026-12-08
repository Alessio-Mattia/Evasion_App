import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/chat/domain/chat_member.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_authors.dart';
import 'package:evasion/features/chat/presentation/conversation/composer.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_controller.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_header.dart';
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

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  /// Who signs the messages, once known to be a group's or an event's chat.
  ChatAuthors? _authors;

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

  Future<void> _delete(Message message) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.conversationDeleteTitle),
        content: Text(l10n.conversationDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.conversationDelete),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    final failure = await ref.read(_provider.notifier).delete(message);
    if (failure != null && mounted) showFailureSnackBar(context, failure);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final summary = ref
        .watch(conversationsControllerProvider(widget.userId))
        .value
        ?.where((conversation) => conversation.id == widget.conversationId)
        .firstOrNull;
    final party = summary?.party;
    final controller = ref.read(_provider.notifier);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: ConversationHeader(
          party: party,
          onTap: switch (party) {
            FriendParty(:final friendId) when widget.onOpenProfile != null =>
              () => widget.onOpenProfile!(friendId),
            _ => null,
          },
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: switch (ref.watch(_provider)) {
              AsyncValue(:final value?) => MessageList(
                view: value,
                me: widget.userId,
                authors: party is FriendParty ? null : _authors,
                onLoadOlder: controller.loadOlder,
                onDelete: _delete,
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
          if (summary == null || summary.canWrite)
            Composer(onSend: controller.send)
          else
            ClosedComposer(l10n.conversationCannotWrite),
        ],
      ),
    );
  }
}
