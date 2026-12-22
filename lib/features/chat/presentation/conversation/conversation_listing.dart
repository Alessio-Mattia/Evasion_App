import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_controller.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tells whether the open conversation is still among the user's: one
/// missing once checked is gone, such as the chat of a group the user was
/// removed from.
mixin ConversationListing on ConsumerState<ConversationScreen> {
  /// Whether the conversation was checked to be listed: until then, one
  /// missing from the list may only be new.
  bool listingChecked = false;

  /// Loads the conversations again when this one is not among them, such
  /// as one just started by a friend. Called once, as the screen opens.
  void checkListing() => unawaited(
    Future(() async {
      final listed = ref
          .read(conversationsControllerProvider(widget.userId))
          .value
          ?.any((conversation) => conversation.id == widget.conversationId);
      if (listed != true) await _reloadList();
      if (mounted) setState(() => listingChecked = true);
    }),
  );

  Future<void> _reloadList() => ref
      .read(conversationsControllerProvider(widget.userId).notifier)
      .refresh();

  /// Sends [body]. Refused, the conversation may be gone: the list tells.
  Future<AppFailure?> send(String body) async {
    final failure = await ref
        .read(
          conversationControllerProvider(
            widget.userId,
            widget.conversationId,
          ).notifier,
        )
        .send(body);
    if (failure is PermissionDeniedFailure || failure is NotFoundFailure) {
      await _reloadList();
    }
    return failure;
  }
}
