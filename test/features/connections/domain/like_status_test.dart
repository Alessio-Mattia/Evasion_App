import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/features/connections/domain/like.dart';
import 'package:evasion/features/connections/domain/like_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const friend = Friend(
    userId: 'noe',
    displayName: 'Noé',
    age: 22,
    isStudentVerified: false,
  );
  final like = PendingLike(
    userId: 'noe',
    displayName: 'Noé',
    age: 22,
    isStudentVerified: false,
    likedAt: DateTime.utc(2026, 12, 21),
  );
  final match = MatchedFriend(
    userId: 'noe',
    displayName: 'Noé',
    age: 22,
    isStudentVerified: false,
    matchedAt: DateTime.utc(2026, 12, 21),
  );

  LikeStatus statusOf(
    String userId, {
    List<PendingLike> likes = const [],
    List<MatchedFriend> matches = const [],
  }) =>
      LikeStatus.of(userId, friends: [friend], likes: likes, matches: matches);

  test('someone who is not a friend cannot be liked', () {
    expect(statusOf('lea', likes: [like]), isA<NotFriend>());
  });

  test('a friend is liked or not', () {
    expect(statusOf('noe'), isA<NotLiked>());
    expect(statusOf('noe', likes: [like]), isA<Liked>());
  });

  test('a match wins over a like read just before it', () {
    expect(statusOf('noe', likes: [like], matches: [match]), isA<Matched>());
  });
}
