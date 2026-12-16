import 'package:evasion/features/auth/presentation/sign_in_email_screen.dart';
import 'package:evasion/features/notifications/domain/push_tokens_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_push_messaging.dart';
import '../../../helpers/fake_push_tokens_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  testWidgets('the tabs register this device, signing out forgets it', (
    tester,
  ) async {
    final auth = FakeAuthRepository(signedInUser: testUser);
    final devices = _SignedInDevices(auth);
    await pumpEvasionApp(
      tester,
      authRepository: auth,
      push: FakePushMessaging(),
      pushTokens: devices,
    );
    expect(devices.devices, {'token-1': PushPlatform.android});

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Paramètres'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Se déconnecter'), 200);
    await tester.ensureVisible(find.text('Se déconnecter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();

    expect(find.byType(SignInEmailScreen), findsOneWidget);
    expect(devices.devices, isEmpty);
    expect(devices.unregisteredSignedIn, isTrue);
  });
}

/// Checks that the device is forgotten while the user is still signed in:
/// the server only lets them forget their own devices.
class _SignedInDevices extends FakePushTokensRepository {
  _SignedInDevices(this.auth);

  final FakeAuthRepository auth;
  bool? unregisteredSignedIn;

  @override
  Future<void> unregister(String token) async {
    unregisteredSignedIn = auth.currentUser != null;
    await super.unregister(token);
  }
}
