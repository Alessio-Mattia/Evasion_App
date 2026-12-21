import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:evasion/features/moderation/domain/blocks_repository.dart';

/// Keeps the user's blocks in memory, for tests of controllers and screens.
/// Like the server, blocking again does nothing, and the user cannot block
/// themselves.
class FakeBlocksRepository implements BlocksRepository {
  FakeBlocksRepository({this.me = 'me'});

  /// The signed-in user.
  final String me;

  /// The names of people, as `my_blocked_people` gives them; someone
  /// missing has no name.
  final Map<String, String> names = {};

  /// The people blocked, the latest first.
  final List<BlockedPerson> blocked = [];

  /// Set to make the next calls fail, for example with `NetworkFailure`.
  AppFailure? failure;

  /// Set to make blocking take this long, as over a slow network.
  Duration? delay;

  /// Set to make loading the people blocked take this long.
  Duration? fetchDelay;

  /// The ids of the people blocked.
  Set<String> get blockedIds => {for (final person in blocked) person.userId};

  @override
  Future<void> block(String userId) async {
    if (delay case final delay?) await Future<void>.delayed(delay);
    if (failure case final failure?) throw failure;
    if (userId == me) throw const InvalidInputFailure();
    if (blockedIds.contains(userId)) return;
    blocked.insert(
      0,
      BlockedPerson(
        userId: userId,
        blockedAt: DateTime.now(),
        displayName: names[userId],
      ),
    );
  }

  @override
  Future<void> unblock(String userId) async {
    if (failure case final failure?) throw failure;
    blocked.removeWhere((person) => person.userId == userId);
  }

  @override
  Future<List<BlockedPerson>> fetchBlocked() async {
    if (fetchDelay case final delay?) await Future<void>.delayed(delay);
    if (failure case final failure?) throw failure;
    return List.of(blocked);
  }
}
