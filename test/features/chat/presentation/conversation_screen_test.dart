import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/chat/presentation/conversation/message_bubble.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/profile/domain/public_profile.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_groups_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/fake_moderation_repository.dart';
import '../../../helpers/fake_profile_repositories.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeMessagesRepository messages;
  late FakeGroupsRepository groups;
  late FakeProfileStore profiles;

  setUp(() {
    messages = FakeMessagesRepository()..friends['noe'] = 'Noé';
    groups = FakeGroupsRepository();
    profiles = FakeProfileStore(completeProfile(testUser.id))
      ..others['noe'] = const PublicProfile(
        id: 'noe',
        displayName: 'Noé',
        age: 22,
        isStudentVerified: true,
      );
  });

  /// Opens the messages tab, then the conversation titled [title].
  Future<void> openConversation(
    WidgetTester tester,
    String title, {
    FakeModerationRepository? moderation,
  }) async {
    await pumpEvasionApp(
      tester,
      messages: messages,
      groups: groups,
      profiles: profiles,
      moderation: moderation,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(title).first);
    await tester.pumpAndSettle();
  }

  /// Starts the first conversation with Noé, from the friends list: an
  /// empty conversation is not in the list of conversations.
  Future<void> startConversation(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      messages: messages,
      groups: groups,
      profiles: profiles,
      connections: FakeConnectionsRepository()
        ..friends.add(testFriend(id: 'noe', name: 'Noé')),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Écrire à un ami'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Noé, 23'));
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

  testWidgets('a conversation opens from the list, its messages on each side', (
    tester,
  ) async {
    final id = await messages.openConversation('noe');
    messages.receive('noe', 'Salut !');
    await messages.sendMessage(id, 'Coucou');

    await openConversation(tester, 'Noé');

    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(bubbleOf(tester, 'Salut !').isMine, isFalse);
    expect(bubbleOf(tester, 'Coucou').isMine, isTrue);
    expect(find.text("Aujourd'hui"), findsOneWidget);
    // Still in the messages tab.
    expect(find.byType(NavigationBar), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('opening a conversation reads it: its badge goes', (
    tester,
  ) async {
    messages
      ..receive('noe', 'Un')
      ..receive('noe', 'Deux');
    await openConversation(tester, 'Noé');

    await tester.pump(
      BusinessRules.markAsReadDelay + BusinessRules.conversationsReloadDelay,
    );
    await tester.pumpAndSettle();

    final badges = tester.widgetList<Badge>(find.byType(Badge));
    expect(badges.where((badge) => badge.isLabelVisible), isEmpty);

    await closeApp(tester);
  });

  testWidgets('a message sent shows, and the field empties', (tester) async {
    await startConversation(tester);
    expect(find.text('Écris le premier message.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'À ce soir !');
    await tester.pump();
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pumpAndSettle();

    expect(bubbleOf(tester, 'À ce soir !').isMine, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );

    await closeApp(tester);
  });

  testWidgets('a message that fails to send stays in the field', (
    tester,
  ) async {
    await startConversation(tester);
    messages.failure = const NetworkFailure();

    await tester.enterText(find.byType(TextField), 'Tu es là ?');
    await tester.pump();
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Tu es là ?',
    );
    messages.failure = null;
    await closeApp(tester);
  });

  testWidgets('a long press selects a message, the cross unselects it', (
    tester,
  ) async {
    messages.receive('noe', 'Salut !');
    await openConversation(tester, 'Noé');

    await tester.longPress(find.text('Salut !'));
    await tester.pumpAndSettle();
    expect(bubbleOf(tester, 'Salut !').selected, isTrue);
    expect(find.byTooltip('Signaler'), findsOneWidget);

    await tester.tap(find.byTooltip('Annuler la sélection'));
    await tester.pumpAndSettle();
    expect(bubbleOf(tester, 'Salut !').selected, isFalse);
    expect(find.byTooltip('Signaler'), findsNothing);
    expect(find.text('Noé'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('back unselects the message before leaving', (tester) async {
    messages.receive('noe', 'Salut !');
    await openConversation(tester, 'Noé');
    await tester.longPress(find.text('Salut !'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(bubbleOf(tester, 'Salut !').selected, isFalse);
    await closeApp(tester);
  });

  testWidgets('the user deletes their message, after confirming', (
    tester,
  ) async {
    final id = await messages.openConversation('noe');
    await messages.sendMessage(id, 'Oups');
    await openConversation(tester, 'Noé');

    await tester.longPress(find.text('Oups'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Signaler'), findsNothing);
    await tester.tap(find.byTooltip('Supprimer'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer ce message ?'), findsOneWidget);
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();

    expect(find.text('Oups'), findsNothing);
    expect(find.text('Message supprimé'), findsWidgets);
    expect(find.byTooltip('Annuler la sélection'), findsNothing);

    await closeApp(tester);
  });

  testWidgets("the others' messages cannot be deleted", (tester) async {
    messages.receive('noe', 'Salut !');
    await openConversation(tester, 'Noé');

    await tester.longPress(find.text('Salut !'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Supprimer'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('a deleted message cannot be selected', (tester) async {
    final id = await messages.openConversation('noe');
    final sent = await messages.sendMessage(id, 'Oups');
    await messages.deleteMessage(sent);
    await openConversation(tester, 'Noé');

    await tester.longPress(find.text('Message supprimé').last);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Annuler la sélection'), findsNothing);
    await closeApp(tester);
  });

  testWidgets(
    "the user reports someone's message: it leaves the conversation",
    (tester) async {
      final moderation = FakeModerationRepository();
      final rude = messages.receive('noe', 'Message méchant');
      messages.receive('noe', 'Salut !');
      await openConversation(tester, 'Noé', moderation: moderation);

      await tester.longPress(find.text('Message méchant'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Signaler'));
      await tester.pumpAndSettle();
      expect(find.text('Signaler ce message'), findsOneWidget);
      await tester.tap(find.text('Harcèlement ou menaces'));
      await tester.pumpAndSettle();
      final send = find.widgetWithText(FilledButton, 'Envoyer');
      await tester.ensureVisible(send);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(moderation.reports.single.target, ReportTarget.message);
      expect(moderation.reports.single.targetId, rude.id);
      expect(moderation.reports.single.reason, ReportReason.harassment);
      expect(find.text('Message méchant'), findsNothing);
      expect(find.text('Salut !'), findsOneWidget);

      await closeApp(tester);
    },
  );

  testWidgets('a report given up keeps the message', (tester) async {
    final moderation = FakeModerationRepository();
    messages.receive('noe', 'Salut !');
    await openConversation(tester, 'Noé', moderation: moderation);

    await tester.longPress(find.text('Salut !'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Signaler'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(moderation.reports, isEmpty);
    expect(find.text('Salut !'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('no longer friends: the history stays, writing is closed', (
    tester,
  ) async {
    messages.receive('noe', 'Salut !');
    messages.friends.clear();

    // The fake names a former friend so in the list.
    await openConversation(tester, 'Ancien ami');

    expect(find.text('Salut !'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Tu ne peux plus écrire à cette personne'), findsWidgets);

    await closeApp(tester);
  });

  testWidgets("the friend's name opens their profile", (tester) async {
    messages.receive('noe', 'Salut !');
    await openConversation(tester, 'Noé');

    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text('Noé')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OtherProfileScreen), findsOneWidget);
    expect(find.text('Noé, 22'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('in a group, messages are signed by their authors', (
    tester,
  ) async {
    messages.groupChats['chat-1'] = 'Coloc';
    groups.members['group-chat-1'] = [
      for (final (id, name) in [(messages.me, 'Moi'), ('lea', 'Léa')])
        EventMember(
          userId: id,
          displayName: name,
          role: GroupRole.member,
          status: MembershipStatus.accepted,
          joinedAt: DateTime(2026),
        ),
    ];
    messages
      ..receiveInGroupChat('chat-1', 'lea', 'Courses ce soir ?')
      // Someone who left the group since.
      ..receiveInGroupChat('chat-1', 'sam', 'Moi je peux');

    await openConversation(tester, 'Coloc');

    expect(bubbleOf(tester, 'Courses ce soir ?').author, 'Léa');
    expect(bubbleOf(tester, 'Moi je peux').author, 'Ancien participant');

    await closeApp(tester);
  });

  EventMember groupMember(String id, String name) => EventMember(
    userId: id,
    displayName: name,
    role: GroupRole.member,
    status: MembershipStatus.accepted,
    joinedAt: DateTime(2026),
  );

  testWidgets('someone who joins while the chat is open is named', (
    tester,
  ) async {
    messages.groupChats['chat-1'] = 'Coloc';
    groups.members['group-chat-1'] = [
      groupMember(messages.me, 'Moi'),
      groupMember('lea', 'Léa'),
    ];
    messages.receiveInGroupChat('chat-1', 'lea', 'Courses ce soir ?');
    await openConversation(tester, 'Coloc');

    // Sam joins the group, then writes.
    groups.members['group-chat-1']!.add(groupMember('sam', 'Sam'));
    messages.receiveInGroupChat('chat-1', 'sam', 'Je viens aussi');
    await tester.pumpAndSettle();

    expect(bubbleOf(tester, 'Je viens aussi').author, 'Sam');
    expect(find.text('Ancien participant'), findsNothing);

    await closeApp(tester);
  });

  testWidgets('if the members cannot load, nobody is called a former one', (
    tester,
  ) async {
    messages.groupChats['chat-1'] = 'Coloc';
    groups.failure = const NetworkFailure();
    messages.receiveInGroupChat('chat-1', 'lea', 'Courses ce soir ?');

    await openConversation(tester, 'Coloc');

    expect(bubbleOf(tester, 'Courses ce soir ?').author, isNull);
    expect(find.text('Ancien participant'), findsNothing);

    groups.failure = null;
    await closeApp(tester);
  });

  testWidgets('what the user types while sending stays in the field', (
    tester,
  ) async {
    await startConversation(tester);
    messages.sendDelay = const Duration(seconds: 1);

    await tester.enterText(find.byType(TextField), 'Un');
    await tester.pump();
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pump();
    // Typed on while the first message is on its way.
    await tester.enterText(find.byType(TextField), 'Un deux');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(bubbleOf(tester, 'Un').isMine, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'deux',
    );

    await closeApp(tester);
  });
}
