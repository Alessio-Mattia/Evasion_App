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
  /// Opens the report sheet of Noé's profile, from the friends list.
  Future<void> openReportSheet(
    WidgetTester tester,
    FakeModerationRepository moderation,
  ) async {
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
  }

  /// Chooses [reason], then sends.
  Future<void> send(WidgetTester tester, String reason) async {
    await tester.tap(find.text(reason));
    await tester.pumpAndSettle();
    // The test window is smaller than a phone: the sheet scrolls.
    final send = find.widgetWithText(FilledButton, 'Envoyer');
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
  }

  testWidgets('a profile can be reported, and stays', (tester) async {
    final moderation = FakeModerationRepository();
    await openReportSheet(tester, moderation);

    expect(find.text('Signaler ce profil'), findsOneWidget);
    await send(tester, 'Semble avoir moins de 18 ans');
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

  testWidgets('the sheet stays while the report is sent', (tester) async {
    const delay = Duration(seconds: 2);
    final moderation = FakeModerationRepository()..delay = delay;
    await openReportSheet(tester, moderation);

    await send(tester, 'Faux profil ou usurpation');
    await tester.pump();
    // A tap beside the sheet, or back, while it sends.
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('Signaler ce profil'), findsOneWidget);

    await tester.pump(delay);
    await tester.pumpAndSettle();

    expect(moderation.reports.single.reason, ReportReason.fakeProfile);
    expect(find.text('Signaler ce profil'), findsNothing);
    expect(
      find.text('Merci, on va regarder. La personne n\'est pas prévenue.'),
      findsOneWidget,
    );
    expect(find.byType(OtherProfileScreen), findsOneWidget);
  });
}
