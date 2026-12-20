import 'package:evasion/core/push/push_messaging.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirebaseMessaging extends Mock implements FirebaseMessaging {}

void main() {
  late _MockFirebaseMessaging firebase;
  late FirebasePushMessaging push;

  setUp(() {
    firebase = _MockFirebaseMessaging();
    push = FirebasePushMessaging(firebase);
  });

  test('gives the notification that launched the app, once', () async {
    when(() => firebase.getInitialMessage()).thenAnswer(
      (_) async => const RemoteMessage(
        data: {'type': 'message', 'conversation_id': 'c1', 'extra': 3},
      ),
    );

    // Only its strings: FCM data holds strings only.
    expect(await push.launchTap(), {
      'type': 'message',
      'conversation_id': 'c1',
    });
    // Signing in again later must not open it again.
    expect(await push.launchTap(), isNull);
    verify(() => firebase.getInitialMessage()).called(1);
  });

  test('nothing when the app was launched otherwise', () async {
    when(() => firebase.getInitialMessage()).thenAnswer((_) async => null);

    expect(await push.launchTap(), isNull);
  });

  test('nothing when Firebase fails', () async {
    when(() => firebase.getInitialMessage())
        .thenThrow(Exception('no Google Play services'));

    expect(await push.launchTap(), isNull);
  });
}
