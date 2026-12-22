import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:flutter_test/flutter_test.dart';

/// A row of `my_groups`, with [changes] applied.
Map<String, dynamic> row([Map<String, dynamic> changes = const {}]) => {
  'id': 'group-1',
  'title': 'Révisions',
  'admin_id': 'user-2',
  'admin_name': 'Léa',
  'admin_avatar_path': 'user-2/a.jpg',
  'member_count': 4,
  'my_role': 'member',
  'my_status': 'accepted',
  'since': '2026-12-03T12:00:00+00:00',
  'has_blocked_member': false,
  'conversation_id': 'conversation-1',
  ...changes,
};

void main() {
  test('reads a group', () {
    final group = privateGroupFromRow(row())!;

    expect(group.id, 'group-1');
    expect(group.title, 'Révisions');
    expect((group.adminId, group.adminName), ('user-2', 'Léa'));
    expect(group.adminAvatarPath, 'user-2/a.jpg');
    expect(group.memberCount, 4);
    expect(group.since, DateTime.utc(2026, 12, 3, 12));
    expect(group.conversationId, 'conversation-1');
    expect(group.isAdmin, isFalse);
    expect(group.isInvitation, isFalse);
  });

  test('reads an invitation, with the warning about blocks', () {
    final invitation = privateGroupFromRow(
      row({
        'my_status': 'pending',
        'conversation_id': null,
        'has_blocked_member': true,
      }),
    )!;

    expect(invitation.isInvitation, isTrue);
    expect(invitation.myStatus, MembershipStatus.pending);
    expect(invitation.conversationId, isNull);
    expect(invitation.hasBlockedMember, isTrue);
  });

  test('reads the admin', () {
    expect(privateGroupFromRow(row({'my_role': 'organizer'}))!.isAdmin, isTrue);
  });

  test('leaves out a row it cannot read', () {
    expect(privateGroupFromRow(row({'title': null})), isNull);
    expect(privateGroupFromRow(row({'my_role': 'owner'})), isNull);
    expect(privateGroupFromRow(row({'since': 'hier'})), isNull);
  });

  test('a title is required, and limited once trimmed', () {
    const max = BusinessRules.groupTitleMaxLength;

    expect(isValidGroupTitle(' \n '), isFalse);
    expect(isValidGroupTitle('  ${'a' * max}  '), isTrue);
    expect(isValidGroupTitle('a' * (max + 1)), isFalse);
    // An emoji is one code point, though two UTF-16 units.
    expect(isValidGroupTitle('😀' * max), isTrue);
  });

  group('the next admin', () {
    EventMember member(
      String id,
      int day, {
      MembershipStatus status = MembershipStatus.accepted,
    }) => EventMember(
      userId: id,
      displayName: id,
      role: GroupRole.member,
      status: status,
      joinedAt: DateTime.utc(2026, 12, day),
    );

    test('is the member who arrived first, invitations aside', () {
      final members = [
        member('me', 1).copyWith(role: GroupRole.organizer),
        member('zoe', 2, status: MembershipStatus.pending),
        member('sam', 4),
        member('noe', 3),
      ];
      expect(nextAdminOf(members, 'me')?.userId, 'noe');
    });

    test('on the same arrival, goes by id like the server', () {
      final members = [member('me', 1), member('sam', 2), member('lea', 2)];
      expect(nextAdminOf(members, 'me')?.userId, 'lea');
    });

    test('is nobody when only invitations are left', () {
      final members = [
        member('me', 1),
        member('zoe', 2, status: MembershipStatus.pending),
      ];
      expect(nextAdminOf(members, 'me'), isNull);
    });
  });
}
