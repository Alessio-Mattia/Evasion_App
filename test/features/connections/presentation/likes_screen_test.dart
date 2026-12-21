import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/connections/domain/like.dart';
import 'package:evasion/features/connections/presentation/likes/likes_screen.dart';
import 'package:evasion/features/profile/domain/public_profile.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_likes_repository.dart';
import '../../../helpers/fake_profile_repositories.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeLikesRepository likes;

  setUp(() {
    likes = FakeLikesRepository()..friends.addAll({'noe': 'Noé', 'lea': 'Léa'});
  });

  MatchedFriend noeMatch() => MatchedFriend(
    userId: 'noe',
    displayName: 'Noé',
    age: 22,
    isStudentVerified: true,
    matchedAt: DateTime.now(),
    theirMessage: 'Avec\nplaisir',
  );

  /// Opens the page from the messages, as the user does.
  Future<void> openLikes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4500);
    addTearDown(tester.view.reset);
    await pumpEvasionApp(
      tester,
      likes: likes,
      connections: FakeConnectionsRepository()
        ..friends.addAll([
          testFriend(id: 'noe', name: 'Noé'),
          testFriend(id: 'lea', name: 'Léa'),
        ]),
      profiles: FakeProfileStore(completeProfile(testUser.id))
        ..others['noe'] = const PublicProfile(
          id: 'noe',
          displayName: 'Noé',
          age: 22,
          isStudentVerified: true,
        ),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Likes et matchs'));
    await tester.pumpAndSettle();
    expect(find.byType(LikesScreen), findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('matches and likes given show in their own tab', (tester) async {
    likes
      ..matches['noe'] = noeMatch()
      ..pending['lea'] = 'Un café ?';
    await openLikes(tester);

    expect(find.textContaining('Noé'), findsOneWidget);
    expect(find.text('Avec plaisir'), findsOneWidget);
    expect(find.textContaining('Léa'), findsNothing);

    await tap(tester, 'Likes envoyés');
    expect(find.textContaining('Léa'), findsOneWidget);
    expect(find.text('Ton message : Un café ?'), findsOneWidget);
  });

  testWidgets('nothing tells that someone liked the user', (tester) async {
    likes.likedByFriends.add('noe');
    await openLikes(tester);

    expect(find.textContaining('Pas encore de match'), findsOneWidget);
    expect(find.textContaining('Noé'), findsNothing);
    await tap(tester, 'Likes envoyés');
    expect(find.textContaining('Aucun like en attente'), findsOneWidget);
    expect(find.textContaining('Noé'), findsNothing);
  });

  testWidgets('a like read just before its match only shows as a match', (
    tester,
  ) async {
    likes
      ..pending['noe'] = null
      ..matches['noe'] = noeMatch();
    await openLikes(tester);

    expect(find.textContaining('Noé'), findsOneWidget);
    await tap(tester, 'Likes envoyés');
    expect(find.textContaining('Aucun like en attente'), findsOneWidget);
  });

  testWidgets('cancelling a match on the profile updates the page', (
    tester,
  ) async {
    likes.matches['noe'] = noeMatch();
    await openLikes(tester);
    await tester.tap(find.textContaining('Noé'));
    await tester.pumpAndSettle();
    expect(find.byType(OtherProfileScreen), findsOneWidget);

    await tap(tester, 'Annuler le match');
    await tap(tester, 'Annuler le match');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(LikesScreen), findsOneWidget);
    expect(find.textContaining('Pas encore de match'), findsOneWidget);
  });

  testWidgets('pulling an empty list reloads it', (tester) async {
    await openLikes(tester);
    likes.matches['noe'] = noeMatch();
    await tester.fling(
      find.textContaining('Pas encore de match'),
      const Offset(0, 600),
      1500,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Noé'), findsOneWidget);
  });

  testWidgets('a failure can be tried again', (tester) async {
    likes.failure = const NetworkFailure();
    await openLikes(tester);
    expect(find.textContaining('Pas encore de match'), findsNothing);

    likes
      ..failure = null
      ..matches['noe'] = noeMatch();
    await tap(tester, 'Réessayer');
    expect(find.textContaining('Noé'), findsOneWidget);
  });
}
