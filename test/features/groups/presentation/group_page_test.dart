import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/connections/presentation/friends/friends_picker_screen.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_screen.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_groups_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  // The fake chats name the group of the chat 'chat-1' 'group-chat-1'.
  const groupId = 'group-chat-1';
  late FakeGroupsRepository groups;
  late FakeConnectionsRepository connections;
  late FakeMessagesRepository messages;

  EventMember member(
    String id,
    String name,
    int day, {
    GroupRole role = GroupRole.member,
    MembershipStatus status = MembershipStatus.accepted,
  }) => EventMember(
    userId: id,
    displayName: name,
    role: role,
    status: status,
    joinedAt: DateTime.utc(2026, 12, day),
  );

  /// The group, with the user as its admin unless [admin] says otherwise.
  void addGroup({String admin = 'user-1'}) {
    groups.titles[groupId] = 'Révisions';
    groups.members[groupId] = [
      member(
        admin,
        admin == 'user-1' ? 'Moi' : 'Léa',
        1,
        role: GroupRole.organizer,
      ),
      if (admin != 'user-1') member('user-1', 'Moi', 2),
      member('noe', 'Noé', 3),
      member('sam', 'Sam', 4),
      member('zoe', 'Zoé', 5, status: MembershipStatus.pending),
    ];
  }

  setUp(() {
    groups = FakeGroupsRepository()
      ..friends.addAll({'noe': 'Noé', 'lea': 'Léa', 'zoe': 'Zoé'});
    connections = FakeConnectionsRepository()
      ..friends.addAll([
        testFriend(id: 'noe', name: 'Noé'),
        testFriend(id: 'lea', name: 'Léa'),
        testFriend(id: 'zoe', name: 'Zoé'),
      ]);
    messages = FakeMessagesRepository()..groupChats['chat-1'] = 'Révisions';
  });

  Future<void> openPage(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      groups: groups,
      connections: connections,
      messages: messages,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Révisions'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationScreen), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Révisions'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GroupPageScreen), findsOneWidget);
  }

  Finder inDialog(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

  testWidgets('shows the members, the admin first, and the invitations', (
    tester,
  ) async {
    addGroup();
    await openPage(tester);

    expect(find.text('3 membres'), findsOneWidget);
    expect(find.text('Moi (toi)'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Moi (toi)')).dy,
      lessThan(tester.getTopLeft(find.text('Noé')).dy),
    );
    expect(find.text('Invitations envoyées'), findsOneWidget);
    expect(find.text('Invitation en attente'), findsOneWidget);
  });

  testWidgets('a member opens their profile', (tester) async {
    addGroup();
    await openPage(tester);

    await tester.tap(find.text('Noé'));
    await tester.pumpAndSettle();
    expect(find.byType(OtherProfileScreen), findsOneWidget);
  });

  testWidgets('the admin renames the group', (tester) async {
    addGroup();
    await openPage(tester);

    await tester.tap(find.byTooltip('Renommer le groupe'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Partiels',
    );
    await tester.pump();
    await tester.tap(inDialog('Enregistrer'));
    await tester.pumpAndSettle();

    expect(groups.titles[groupId], 'Partiels');
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Partiels')),
      findsOneWidget,
    );
  });

  testWidgets('the admin removes a member, once confirmed', (tester) async {
    addGroup();
    await openPage(tester);

    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Sam'),
          matching: find.byType(ListTile),
        ),
        matching: find.byTooltip('Retirer du groupe'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retirer Sam du groupe ?'), findsOneWidget);
    await tester.tap(inDialog('Retirer'));
    await tester.pumpAndSettle();

    expect(
      groups.members[groupId]!.map((m) => m.userId),
      isNot(contains('sam')),
    );
    expect(find.text('Sam'), findsNothing);
  });

  testWidgets('the admin cancels an invitation without a question', (
    tester,
  ) async {
    addGroup();
    await openPage(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
    await tester.pumpAndSettle();

    expect(
      groups.members[groupId]!.map((m) => m.userId),
      isNot(contains('zoe')),
    );
    expect(find.text('Invitations envoyées'), findsNothing);
  });

  testWidgets('the admin invites friends not in the group yet', (tester) async {
    addGroup();
    await openPage(tester);

    await tester.tap(find.text('Inviter des amis'));
    await tester.pumpAndSettle();
    expect(find.byType(FriendsPickerScreen), findsOneWidget);
    // Noé is a member and Zoé invited already.
    expect(find.textContaining('Noé'), findsNothing);
    expect(find.textContaining('Zoé'), findsNothing);

    await tester.tap(find.textContaining('Léa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider (1)'));
    await tester.pumpAndSettle();

    expect(find.text('Invitation envoyée'), findsOneWidget);
    expect(groups.members[groupId]!.last.userId, 'lea');
    expect(find.text('Léa'), findsOneWidget);
  });

  testWidgets('the admin who leaves learns who takes over', (tester) async {
    addGroup();
    await openPage(tester);

    await tester.scrollUntilVisible(find.text('Quitter le groupe'), 100);
    await tester.tap(find.text('Quitter le groupe'));
    await tester.pumpAndSettle();
    expect(find.text('Quitter « Révisions » ?'), findsOneWidget);
    expect(
      find.textContaining('Noé deviendra admin du groupe.'),
      findsOneWidget,
    );

    await tester.tap(inDialog('Quitter'));
    await tester.pumpAndSettle();

    expect(groups.members[groupId]!.first.userId, 'noe');
    expect(find.byType(GroupPageScreen), findsNothing);
    expect(find.byType(ConversationScreen), findsNothing);
  });

  testWidgets('a member sees the members only, and can leave', (tester) async {
    addGroup(admin: 'lea');
    await openPage(tester);

    expect(find.byTooltip('Renommer le groupe'), findsNothing);
    expect(find.text('Inviter des amis'), findsNothing);
    expect(find.byTooltip('Retirer du groupe'), findsNothing);
    expect(find.text('Zoé'), findsNothing);

    await tester.scrollUntilVisible(find.text('Quitter le groupe'), 100);
    await tester.tap(find.text('Quitter le groupe'));
    await tester.pumpAndSettle();
    expect(find.textContaining('deviendra admin'), findsNothing);
    await tester.tap(inDialog('Quitter'));
    await tester.pumpAndSettle();

    expect(
      groups.members[groupId]!.map((m) => m.userId),
      isNot(contains('user-1')),
    );
  });
}
