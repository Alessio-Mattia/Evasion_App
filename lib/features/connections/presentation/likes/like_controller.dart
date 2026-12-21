import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/connections/data/supabase_connections_repository.dart';
import 'package:evasion/features/connections/data/supabase_likes_repository.dart';
import 'package:evasion/features/connections/domain/like_status.dart';
import 'package:evasion/features/connections/presentation/likes/likes_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'like_controller.g.dart';

/// The user's like to [userId], and their match. Loaded again when the app
/// comes back to the front: a match may have come meanwhile.
@riverpod
class LikeController extends _$LikeController {
  @override
  Future<LikeStatus> build(String userId) {
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    return _load();
  }

  Future<LikeStatus> _load() async {
    final connections = ref.read(connectionsRepositoryProvider);
    final repository = ref.read(likesRepositoryProvider);
    final friends = await connections.fetchFriends();
    if (!friends.any((friend) => friend.userId == userId)) {
      return const NotFriend();
    }
    // The likes before the matches: a like that becomes a match in between
    // is then in both, never in neither.
    final likes = await repository.fetchPendingLikes();
    final matches = await repository.fetchMatches();
    return LikeStatus.of(
      userId,
      friends: friends,
      likes: likes,
      matches: matches,
    );
  }

  /// Loads the status again. A failure keeps the one shown.
  Future<void> refresh() async {
    try {
      final status = await _load();
      if (ref.mounted) state = AsyncData(status);
    } on AppFailure {
      // The next refresh will tell.
    }
  }

  /// Likes the person, or changes the message of the like. Returns whether
  /// it makes a match, or why it failed.
  Future<({bool matched, AppFailure? failure})> like(String message) async {
    try {
      final matched = await ref
          .read(likesRepositoryProvider)
          .likeFriend(userId, message: message);
      if (ref.mounted) await _reloadAfterChange();
      return (matched: matched, failure: null);
    } on AppFailure catch (failure) {
      return (matched: false, failure: failure);
    }
  }

  /// Removes the like. Returns why it failed, if it did.
  Future<AppFailure?> removeLike() =>
      _change(() => ref.read(likesRepositoryProvider).removeLike(userId));

  /// Cancels the match: the other is told. Returns why it failed, if it did.
  Future<AppFailure?> cancelMatch() =>
      _change(() => ref.read(likesRepositoryProvider).cancelMatch(userId));

  Future<AppFailure?> _change(Future<void> Function() action) async {
    try {
      await action();
    } on AppFailure catch (failure) {
      // What is shown may be out of date, for example a match since.
      if (ref.mounted) await refresh();
      return failure;
    }
    if (ref.mounted) await _reloadAfterChange();
    return null;
  }

  /// Unlike [refresh], a failure shows: the status before the change would
  /// be wrong. The page of likes, which may be under the profile, reloads
  /// too.
  Future<void> _reloadAfterChange() async {
    ref.invalidate(likesControllerProvider);
    final status = await AsyncValue.guard(_load);
    if (ref.mounted) state = status;
  }
}
