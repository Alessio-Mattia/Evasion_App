import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:evasion/features/moderation/presentation/blocks/blocked_people_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_blocks_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeBlocksRepository blocks;

  setUp(() {
    blocks = FakeBlocksRepository(me: testUser.id);
  });

  /// Opens the people blocked, from the settings.
  Future<void> openBlockedPeople(WidgetTester tester) async {
    await pumpEvasionApp(tester, blocks: blocks);
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Paramètres'));
    await tester.pumpAndSettle();
    final row = find.text('Personnes bloquées');
    await tester.scrollUntilVisible(row, 200);
    // Fully on screen, not under the tab bar.
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(BlockedPeopleScreen), findsOneWidget);
  }

  void blockNoe() => blocks.blocked.add(
    BlockedPerson(
      userId: 'noe',
      blockedAt: DateTime(2026, 12, 12, 10),
      displayName: 'Noé Martin',
    ),
  );

  Future<void> unblock(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Débloquer'));
    await tester.pumpAndSettle();
  }

  Finder confirmButton() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, 'Débloquer'),
  );

  testWidgets('says when nobody is blocked', (tester) async {
    await openBlockedPeople(tester);

    expect(find.text("Tu n'as bloqué personne."), findsOneWidget);
  });

  testWidgets('shows the people blocked: initials, name and date', (
    tester,
  ) async {
    blockNoe();
    blocks.blocked.add(
      BlockedPerson(userId: 'anon', blockedAt: DateTime(2026, 11, 2)),
    );
    await openBlockedPeople(tester);

    expect(find.text('NM'), findsOneWidget);
    expect(find.text('Noé Martin'), findsOneWidget);
    expect(find.text('Depuis le 12 déc. 2026'), findsOneWidget);
    expect(find.text('Profil incomplet'), findsOneWidget);
  });

  testWidgets('unblocks someone once confirmed', (tester) async {
    blockNoe();
    await openBlockedPeople(tester);

    await unblock(tester);
    expect(find.text('Débloquer Noé Martin ?'), findsOneWidget);
    expect(find.textContaining('scanner à nouveau'), findsOneWidget);
    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, isEmpty);
    expect(find.text('Noé Martin'), findsNothing);
    expect(find.text("Tu n'as bloqué personne."), findsOneWidget);
  });

  testWidgets('cancelling keeps the person blocked', (tester) async {
    blockNoe();
    await openBlockedPeople(tester);

    await unblock(tester);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    expect(blocks.blockedIds, {'noe'});
    expect(find.text('Noé Martin'), findsOneWidget);
  });

  testWidgets('an unblock that fails says why, and the person stays', (
    tester,
  ) async {
    blockNoe();
    await openBlockedPeople(tester);
    blocks.failure = const NetworkFailure();

    await unblock(tester);
    await tester.tap(confirmButton());
    await tester.pumpAndSettle();

    expect(find.textContaining('Pas de connexion'), findsOneWidget);
    expect(find.text('Noé Martin'), findsOneWidget);
  });

  testWidgets('a list that cannot load can be loaded again', (tester) async {
    blocks.failure = const NetworkFailure();
    await openBlockedPeople(tester);

    expect(find.textContaining('Pas de connexion'), findsOneWidget);
    blocks.failure = null;
    blockNoe();
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();

    expect(find.text('Noé Martin'), findsOneWidget);
  });
}
