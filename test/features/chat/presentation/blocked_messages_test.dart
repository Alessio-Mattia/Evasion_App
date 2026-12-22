import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/presentation/conversation/message_actions_bar.dart';
import 'package:evasion/features/chat/presentation/conversation/message_bubble.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_blocks_repository.dart';
import '../../../helpers/fake_groups_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeMessagesRepository messages;
  late FakeGroupsRepository groups;
  late FakeBlocksRepository blocks;

  EventMember member(String id, String name) => EventMember(
    userId: id,
    displayName: name,
    role: GroupRole.member,
    status: MembershipStatus.accepted,
    joinedAt: DateTime(2026),
  );

  setUp(() {
    messages = FakeMessagesRepository();
    messages.groupChats['chat-1'] = 'Coloc';
    groups = FakeGroupsRepository()
      ..titles['group-chat-1'] = 'Coloc'
      ..members['group-chat-1'] = [
        member(messages.me, 'Moi'),
        member('lea', 'Léa'),
        member('noe', 'Noé'),
      ];
    blocks = FakeBlocksRepository(me: testUser.id)
      ..blocked.add(
        BlockedPerson(
          userId: 'noe',
          blockedAt: DateTime(2026, 12),
          displayName: 'Noé',
        ),
      );
  });

  Future<void> openMessages(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      messages: messages,
      groups: groups,
      blocks: blocks,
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
    await tester.tap(find.text('Coloc'));
    await tester.pumpAndSettle();
  }

  /// Lets the conversation mark itself as read and the list reload, then
  /// leaves the app, which stops their timers.
  Future<void> closeApp(WidgetTester tester) async {
    await tester.pump(
      BusinessRules.markAsReadDelay + BusinessRules.conversationsReloadDelay,
    );
    await tester.pumpWidget(const SizedBox());
  }

  MessageBubble bubbleOf(WidgetTester tester, String text) => tester.widget(
    find.ancestor(of: find.text(text), matching: find.byType(MessageBubble)),
  );

  testWidgets('in a group, the messages of someone blocked fold together', (
    tester,
  ) async {
    messages
      ..receiveInGroupChat('chat-1', 'lea', 'Courses ce soir ?')
      ..receiveInGroupChat('chat-1', 'noe', 'Moi je viens')
      ..receiveInGroupChat('chat-1', 'noe', 'Avec un ami');

    await openChat(tester);

    expect(bubbleOf(tester, 'Courses ce soir ?').author, 'Léa');
    expect(find.text("2 messages d'une personne bloquée"), findsOneWidget);
    expect(find.text('Moi je viens'), findsNothing);
    expect(find.text('Avec un ami'), findsNothing);
    expect(find.text('Noé'), findsNothing);

    await closeApp(tester);
  });

  testWidgets('a tap shows them, signed', (tester) async {
    messages
      ..receiveInGroupChat('chat-1', 'noe', 'Moi je viens')
      ..receiveInGroupChat('chat-1', 'noe', 'Avec un ami');
    await openChat(tester);

    await tester.tap(find.text('Touche pour afficher'));
    await tester.pumpAndSettle();

    expect(find.text("2 messages d'une personne bloquée"), findsNothing);
    expect(bubbleOf(tester, 'Moi je viens').author, 'Noé');
    expect(find.text('Avec un ami'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('a long press on a fold only shows it; shown, a message can be '
      'reported', (tester) async {
    messages.receiveInGroupChat('chat-1', 'noe', 'Moi je viens');
    await openChat(tester);

    // Never selected unseen.
    await tester.longPress(find.text("Message d'une personne bloquée"));
    await tester.pumpAndSettle();
    expect(find.byType(MessageActionsBar), findsNothing);
    expect(find.text('Moi je viens'), findsOneWidget);

    await tester.longPress(find.text('Moi je viens'));
    await tester.pumpAndSettle();
    expect(find.byType(MessageActionsBar), findsOneWidget);
    expect(find.byTooltip('Signaler'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('the list does not preview their last message', (tester) async {
    messages.receiveInGroupChat('chat-1', 'noe', 'Moi je viens');

    await openMessages(tester);

    expect(find.text("Message d'une personne bloquée"), findsOneWidget);
    expect(find.textContaining('Moi je viens'), findsNothing);

    await closeApp(tester);
  });

  testWidgets('the list waits for the people blocked, never previewing '
      'their message before', (tester) async {
    messages.receiveInGroupChat('chat-1', 'noe', 'Moi je viens');
    blocks.fetchDelay = const Duration(seconds: 2);

    await pumpEvasionApp(
      tester,
      messages: messages,
      groups: groups,
      blocks: blocks,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('Moi je viens'), findsNothing);
    }
    expect(find.text('Coloc'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text("Message d'une personne bloquée"), findsOneWidget);
    expect(find.textContaining('Moi je viens'), findsNothing);

    await closeApp(tester);
  });

  testWidgets('a failure to load the people blocked still shows the list', (
    tester,
  ) async {
    messages.receiveInGroupChat('chat-1', 'noe', 'Moi je viens');
    blocks.failure = const NetworkFailure();

    await openMessages(tester);

    expect(find.text('Coloc'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('once unblocked, their messages show again', (tester) async {
    messages.receiveInGroupChat('chat-1', 'noe', 'Moi je viens');
    await openMessages(tester);

    // Unblocked from the settings.
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Paramètres'));
    await tester.pumpAndSettle();
    final row = find.text('Personnes bloquées');
    await tester.scrollUntilVisible(row, 200);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Débloquer'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Débloquer'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Moi je viens'), findsOneWidget);
    expect(find.text("Message d'une personne bloquée"), findsNothing);

    await tester.tap(find.text('Coloc'));
    await tester.pumpAndSettle();
    expect(bubbleOf(tester, 'Moi je viens').author, 'Noé');
    expect(find.text("Message d'une personne bloquée"), findsNothing);

    await closeApp(tester);
  });
}
