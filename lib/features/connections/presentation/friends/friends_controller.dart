import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/utils/text_search.dart';
import 'package:evasion/features/connections/data/supabase_connections_repository.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'friends_controller.g.dart';

/// The signed-in user's friends, in alphabetical order whatever the accents.
/// Loaded each time the list opens, so a friend just made shows.
@riverpod
class FriendsController extends _$FriendsController {
  @override
  Future<List<Friend>> build() async {
    final friends = await ref
        .watch(connectionsRepositoryProvider)
        .fetchFriends();
    return [...friends]
      ..sort((a, b) => compareNames(a.displayName, b.displayName));
  }

  /// Removes [friendId] from the user's friends, without telling them.
  /// Returns why it failed, if it did: the list then stays as it was.
  Future<AppFailure?> remove(String friendId) async {
    try {
      await ref.read(connectionsRepositoryProvider).removeFriend(friendId);
    } on AppFailure catch (failure) {
      return failure;
    }
    if (!ref.mounted) return null;
    if (state.value case final friends?) {
      state = AsyncData([
        for (final friend in friends)
          if (friend.userId != friendId) friend,
      ]);
    }
    return null;
  }
}
