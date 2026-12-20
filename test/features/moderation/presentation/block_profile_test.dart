import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/connections/presentation/friends/friends_screen.dart';
import 'package:evasion/features/profile/domain/public_profile.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_blocks_repository.dart';
import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_profile_repositories.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeBlocksRepository blocks;
  late FakeConnectionsRepository connections;

  setUp(() {
    blocks = FakeBlocksRepository(me: testUser.id);
    connections = FakeConnectionsRepository()
      ..friends.add(testFriend(id: 'noe', name: 'Noé'));
  });

  /// Opens the block dialog of Noé's profile, from the friends list.
  Future<void> openBlockDialog(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      blocks: blocks,
      connections: connections,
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
    await tester.tap(find.byTooltip('Écrire à un ami'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voir le profil'));
    await tester.pumpAndSettle();
    expect(find.byType(OtherProfileScreen), findsOneWidget);

    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bloquer'));
    await tester.pumpAndSettle();
  }

  Finder confirmButton() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, 'Bloquer'),
  );

  /// Noé's line in the friends list.
  Finder noeInFriends() => find.descendant(
    of: find.byType(FriendsScreen),
    matching: find.textContaining('Noé'),
  );

  testWidgets('blocking says what it does, then leaves the profile', (
    tester,
  ) async {
    await openBlockDialog(tester);

    expect(find.text('Bloquer Noé ?'), findsOneWidget);
    expect(find.textContaining('ne sera pas prévenue'), findsOneWidget);
    expect(find.textContaining('dans les paramètres'), findsOneWidget);

    // As the server does: the friendship ends with the block.
    connections.friends.clear();
    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, {'noe'});
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(OtherProfileScreen), findsNothing);
    // Back on the friends list, loaded again: Noé is gone.
    expect(find.byType(FriendsScreen), findsOneWidget);
    expect(noeInFriends(), findsNothing);
  });

  testWidgets('cancelling blocks nobody', (tester) async {
    await openBlockDialog(tester);

    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, isEmpty);
    expect(find.byType(OtherProfileScreen), findsOneWidget);
  });

  testWidgets('a block that fails says why, and the dialog stays', (
    tester,
  ) async {
    await openBlockDialog(tester);
    blocks.failure = const NetworkFailure();

    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('connexion'), findsOneWidget);

    // Trying again works.
    blocks.failure = null;
    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, {'noe'});
    expect(find.byType(OtherProfileScreen), findsNothing);
  });

  testWidgets('the dialog stays while blocking', (tester) async {
    await openBlockDialog(tester);
    blocks.delay = const Duration(seconds: 2);

    await tester.tap(confirmButton());
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // A tap outside, then back: neither closes it while blocking. Each is
    // checked once a dialog closing would be gone.
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(OtherProfileScreen), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, {'noe'});
    expect(find.byType(OtherProfileScreen), findsNothing);
    expect(find.byType(FriendsScreen), findsOneWidget);
  });
}
