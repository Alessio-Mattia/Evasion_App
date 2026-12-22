import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'private_group.freezed.dart';

/// A private group of friends the signed-in user is in, or invited to. It
/// is not on the map. Its admin has the role `GroupRole.organizer`.
@freezed
abstract class PrivateGroup with _$PrivateGroup {
  const factory PrivateGroup({
    required String id,
    required String title,
    required String adminId,
    required String adminName,

    /// Accepted members, admin included.
    required int memberCount,

    required GroupRole myRole,

    /// Pending: the user is invited, and has not answered yet.
    required MembershipStatus myStatus,

    /// When the user was invited, or arrived.
    required DateTime since,

    /// Path in the `avatars` bucket.
    String? adminAvatarPath,

    /// Whether someone the user blocked is a member: warn before the user
    /// accepts. Never says whether someone blocked the user.
    @Default(false) bool hasBlockedMember,

    /// The chat of the group, for its members only.
    String? conversationId,
  }) = _PrivateGroup;

  const PrivateGroup._();

  bool get isAdmin => myRole == GroupRole.organizer;

  bool get isInvitation => myStatus == MembershipStatus.pending;
}

/// Whether the server accepts [title] for a group: not empty, and at most
/// `BusinessRules.groupTitleMaxLength` code points once trimmed.
bool isValidGroupTitle(String title) {
  final length = title.trim().runes.length;
  return length > 0 && length <= BusinessRules.groupTitleMaxLength;
}

/// Reads a row of `my_groups`, or returns null for one this version of the
/// app cannot read.
PrivateGroup? privateGroupFromRow(Map<String, dynamic> row) {
  final id = row['id'];
  final title = row['title'];
  final adminId = row['admin_id'];
  final adminName = row['admin_name'];
  final since = row['since'] is String
      ? DateTime.tryParse(row['since'] as String)
      : null;
  final myRole = GroupRole.values.asNameMap()[row['my_role']];
  final myStatus = MembershipStatus.values.asNameMap()[row['my_status']];
  if (id is! String ||
      title is! String ||
      adminId is! String ||
      adminName is! String ||
      since == null ||
      myRole == null ||
      myStatus == null) {
    return null;
  }
  return PrivateGroup(
    id: id,
    title: title,
    adminId: adminId,
    adminName: adminName,
    memberCount: row['member_count'] as int? ?? 1,
    myRole: myRole,
    myStatus: myStatus,
    since: since,
    adminAvatarPath: row['admin_avatar_path'] as String?,
    hasBlockedMember: row['has_blocked_member'] as bool? ?? false,
    conversationId: row['conversation_id'] as String?,
  );
}

/// Who becomes the admin when the admin [me] leaves, among [members]: like
/// the server, the member who arrived first, invitations aside. Null when
/// nobody is left, and the group is then deleted.
EventMember? nextAdminOf(List<EventMember> members, String me) {
  final others = [
    for (final member in members)
      if (member.userId != me && member.status == MembershipStatus.accepted)
        member,
  ];
  if (others.isEmpty) return null;
  others.sort((a, b) {
    final byArrival = a.joinedAt.compareTo(b.joinedAt);
    return byArrival != 0 ? byArrival : a.userId.compareTo(b.userId);
  });
  return others.first;
}
