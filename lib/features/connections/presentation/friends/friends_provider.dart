import 'package:evasion/core/utils/text_search.dart';
import 'package:evasion/features/connections/data/supabase_connections_repository.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'friends_provider.g.dart';

/// The signed-in user's friends, in alphabetical order whatever the accents.
/// Loaded each time the list opens, so a friend just made shows.
@riverpod
Future<List<Friend>> friends(Ref ref) async {
  final friends = await ref.watch(connectionsRepositoryProvider).fetchFriends();
  return [...friends]
    ..sort((a, b) => compareNames(a.displayName, b.displayName));
}
