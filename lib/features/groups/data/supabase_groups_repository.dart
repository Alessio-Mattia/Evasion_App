import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/errors/failure_mapper.dart';
import 'package:evasion/core/supabase/supabase_client_provider.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/groups_repository.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_groups_repository.g.dart';

@Riverpod(keepAlive: true)
GroupsRepository groupsRepository(Ref ref) =>
    SupabaseGroupsRepository(ref.watch(supabaseClientProvider));

/// Goes through the SQL functions of the private groups, which check who
/// is a friend, who is the admin, and the limits.
class SupabaseGroupsRepository implements GroupsRepository {
  SupabaseGroupsRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<String> createGroup(String title, List<String> friendIds) =>
      guard(() async {
        if (!isValidGroupTitle(title)) throw const InvalidInputFailure();
        return _client.rpc<String>(
          'create_private_group',
          params: {'title': title.trim(), 'friend_ids': friendIds},
        );
      });

  @override
  Future<void> inviteFriends(String groupId, List<String> friendIds) => guard(
    () => _client.rpc<void>(
      'invite_to_group',
      params: {'group_id': groupId, 'friend_ids': friendIds},
    ),
  );

  @override
  Future<void> respondToInvitation(String groupId, {required bool accept}) =>
      guard(
        () => _client.rpc<void>(
          'respond_to_invitation',
          params: {'group_id': groupId, 'accept': accept},
        ),
      );

  @override
  Future<void> renameGroup(String groupId, String title) => guard(() async {
    if (!isValidGroupTitle(title)) throw const InvalidInputFailure();
    await _client.rpc<void>(
      'rename_group',
      params: {'group_id': groupId, 'title': title.trim()},
    );
  });

  @override
  Future<void> removeMember(String groupId, String userId) => guard(
    () => _client.rpc<void>(
      'remove_group_member',
      params: {'group_id': groupId, 'user_id': userId},
    ),
  );

  @override
  Future<void> leaveGroup(String groupId) => guard(
    () => _client.rpc<void>('leave_group', params: {'group_id': groupId}),
  );

  @override
  Future<List<PrivateGroup>> fetchGroups() => guard(() async {
    final rows = await _client.rpc<List<dynamic>>('my_groups');
    // Already sorted by the server.
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        ?privateGroupFromRow(row),
    ];
  });

  @override
  Future<List<EventMember>> fetchMembers(String groupId) => guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'group_members',
      params: {'group_id': groupId},
    );
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        ?eventMemberFromRow(row),
    ];
  });
}
