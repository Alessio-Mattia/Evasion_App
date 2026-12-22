import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/groups_repository.dart';
import 'package:evasion/features/groups/domain/private_group.dart';

/// In-memory private groups, for tests of controllers and screens. Like the
/// server, only the admin invites, only their [friends], within the limits,
/// and an admin who leaves hands the group over. The signed-in user is
/// [me]; [invite] stands for an invitation from someone else.
class FakeGroupsRepository implements GroupsRepository {
  FakeGroupsRepository({this.me = 'user-1', DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final String me;
  final DateTime Function() _now;

  /// The user's friends, by id: their name.
  final Map<String, String> friends = {};

  /// The groups, by id, and their members, the admin first.
  final Map<String, String> titles = {};
  final Map<String, List<EventMember>> members = {};

  /// The groups with someone the user blocked.
  final Set<String> withBlockedMember = {};

  /// Set to make the next calls fail.
  AppFailure? failure;

  var _ids = 0;

  /// The chat of the group [groupId], given to its members.
  static String chatOf(String groupId) => 'conversation-$groupId';

  /// Adds the group [groupId] of [adminId], who invites the user.
  void invite(
    String groupId, {
    String title = 'Révisions',
    String adminId = 'user-2',
  }) {
    titles[groupId] = title;
    members[groupId] = [
      _member(adminId, 'Léa', GroupRole.organizer, MembershipStatus.accepted),
      _member(me, 'Moi', GroupRole.member, MembershipStatus.pending),
    ];
  }

  @override
  Future<String> createGroup(String title, List<String> friendIds) async {
    _throwIfFailing();
    if (!isValidGroupTitle(title)) throw const InvalidInputFailure();
    final mine = members.values.where((list) => list.first.userId == me);
    if (mine.length >= BusinessRules.privateGroupsMax) {
      throw const LimitReachedFailure();
    }
    final id = 'group-${++_ids}';
    titles[id] = title.trim();
    members[id] = [
      _member(me, 'Moi', GroupRole.organizer, MembershipStatus.accepted),
    ];
    await inviteFriends(id, friendIds);
    return id;
  }

  @override
  Future<void> inviteFriends(String groupId, List<String> friendIds) async {
    final list = _administered(groupId);
    final invited = {
      for (final id in friendIds)
        if (id != me && list.every((member) => member.userId != id)) id,
    };
    if (invited.any((id) => !friends.containsKey(id))) {
      throw const PermissionDeniedFailure();
    }
    if (list.length + invited.length > BusinessRules.privateGroupMembersMax) {
      throw const LimitReachedFailure();
    }
    list.addAll([
      for (final id in invited)
        _member(id, friends[id]!, GroupRole.member, MembershipStatus.pending),
    ]);
  }

  @override
  Future<void> respondToInvitation(
    String groupId, {
    required bool accept,
  }) async {
    _throwIfFailing();
    final list = members[groupId];
    final index =
        list?.indexWhere(
          (m) => m.userId == me && m.status == MembershipStatus.pending,
        ) ??
        -1;
    if (index == -1) throw const NotFoundFailure();
    if (accept) {
      list![index] = list[index].copyWith(
        status: MembershipStatus.accepted,
        joinedAt: _now(),
      );
    } else {
      list!.removeAt(index);
    }
  }

  @override
  Future<void> renameGroup(String groupId, String title) async {
    if (!isValidGroupTitle(title)) throw const InvalidInputFailure();
    _administered(groupId);
    titles[groupId] = title.trim();
  }

  @override
  Future<void> removeMember(String groupId, String userId) async {
    final list = _administered(groupId);
    final before = list.length;
    list.removeWhere((m) => m.userId == userId && userId != me);
    if (list.length == before) throw const NotFoundFailure();
  }

  @override
  Future<void> leaveGroup(String groupId) async {
    _throwIfFailing();
    final list = members[groupId];
    if (list == null) return;
    final wasAdmin = list.first.userId == me;
    list.removeWhere((m) => m.userId == me);
    if (!wasAdmin) return;
    final next = list.indexWhere((m) => m.status == MembershipStatus.accepted);
    if (next == -1) {
      members.remove(groupId);
      titles.remove(groupId);
      return;
    }
    final admin = list.removeAt(next).copyWith(role: GroupRole.organizer);
    list.insert(0, admin);
  }

  @override
  Future<List<PrivateGroup>> fetchGroups() async {
    _throwIfFailing();
    final groups = [
      for (final MapEntry(key: id, value: list) in members.entries)
        if (list.where((m) => m.userId == me).firstOrNull case final mine?)
          PrivateGroup(
            id: id,
            title: titles[id]!,
            adminId: list.first.userId,
            adminName: list.first.displayName,
            memberCount: list
                .where((m) => m.status == MembershipStatus.accepted)
                .length,
            myRole: mine.role,
            myStatus: mine.status,
            since: mine.joinedAt,
            hasBlockedMember: withBlockedMember.contains(id),
            conversationId: mine.status == MembershipStatus.accepted
                ? chatOf(id)
                : null,
          ),
    ];
    return groups..sort((a, b) {
      if (a.isInvitation != b.isInvitation) return a.isInvitation ? -1 : 1;
      return b.since.compareTo(a.since);
    });
  }

  @override
  Future<List<EventMember>> fetchMembers(String groupId) async {
    _throwIfFailing();
    final list = members[groupId] ?? [];
    final mine = list.where((m) => m.userId == me).firstOrNull;
    if (mine == null || mine.status != MembershipStatus.accepted) return [];
    return [
      for (final member in list)
        if (mine.role == GroupRole.organizer ||
            member.status == MembershipStatus.accepted)
          member,
    ];
  }

  /// The members of the user's group [groupId]; fails like the server when
  /// the user is not its admin.
  List<EventMember> _administered(String groupId) {
    _throwIfFailing();
    final list = members[groupId];
    if (list == null || list.first.userId != me) {
      throw const NotFoundFailure();
    }
    return list;
  }

  EventMember _member(
    String userId,
    String name,
    GroupRole role,
    MembershipStatus status,
  ) => EventMember(
    userId: userId,
    displayName: name,
    role: role,
    status: status,
    joinedAt: _now(),
  );

  void _throwIfFailing() {
    if (failure case final failure?) throw failure;
  }
}
