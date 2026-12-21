import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/connections/domain/like.dart';
import 'package:evasion/features/profile/domain/public_profile.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_likes_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/fake_profile_repositories.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeLikesRepository likes;
  late FakeConnectionsRepository connections;
  late FakeMessagesRepository messages;

  setUp(() {
    likes = FakeLikesRepository()..friends['noe'] = 'Noé';
    connections = FakeConnectionsRepository()
      ..friends.add(testFriend(id: 'noe', name: 'Noé'));
    messages = FakeMessagesRepository(me: testUser.id)..friends['noe'] = 'Noé';
  });

  /// Opens the profile of Noé, on a screen tall enough to show it whole.
  Future<void> openProfile(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4500);
    addTearDown(tester.view.reset);
    await pumpEvasionApp(
      tester,
      likes: likes,
      connections: connections,
      messages: messages,
      profiles: FakeProfileStore(completeProfile(testUser.id))
        ..others['noe'] = const PublicProfile(
          id: 'noe',
          displayName: 'Noé',
          age: 22,
          isStudentVerified: true,
        ),
    );
    final context = tester.element(find.byType(NavigationBar));
    unawaited(GoRouter.of(context).push('/messages/friends/profile/noe'));
    await tester.pumpAndSettle();
    expect(find.byType(OtherProfileScreen), findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  MatchedFriend noeMatch({String? theirMessage}) => MatchedFriend(
    userId: 'noe',
    displayName: 'Noé',
    age: 22,
    isStudentVerified: true,
    matchedAt: DateTime.now(),
    theirMessage: theirMessage,
  );

  testWidgets('someone who is not a friend cannot be liked', (tester) async {
    connections.friends.clear();
    await openProfile(tester);

    expect(find.text('Liker'), findsNothing);
    expect(find.textContaining('like'), findsNothing);
  });

  testWidgets('touching the button likes nobody: it explains first', (
    tester,
  ) async {
    await openProfile(tester);
    await tap(tester, 'Liker');

    expect(likes.pending, isEmpty);
    expect(find.text('Liker Noé ?'), findsOneWidget);
    expect(find.textContaining('reste secret, sauf si Noé'), findsOneWidget);
    expect(
      find.text('Tu ne pourras pas le retirer pendant 7 jours.'),
      findsOneWidget,
    );

    await tap(tester, 'Annuler');
    expect(likes.pending, isEmpty);
    expect(find.text('Liker'), findsOneWidget);
  });

  testWidgets('confirming likes, with the message, and shows it', (
    tester,
  ) async {
    await openProfile(tester);
    await tap(tester, 'Liker');
    await tester.enterText(find.byType(TextField), 'Un café ?');
    await tester.pump();
    await tap(tester, 'Confirmer le like');

    expect(likes.pending, {'noe': 'Un café ?'});
    expect(find.text('Tu as liké Noé'), findsOneWidget);
    expect(find.text('Un café ?'), findsOneWidget);
    // Too early to remove it.
    expect(find.text('Retirer mon like'), findsNothing);
    expect(
      find.textContaining('Tu pourras retirer ton like à partir du'),
      findsOneWidget,
    );
  });

  testWidgets('a message too long cannot be sent', (tester) async {
    await openProfile(tester);
    await tap(tester, 'Liker');
    await tester.enterText(find.byType(TextField), 'a' * 301);
    await tester.pump();

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirmer le like'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('the message of a like can be changed', (tester) async {
    likes.pending['noe'] = 'Un café ?';
    await openProfile(tester);
    await tap(tester, 'Modifier le message');

    expect(find.widgetWithText(TextField, 'Un café ?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Un thé ?');
    await tester.pump();
    await tap(tester, 'Enregistrer');

    expect(likes.pending, {'noe': 'Un thé ?'});
    expect(find.text('Un thé ?'), findsOneWidget);
  });

  testWidgets('a like back shows the match at once, then writes', (
    tester,
  ) async {
    likes.likedByFriends.add('noe');
    await openProfile(tester);
    // Nothing tells that Noé liked the user.
    expect(find.text("C'est un match !"), findsNothing);

    await tap(tester, 'Liker');
    await tap(tester, 'Confirmer le like');

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text("Noé t'a liké aussi."), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Écrire'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(find.byType(OtherProfileScreen), findsNothing);
  });

  testWidgets('after 7 days a like is removed once confirmed', (tester) async {
    likes
      ..pending['noe'] = null
      ..likedAt['noe'] = DateTime.now().subtract(const Duration(days: 8));
    await openProfile(tester);
    await tap(tester, 'Retirer mon like');

    expect(find.textContaining('pendant 7 jours'), findsOneWidget);
    await tap(tester, 'Garder');
    expect(likes.pending, contains('noe'));

    await tap(tester, 'Retirer mon like');
    await tap(tester, 'Retirer mon like');
    expect(likes.pending, isEmpty);
    expect(find.text('Liker'), findsOneWidget);

    // Liking again so soon is refused, and says why.
    await tap(tester, 'Liker');
    await tap(tester, 'Confirmer le like');
    expect(likes.pending, isEmpty);
    expect(find.textContaining('moins de 7 jours'), findsOneWidget);
  });

  testWidgets('removing a like matched meanwhile tells the match', (
    tester,
  ) async {
    likes
      ..pending['noe'] = null
      ..likedAt['noe'] = DateTime.now().subtract(const Duration(days: 8));
    await openProfile(tester);
    likes.matches['noe'] = noeMatch(theirMessage: 'Avec plaisir');
    await tap(tester, 'Retirer mon like');
    await tap(tester, 'Retirer mon like');

    expect(likes.matches, contains('noe'));
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Avec plaisir'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a match shows both messages, and can be cancelled', (
    tester,
  ) async {
    likes.matches['noe'] = noeMatch(theirMessage: 'Avec plaisir')
        .copyWith(myMessage: 'Un café ?');
    await openProfile(tester);

    expect(find.text("C'est un match !"), findsOneWidget);
    expect(find.text('Avec plaisir'), findsOneWidget);
    expect(find.text('Un café ?'), findsOneWidget);

    await tap(tester, 'Annuler le match');
    expect(find.textContaining('Noé recevra une notification'), findsOneWidget);
    await tap(tester, 'Annuler le match');

    expect(likes.cancelledMatchesTold, ['noe']);
    expect(find.text('Liker'), findsOneWidget);
  });

  testWidgets('a match made meanwhile shows when the app comes back', (
    tester,
  ) async {
    likes.pending['noe'] = null;
    await openProfile(tester);
    likes.pending.clear();
    likes.matches['noe'] = noeMatch();

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(find.text("C'est un match !"), findsOneWidget);
  });

  testWidgets('a failure keeps the sheet and its message', (tester) async {
    await openProfile(tester);
    await tap(tester, 'Liker');
    await tester.enterText(find.byType(TextField), 'Un café ?');
    await tester.pump();
    likes.failure = const NetworkFailure();
    await tap(tester, 'Confirmer le like');

    expect(find.text('Liker Noé ?'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Un café ?'), findsOneWidget);

    likes.failure = null;
    await tap(tester, 'Confirmer le like');
    expect(likes.pending, {'noe': 'Un café ?'});
  });

  testWidgets('a like that cannot be loaded can be tried again', (
    tester,
  ) async {
    likes.failure = const NetworkFailure();
    await openProfile(tester);
    expect(find.text('Liker'), findsNothing);

    likes.failure = null;
    await tap(tester, 'Réessayer');
    expect(find.text('Liker'), findsOneWidget);
  });
}
