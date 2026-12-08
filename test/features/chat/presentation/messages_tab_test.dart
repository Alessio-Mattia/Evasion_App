import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/auth/domain/app_user.dart';
import 'package:evasion/features/chat/presentation/conversation_tile.dart';
import 'package:evasion/features/connections/presentation/connect/connect_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeMessagesRepository messages;

  setUp(() {
    messages = FakeMessagesRepository()
      ..friends.addAll({'noe': 'Noé', 'lea': 'Léa'});
  });

  Future<void> openMessages(WidgetTester tester) async {
    await pumpEvasionApp(tester, messages: messages);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> showEvents(WidgetTester tester) async {
    await tester.tap(find.text('Événements'));
    await tester.pumpAndSettle();
  }

  Finder tileOf(String title) => find.ancestor(
    of: find.text(title),
    matching: find.byType(ConversationTile),
  );

  testWidgets('private conversations and event chats are kept apart', (
    tester,
  ) async {
    messages
      ..receive('noe', 'Salut !')
      ..groupChats['chat-2'] = 'Coloc'
      ..receiveInGroupChat('chat-2', 'lea', 'Courses ce soir ?')
      ..eventChats['chat-1'] = 'Pique-nique'
      ..names['sam'] = 'Sam'
      ..receiveInGroupChat('chat-1', 'sam', 'On se retrouve à 19 h ?');

    await openMessages(tester);

    // Private: friends and private groups, each with its own sign.
    expect(tileOf('Noé'), findsOneWidget);
    expect(tileOf('Coloc'), findsOneWidget);
    expect(
      find.descendant(
        of: tileOf('Coloc'),
        matching: find.byIcon(Icons.group_outlined),
      ),
      findsOneWidget,
    );
    expect(find.text('Pique-nique'), findsNothing);

    await showEvents(tester);
    expect(tileOf('Pique-nique'), findsOneWidget);
    expect(
      find.descendant(
        of: tileOf('Pique-nique'),
        matching: find.byIcon(Icons.groups_2_outlined),
      ),
      findsOneWidget,
    );
    expect(find.text('Sam : On se retrouve à 19 h ?'), findsOneWidget);
    expect(find.text('Noé'), findsNothing);
    expect(find.text('Coloc'), findsNothing);
  });

  testWidgets('the previews say who wrote last, or what happened', (
    tester,
  ) async {
    final withNoe = await messages.openConversation('noe');
    await messages.sendMessage(withNoe, 'À demain !');
    final withLea = await messages.openConversation('lea');
    final id = await messages.sendMessage(withLea, 'Oups');
    await messages.deleteMessage(id);
    messages
      // Written to, then no longer friends: the history stays, closed.
      ..receive('sam', 'Merci pour hier')
      // Opened without writing: not shown, to either of the two.
      ..conversations['ines'] = 'conversation-ines'
      ..friends['ines'] = 'Inès'
      // A group shows from the start.
      ..groupChats['chat-2'] = 'Coloc';

    await openMessages(tester);

    expect(find.text('Toi : À demain !'), findsOneWidget);
    expect(find.text('Message supprimé'), findsOneWidget);
    expect(
      find.text('Tu ne peux plus écrire à cette personne'),
      findsOneWidget,
    );
    expect(find.text("Aucun message pour l'instant"), findsOneWidget);
    expect(tileOf('Coloc'), findsOneWidget);
    expect(find.text('Inès'), findsNothing);
  });

  testWidgets('unread messages show on each tab and on the tab bar', (
    tester,
  ) async {
    messages
      ..receive('noe', 'Un')
      ..groupChats['chat-2'] = 'Coloc'
      ..receiveInGroupChat('chat-2', 'lea', 'Deux')
      ..eventChats['chat-1'] = 'Pique-nique'
      ..receiveInGroupChat('chat-1', 'sam', 'Trois');

    await openMessages(tester);

    Finder badgeIn(Finder parent, String count) => find.descendant(
      of: parent,
      matching: find.widgetWithText(Badge, count),
    );
    expect(badgeIn(find.byType(TabBar), '2'), findsOneWidget);
    expect(badgeIn(find.byType(TabBar), '1'), findsOneWidget);
    expect(badgeIn(find.byType(NavigationBar), '3'), findsOneWidget);
    // Private counts the friend and the private group.
    expect(badgeIn(tileOf('Noé'), '1'), findsOneWidget);
    expect(badgeIn(tileOf('Coloc'), '1'), findsOneWidget);
  });

  testWidgets('a message received shows at once, without a refresh', (
    tester,
  ) async {
    messages.receive('noe', 'Salut !');
    await openMessages(tester);
    expect(find.byType(Badge), findsWidgets);

    messages.receive('lea', 'Tu es au café ?');
    // Reloaded once the burst is over.
    await tester.pump(BusinessRules.conversationsReloadDelay);
    await tester.pumpAndSettle();

    expect(find.text('Tu es au café ?'), findsOneWidget);
    // Léa's conversation, now the most recent, comes first.
    expect(
      tester.getTopLeft(tileOf('Léa')).dy,
      lessThan(tester.getTopLeft(tileOf('Noé')).dy),
    );
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.widgetWithText(Badge, '2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a burst of messages does not reload the list for each', (
    tester,
  ) async {
    messages.receive('noe', 'Salut !');
    await openMessages(tester);
    final before = messages.fetches;

    for (var i = 0; i < 20; i++) {
      messages.receive('noe', 'Message $i');
    }
    await tester.pump(BusinessRules.conversationsReloadDelay);
    await tester.pumpAndSettle();

    expect(find.text('Message 19'), findsOneWidget);
    expect(messages.fetches - before, 1);
  });

  testWidgets('empty lists say what to do', (tester) async {
    await openMessages(tester);

    expect(find.textContaining('Pas encore de conversation privée'), findsOne);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    expect(find.byType(ConnectScreen), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await showEvents(tester);
    expect(find.textContaining('Rejoins un événement'), findsOneWidget);
  });

  testWidgets('a failure says why and can be retried', (tester) async {
    messages.failure = const NetworkFailure();
    await openMessages(tester);
    expect(find.textContaining('connexion'), findsWidgets);

    // Joined meanwhile, without a live event: only the retry shows it.
    messages
      ..failure = null
      ..groupChats['chat-2'] = 'Coloc';
    await tester.tap(find.text('Réessayer').first);
    await tester.pumpAndSettle();

    expect(tileOf('Coloc'), findsOneWidget);
  });

  testWidgets('another account never sees the previous one\'s messages', (
    tester,
  ) async {
    final auth = FakeAuthRepository(signedInUser: testUser);
    messages.receive('noe', 'Salut !');
    await pumpEvasionApp(tester, authRepository: auth, messages: messages);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tileOf('Noé'), findsOneWidget);

    await auth.signOut();
    await tester.pumpAndSettle();
    // The server now answers for the next account, without any live event
    // that would reload the list by chance.
    messages
      ..conversations.clear()
      ..messages.clear()
      ..groupChats['chat-2'] = 'Coloc';
    auth.signInAs(const AppUser(id: 'user-2', email: 'sam@epfl.ch'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Noé'), findsNothing);
    expect(find.text('Salut !'), findsNothing);
    expect(tileOf('Coloc'), findsOneWidget);
    // No unread message left from the previous account.
    expect(
      tester
          .widgetList<Badge>(find.byType(Badge))
          .where((badge) => badge.isLabelVisible),
      isEmpty,
    );
  });
}
