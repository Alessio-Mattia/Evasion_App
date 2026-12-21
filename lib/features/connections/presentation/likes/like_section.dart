import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/connections/domain/like.dart';
import 'package:evasion/features/connections/domain/like_status.dart';
import 'package:evasion/features/connections/presentation/likes/like_cards.dart';
import 'package:evasion/features/connections/presentation/likes/like_confirm_dialog.dart';
import 'package:evasion/features/connections/presentation/likes/like_controller.dart';
import 'package:evasion/features/connections/presentation/likes/like_sheet.dart';
import 'package:evasion/features/connections/presentation/likes/match_dialog.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// On the profile of a friend: likes them, or shows the like or the match,
/// and what the user can do about it. Nothing for someone who is not a
/// friend.
class LikeSection extends ConsumerWidget {
  const LikeSection({required this.userId, required this.onWrite, super.key});

  final String userId;

  /// Provided by the router, which knows the conversations: opens the one
  /// with this person. Throws an `AppFailure`.
  final Future<void> Function() onWrite;

  Future<void> _like(
    BuildContext context,
    WidgetRef ref, {
    required String name,
    PendingLike? liked,
  }) async {
    final matched = await showLikeSheet(
      context,
      userId: userId,
      name: name,
      isLiked: liked != null,
      message: liked?.message,
    );
    if (matched && context.mounted) await _showMatch(context, ref);
  }

  /// Shows the match just made, if there is one.
  Future<void> _showMatch(BuildContext context, WidgetRef ref) async {
    final status = ref.read(likeControllerProvider(userId)).value;
    if (status is! Matched) return;
    final write = await showMatchDialog(context, status.match);
    if (write && context.mounted) await _write(context);
  }

  Future<void> _write(BuildContext context) async {
    try {
      await onWrite();
    } on AppFailure catch (failure) {
      if (context.mounted) showFailureSnackBar(context, failure);
    }
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    PendingLike like,
  ) async {
    final l10n = AppLocalizations.of(context);
    final failure = await showLikeConfirmDialog(
      context,
      title: l10n.likeRemoveTitle(like.displayName),
      body: l10n.likeRemoveBody(BusinessRules.likeCooldownAfterRemoval.inDays),
      confirm: l10n.likeRemove,
      action: ref.read(likeControllerProvider(userId).notifier).removeLike,
    );
    if (failure == null || !context.mounted) return;
    // They liked the user back in the meantime: tell the match instead.
    if (ref.read(likeControllerProvider(userId)).value is Matched) {
      await _showMatch(context, ref);
    } else {
      showFailureSnackBar(context, failure);
    }
  }

  Future<void> _cancelMatch(
    BuildContext context,
    WidgetRef ref,
    MatchedFriend match,
  ) async {
    final l10n = AppLocalizations.of(context);
    final failure = await showLikeConfirmDialog(
      context,
      title: l10n.matchCancelTitle,
      body: l10n.matchCancelBody(match.displayName),
      confirm: l10n.matchCancel,
      action: ref.read(likeControllerProvider(userId).notifier).cancelMatch,
    );
    if (failure != null && context.mounted) {
      showFailureSnackBar(context, failure);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = likeControllerProvider(userId);
    final card = switch (ref.watch(provider)) {
      // Before the value, which may be the one before a change.
      AsyncValue(:final error?) => LikeFailureCard(
        error: error,
        onRetry: () => ref.invalidate(provider),
      ),
      AsyncValue(value: NotLiked(:final friend)) => NotLikedCard(
        onLike: () => unawaited(_like(context, ref, name: friend.displayName)),
      ),
      AsyncValue(value: Liked(:final like)) => LikedCard(
        like: like,
        onEdit: () =>
            unawaited(_like(context, ref, name: like.displayName, liked: like)),
        onRemove: () => unawaited(_remove(context, ref, like)),
      ),
      AsyncValue(value: Matched(:final match)) => MatchedCard(
        match: match,
        onWrite: () => unawaited(_write(context)),
        onCancel: () => unawaited(_cancelMatch(context, ref, match)),
      ),
      // Not a friend, or loading.
      _ => null,
    };
    if (card == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 20, right: 16),
      child: card,
    );
  }
}
