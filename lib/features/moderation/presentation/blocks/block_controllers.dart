import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/data/supabase_blocks_repository.dart';
import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'block_controllers.g.dart';

/// Blocks someone. The state is loading while it goes.
@riverpod
class BlockController extends _$BlockController {
  @override
  FutureOr<void> build() {}

  /// Blocks [userId]. Returns why it failed, if it did.
  Future<AppFailure?> block(String userId) async {
    if (state.isLoading) return null;
    state = const AsyncLoading();
    AppFailure? failure;
    try {
      await ref.read(blocksRepositoryProvider).block(userId);
      // The list of the people blocked, if it shows, has one more.
      ref.invalidate(blockedPeopleControllerProvider);
    } on AppFailure catch (error) {
      failure = error;
    }
    if (ref.mounted) state = const AsyncData(null);
    return failure;
  }
}

/// The people the user blocked, the latest first, to unblock them.
@riverpod
class BlockedPeopleController extends _$BlockedPeopleController {
  @override
  Future<List<BlockedPerson>> build() =>
      ref.watch(blocksRepositoryProvider).fetchBlocked();

  /// Unblocks [userId]. Returns why it failed, if it did: the list then
  /// stays as it was.
  Future<AppFailure?> unblock(String userId) async {
    try {
      await ref.read(blocksRepositoryProvider).unblock(userId);
    } on AppFailure catch (failure) {
      return failure;
    }
    if (!ref.mounted) return null;
    if (state.value case final people?) {
      state = AsyncData([
        for (final person in people)
          if (person.userId != userId) person,
      ]);
    }
    return null;
  }
}
