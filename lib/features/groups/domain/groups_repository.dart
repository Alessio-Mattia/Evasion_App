import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/private_group.dart';

/// Private groups of friends: creating them, inviting, answering an
/// invitation, and their members. Their chat goes through
/// `MessagesRepository`, with `PrivateGroup.conversationId`. Every method
/// throws an `AppFailure` on error.
abstract interface class GroupsRepository {
  /// Creates a group named [title], with the user as its admin, invites
  /// [friendIds] (possibly none) and returns its id.
  ///
  /// Fails with:
  /// - `InvalidInputFailure`, without calling the server, when the title is
  ///   not valid (see `isValidGroupTitle`);
  /// - `PermissionDeniedFailure` for an incomplete profile, or when someone
  ///   invited is not a friend of the user;
  /// - `LimitReachedFailure` with `BusinessRules.privateGroupsMax` groups
  ///   already, or beyond `BusinessRules.privateGroupMembersMax` members.
  Future<String> createGroup(String title, List<String> friendIds);

  /// Invites [friendIds] to the user's group [groupId], each told. People
  /// already in it, or invited, are left out. Fails with `NotFoundFailure`
  /// when the user is not its admin, and like [createGroup] otherwise.
  Future<void> inviteFriends(String groupId, List<String> friendIds);

  /// Accepts the invitation to [groupId], or declines it (the admin is not
  /// told). Before accepting, check `PrivateGroup.hasBlockedMember` to warn
  /// the user. Fails with `NotFoundFailure` without such an invitation, and
  /// `PermissionDeniedFailure` when accepting with an incomplete profile.
  Future<void> respondToInvitation(String groupId, {required bool accept});

  /// Renames the user's group [groupId]. Fails with `InvalidInputFailure`,
  /// without calling the server, for a title that is not valid, and
  /// `NotFoundFailure` when the user is not its admin.
  Future<void> renameGroup(String groupId, String title);

  /// Removes [userId] from the user's group [groupId], who is told
  /// neutrally, or cancels their invitation, which is not told. They can be
  /// invited again. Fails with `NotFoundFailure` without such a member, or
  /// when the user is not its admin.
  Future<void> removeMember(String groupId, String userId);

  /// Leaves [groupId], or declines its invitation. An admin hands the group
  /// over to the member who arrived first; alone, the group is deleted.
  Future<void> leaveGroup(String groupId);

  /// The user's groups and invitations: the invitations first, then the
  /// latest arrivals.
  Future<List<PrivateGroup>> fetchGroups();

  /// The members of [groupId], for its members only (none otherwise): the
  /// admin first, then by arrival. The admin also sees the invitations, as
  /// pending members.
  Future<List<EventMember>> fetchMembers(String groupId);
}
