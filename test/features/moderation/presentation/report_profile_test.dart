import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/profile/domain/public_profile.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_moderation_repository.dart';
import '../../../helpers/fake_profile_repositories.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  testWidgets('a profile can be reported, and stays', (tester) async {
    final moderation = FakeModerationRepository();
    await pumpEvasionApp(
      tester,
      moderation: moderation,
      connections: FakeConnectionsRepository()
        ..friends.add(testFriend(id: 'noe', name: 'Noé')),
      profiles: FakeProfileStore(completeProfile(testUser.id))
        ..others['noe'] = const PublicProfile(
          id: 'noe',
          displayName: 'Noé',
          age: 22,
          isStudentVerified: true,
        ),
    );
    // Noé's profile, from the friends list.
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
    await tester.tap(find.text('Signaler'));
    await tester.pumpAndSettle();

    expect(find.text('Signaler ce profil'), findsOneWidget);
    await tester.tap(find.text('Semble avoir moins de 18 ans'));
    await tester.pumpAndSettle();
    // The test window is smaller than a phone: the sheet scrolls.
    final send = find.widgetWithText(FilledButton, 'Envoyer');
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(moderation.reports.single, (
      target: ReportTarget.profile,
      targetId: 'noe',
      reason: ReportReason.minor,
      details: null,
    ));
    expect(find.byType(OtherProfileScreen), findsOneWidget);
    expect(find.text('Noé, 22'), findsOneWidget);
  });
}
