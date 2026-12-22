import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'groups_controller.g.dart';

/// What creating a group, or accepting an invitation, gave: the chat of the
/// group once the list is loaded again, or why it failed.
typedef GroupOutcome = ({String? conversationId, AppFailure? failure});

/// The user's private groups and invitations: the invitations first, then
/// the latest arrivals. Loaded again when the app comes back to the front.
@riverpod
class GroupsController extends _$GroupsController {
  @override
  Future<List<PrivateGroup>> build() {
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    return ref.read(groupsRepositoryProvider).fetchGroups();
  }

  /// Loads the groups again. A failure keeps those shown.
  Future<void> refresh() async {
    try {
      final groups = await ref.read(groupsRepositoryProvider).fetchGroups();
      if (ref.mounted) state = AsyncData(groups);
    } on AppFailure {
      // The next refresh will tell.
    }
  }

  /// Creates the group [title], inviting [friendIds].
  Future<GroupOutcome> create(String title, List<String> friendIds) async {
    try {
      final id = await ref
          .read(groupsRepositoryProvider)
          .createGroup(title, friendIds);
      return (conversationId: await _chatOf(id), failure: null);
    } on AppFailure catch (failure) {
      return (conversationId: null, failure: failure);
    }
  }

  /// Accepts the invitation to [groupId].
  Future<GroupOutcome> accept(String groupId) async {
    try {
      await ref
          .read(groupsRepositoryProvider)
          .respondToInvitation(groupId, accept: true);
      return (conversationId: await _chatOf(groupId), failure: null);
    } on AppFailure catch (failure) {
      // Gone meanwhile, for example: show the list as it is now.
      if (ref.mounted) await refresh();
      return (conversationId: null, failure: failure);
    }
  }

  /// Declines the invitation to [groupId]: its admin is not told. Returns
  /// why it failed, if it did.
  Future<AppFailure?> decline(String groupId) async {
    try {
      await ref
          .read(groupsRepositoryProvider)
          .respondToInvitation(groupId, accept: false);
    } on AppFailure catch (failure) {
      if (failure is! NotFoundFailure) return failure;
      // Already gone: nothing left to decline.
    }
    if (ref.mounted) await refresh();
    return null;
  }

  /// The chat of the group [groupId], once the list is loaded again: null
  /// if it cannot load.
  Future<String?> _chatOf(String groupId) async {
    if (!ref.mounted) return null;
    await refresh();
    if (!ref.mounted) return null;
    final groups = state.value ?? const <PrivateGroup>[];
    return groups
        .where((group) => group.id == groupId)
        .firstOrNull
        ?.conversationId;
  }
}

/// The invitations of the user, waiting for an answer.
@riverpod
List<PrivateGroup> groupInvitations(Ref ref) => [
  for (final group
      in ref.watch(groupsControllerProvider).value ?? const <PrivateGroup>[])
    if (group.isInvitation) group,
];
