import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/connections/data/supabase_likes_repository.dart';
import 'package:evasion/features/connections/domain/like.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'likes_controller.g.dart';

/// The user's matches, and their likes without a match, the most recent
/// first.
typedef LikesOverview = ({
  List<MatchedFriend> matches,
  List<PendingLike> likes,
});

/// The user's likes and matches. Loaded again when the app comes back to the
/// front: a match may have come meanwhile.
@riverpod
class LikesController extends _$LikesController {
  @override
  Future<LikesOverview> build() {
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    return _load();
  }

  Future<LikesOverview> _load() async {
    final repository = ref.read(likesRepositoryProvider);
    // The likes before the matches: a like that becomes a match in between
    // is then in both, never in neither. It only shows as a match.
    final likes = await repository.fetchPendingLikes();
    final matches = await repository.fetchMatches();
    final matched = {for (final match in matches) match.userId};
    return (
      matches: matches,
      likes: [
        for (final like in likes)
          if (!matched.contains(like.userId)) like,
      ],
    );
  }

  /// Loads the lists again. A failure keeps those shown.
  Future<void> refresh() async {
    try {
      final overview = await _load();
      if (ref.mounted) state = AsyncData(overview);
    } on AppFailure {
      // The next refresh will tell.
    }
  }
}
