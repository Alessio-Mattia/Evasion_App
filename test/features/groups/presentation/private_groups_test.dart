import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/connections/presentation/friends/friends_picker_screen.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/presentation/create_group/create_group_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_groups_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeGroupsRepository groups;
  late FakeConnectionsRepository connections;
  late FakeMessagesRepository messages;

  setUp(() {
    groups = FakeGroupsRepository()..friends['noe'] = 'Noé';
    connections = FakeConnectionsRepository()
      ..friends.add(testFriend(id: 'noe', name: 'Noé'));
    messages = FakeMessagesRepository()
      ..groupChats[FakeGroupsRepository.chatOf('group-1')] = 'Révisions';
  });

  Future<void> openMessages(WidgetTester tester) async {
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
  }

  Future<void> openCreate(WidgetTester tester) async {
    await openMessages(tester);
    await tester.tap(find.byTooltip('Nouveau groupe'));
    await tester.pumpAndSettle();
  }

  Finder createButton() => find.widgetWithText(FilledButton, 'Créer le groupe');

  bool canCreate(WidgetTester tester) =>
      tester.widget<FilledButton>(createButton()).onPressed != null;

  group('the new group button', () {
    testWidgets('shows on the private tab only', (tester) async {
      await openMessages(tester);
      expect(find.byTooltip('Nouveau groupe'), findsOneWidget);

      await tester.tap(find.text('Événements'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Nouveau groupe'), findsNothing);
    });
  });

  group('creating a group', () {
    testWidgets('invites the friends chosen, then opens its chat', (
      tester,
    ) async {
      await openCreate(tester);
      expect(find.byType(CreateGroupScreen), findsOneWidget);
      expect(canCreate(tester), isFalse);

      await tester.enterText(find.byType(TextField), '  Révisions ');
      await tester.pump();
      expect(canCreate(tester), isTrue);

      await tester.tap(find.text('Inviter des amis'));
      await tester.pumpAndSettle();
      expect(find.byType(FriendsPickerScreen), findsOneWidget);
      await tester.tap(find.textContaining('Noé'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Valider (1)'));
      await tester.pumpAndSettle();
      expect(find.text('1 ami invité'), findsOneWidget);

      await tester.tap(createButton());
      await tester.pumpAndSettle();

      expect(groups.titles['group-1'], 'Révisions');
      expect(groups.members['group-1']!.map((member) => member.userId), [
        'user-1',
        'noe',
      ]);
      expect(groups.members['group-1']!.last.status, MembershipStatus.pending);
      expect(find.byType(ConversationScreen), findsOneWidget);

      // Back leads to the messages, not to the form.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CreateGroupScreen), findsNothing);
      expect(find.text('Révisions'), findsOneWidget);
    });

    testWidgets('can invite nobody yet', (tester) async {
      await openCreate(tester);
      expect(find.text("Personne pour l'instant"), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Révisions');
      await tester.pump();
      await tester.tap(createButton());
      await tester.pumpAndSettle();

      expect(groups.members['group-1']!.single.userId, 'user-1');
      expect(find.byType(ConversationScreen), findsOneWidget);
    });

    testWidgets('a name too long cannot be sent', (tester) async {
      await openCreate(tester);
      await tester.enterText(
        find.byType(TextField),
        'a' * (BusinessRules.groupTitleMaxLength + 1),
      );
      await tester.pump();
      expect(canCreate(tester), isFalse);
    });

    testWidgets('says when the user has too many groups', (tester) async {
      await openCreate(tester);
      groups.failure = const LimitReachedFailure();
      await tester.enterText(find.byType(TextField), 'Révisions');
      await tester.pump();
      await tester.tap(createButton());
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Tu es déjà admin de ${BusinessRules.privateGroupsMax} groupes : '
          "c'est le maximum.",
        ),
        findsOneWidget,
      );
      expect(find.byType(CreateGroupScreen), findsOneWidget);
    });
  });

  group('an invitation', () {
    testWidgets('shows above the conversations, and opens the chat once '
        'accepted', (tester) async {
      groups.invite('group-1');
      await openMessages(tester);
      expect(find.text('Léa t\'invite dans « Révisions »'), findsOneWidget);
      expect(find.text('1 membre'), findsOneWidget);

      await tester.tap(find.text('Accepter'));
      await tester.pumpAndSettle();

      expect(groups.members['group-1']!.last.status, MembershipStatus.accepted);
      expect(find.byType(ConversationScreen), findsOneWidget);
    });

    testWidgets('declined, it goes away without a word', (tester) async {
      groups.invite('group-1');
      await openMessages(tester);

      await tester.tap(find.text('Refuser'));
      await tester.pumpAndSettle();

      expect(groups.members['group-1']!.map((m) => m.userId), ['user-2']);
      expect(find.text('Léa t\'invite dans « Révisions »'), findsNothing);
      expect(find.byType(ConversationScreen), findsNothing);
    });

    testWidgets('warns first when someone blocked is in the group', (
      tester,
    ) async {
      groups
        ..invite('group-1')
        ..withBlockedMember.add('group-1');
      await openMessages(tester);

      await tester.tap(find.text('Accepter'));
      await tester.pumpAndSettle();
      expect(find.text("Quelqu'un que tu as bloqué"), findsOneWidget);

      // Cancelled: still invited.
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(groups.members['group-1']!.last.status, MembershipStatus.pending);

      await tester.tap(find.text('Accepter'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Accepter'),
        ),
      );
      await tester.pumpAndSettle();
      expect(groups.members['group-1']!.last.status, MembershipStatus.accepted);
    });

    testWidgets('gone meanwhile, says so and goes away', (tester) async {
      groups.invite('group-1');
      await openMessages(tester);
      groups.members.remove('group-1');

      await tester.tap(find.text('Accepter'));
      await tester.pumpAndSettle();

      expect(find.text("Cette invitation n'existe plus."), findsOneWidget);
      expect(find.text('Léa t\'invite dans « Révisions »'), findsNothing);
      expect(find.byType(ConversationScreen), findsNothing);
    });
  });
}
