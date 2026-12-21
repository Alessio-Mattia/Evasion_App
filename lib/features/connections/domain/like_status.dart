import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/features/connections/domain/like.dart';

/// Where the signed-in user stands with someone. It never tells that the
/// other liked the user: only a match does.
sealed class LikeStatus {
  const LikeStatus();

  /// The status with [userId], from the user's lists.
  factory LikeStatus.of(
    String userId, {
    required List<Friend> friends,
    required List<PendingLike> likes,
    required List<MatchedFriend> matches,
  }) {
    // The match first: a like read just before it may still be in [likes].
    for (final match in matches) {
      if (match.userId == userId) return Matched(match);
    }
    for (final like in likes) {
      if (like.userId == userId) return Liked(like);
    }
    for (final friend in friends) {
      if (friend.userId == userId) return NotLiked(friend);
    }
    return const NotFriend();
  }
}

/// Not a friend: they cannot be liked.
class NotFriend extends LikeStatus {
  const NotFriend();
}

/// A friend the user can like.
class NotLiked extends LikeStatus {
  const NotLiked(this.friend);

  final Friend friend;
}

/// A friend the user liked, without a match.
class Liked extends LikeStatus {
  const Liked(this.like);

  final PendingLike like;
}

/// A friend who liked the user back.
class Matched extends LikeStatus {
  const Matched(this.match);

  final MatchedFriend match;
}
