import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'group_page_controller.g.dart';

/// A private group and its members: the admin first, then by arrival, and
/// for the admin the invitations waiting for an answer.
typedef GroupPage = ({PrivateGroup group, List<EventMember> members});

/// The page of the private group [groupId]. Fails with `NotFoundFailure`
/// once the user is no longer in it. Loaded again when the app comes back
/// to the front.
@riverpod
class GroupPageController extends _$GroupPageController {
  @override
  Future<GroupPage> build(String groupId) {
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    return _load();
  }

  Future<GroupPage> _load() async {
    final repository = ref.read(groupsRepositoryProvider);
    final groups = await repository.fetchGroups();
    final group = groups
        .where((group) => group.id == groupId && !group.isInvitation)
        .firstOrNull;
    if (group == null) throw const NotFoundFailure();
    return (group: group, members: await repository.fetchMembers(groupId));
  }

  /// Loads the page again. A failure keeps it as shown, unless the user is
  /// no longer in the group.
  Future<void> refresh() async {
    try {
      final page = await _load();
      if (ref.mounted) state = AsyncData(page);
    } on NotFoundFailure catch (failure, stackTrace) {
      if (ref.mounted) state = AsyncError(failure, stackTrace);
    } on AppFailure {
      // The next refresh will tell.
    }
  }

  /// Renames the group, for its admin.
  Future<AppFailure?> rename(String title) => _change(
    () => ref.read(groupsRepositoryProvider).renameGroup(groupId, title),
  );

  /// Invites [friendIds], for the admin.
  Future<AppFailure?> invite(List<String> friendIds) => _change(
    () => ref.read(groupsRepositoryProvider).inviteFriends(groupId, friendIds),
  );

  /// Removes the member [userId], or cancels their invitation, for the
  /// admin.
  Future<AppFailure?> remove(String userId) => _change(
    () => ref.read(groupsRepositoryProvider).removeMember(groupId, userId),
  );

  /// Leaves the group: an admin hands it over, and the last member deletes
  /// it.
  Future<AppFailure?> leave() async {
    try {
      await ref.read(groupsRepositoryProvider).leaveGroup(groupId);
    } on AppFailure catch (failure) {
      return failure;
    }
    _refreshGroups();
    return null;
  }

  /// Does [change], then loads the page again, whether it worked or not.
  Future<AppFailure?> _change(Future<void> Function() change) async {
    AppFailure? failure;
    try {
      await change();
    } on AppFailure catch (error) {
      failure = error;
    }
    if (!ref.mounted) return failure;
    _refreshGroups();
    await refresh();
    return failure;
  }

  /// The list of groups shows their names, and who is admin.
  void _refreshGroups() {
    if (ref.exists(groupsControllerProvider)) {
      ref.invalidate(groupsControllerProvider);
    }
  }
}
