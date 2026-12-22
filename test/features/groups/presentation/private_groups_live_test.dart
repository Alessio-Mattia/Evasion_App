import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_groups_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/fake_push_messaging.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  // The fake chats name the group of the chat 'chat-1' 'group-chat-1'.
  const groupId = 'group-chat-1';
  const invitation = 'Léa t\'invite dans « Révisions »';
  late FakeGroupsRepository groups;
  late FakeMessagesRepository messages;
  late FakePushMessaging push;

  EventMember member(String id, String name, int day, GroupRole role) =>
      EventMember(
        userId: id,
        displayName: name,
        role: role,
        status: MembershipStatus.accepted,
        joinedAt: DateTime.utc(2026, 12, day),
      );

  /// The user, a member of the group of Léa.
  void joinGroup() {
    groups.titles[groupId] = 'Révisions';
    groups.members[groupId] = [
      member('lea', 'Léa', 1, GroupRole.organizer),
      member('user-1', 'Moi', 2, GroupRole.member),
    ];
    messages.groupChats['chat-1'] = 'Révisions';
  }

  setUp(() {
    groups = FakeGroupsRepository();
    messages = FakeMessagesRepository();
    push = FakePushMessaging();
  });

  Future<void> openMessages(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      groups: groups,
      messages: messages,
      push: push,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openChat(WidgetTester tester) async {
    await openMessages(tester);
    await tester.tap(find.text('Révisions'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationScreen), findsOneWidget);
  }

  Future<void> comeBack(WidgetTester tester) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  group('a push about a group, the app open', () {
    testWidgets('shows a new invitation at once', (tester) async {
      await openMessages(tester);
      groups.invite('group-1');

      push.receive({'type': 'group_invited', 'group_id': 'group-1'});
      await tester.pumpAndSettle();

      expect(find.text(invitation), findsOneWidget);
    });

    testWidgets('of another kind, leaves the groups as they are', (
      tester,
    ) async {
      await openMessages(tester);
      groups.invite('group-1');

      push.receive({'type': 'event_changed', 'group_id': 'event-1'});
      await tester.pumpAndSettle();

      expect(find.text(invitation), findsNothing);
    });

    testWidgets('gives the new admin their buttons on the page', (
      tester,
    ) async {
      joinGroup();
      await openChat(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Révisions'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Renommer le groupe'), findsNothing);

      // Léa left: the group is the user's.
      groups.members[groupId] = [
        member('user-1', 'Moi', 2, GroupRole.organizer),
      ];
      push.receive({'type': 'group_handed_over', 'group_id': groupId});
      await tester.pumpAndSettle();

      expect(find.byTooltip('Renommer le groupe'), findsOneWidget);
    });
  });

  testWidgets('tapping an invitation opens the private tab', (tester) async {
    await openMessages(tester);
    await tester.tap(find.text('Événements'));
    await tester.pumpAndSettle();
    groups.invite('group-1');

    push.tap({'type': 'group_invited', 'group_id': 'group-1'});
    await tester.pumpAndSettle();

    expect(find.text(invitation), findsOneWidget);
  });

  group('removed from a group', () {
    testWidgets('its chat says so once a message is refused', (tester) async {
      joinGroup();
      await openChat(tester);
      messages.groupChats.remove('chat-1');

      await tester.enterText(find.byType(TextField), 'Coucou');
      await tester.pump();
      await tester.tap(find.byTooltip('Envoyer'));
      await tester.pumpAndSettle();

      expect(
        find.text('Tu ne fais plus partie de cette conversation.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('its page says so when the app comes back', (tester) async {
      joinGroup();
      await openChat(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Révisions'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GroupPageScreen), findsOneWidget);

      groups.members.remove(groupId);
      await comeBack(tester);

      expect(find.text('Tu ne fais plus partie de ce groupe.'), findsOneWidget);
    });
  });

  testWidgets('a chat just started, not listed yet, can be written to', (
    tester,
  ) async {
    messages.friends['noe'] = 'Noé';
    await openMessages(tester);
    // Started by Noé meanwhile: the list does not know it yet.
    messages.receive('noe', 'Salut !');

    push.tap({'type': 'message', 'conversation_id': 'conversation-noe'});
    await tester.pumpAndSettle();

    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Noé'), findsOneWidget);
  });
}
