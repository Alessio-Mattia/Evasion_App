import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/push/push_messaging.dart';
import 'package:evasion/features/notifications/data/supabase_push_tokens_repository.dart';
import 'package:evasion/features/notifications/domain/push_tokens_repository.dart';
import 'package:evasion/features/notifications/presentation/push_registration.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_push_messaging.dart';
import '../../../helpers/fake_push_tokens_repository.dart';

void main() {
  late FakePushMessaging push;
  late FakePushTokensRepository devices;

  setUp(() {
    push = FakePushMessaging();
    devices = FakePushTokensRepository();
  });

  /// The registration, with [messaging] as the phone's push notifications:
  /// null as without Firebase.
  PushRegistration registration({PushMessaging? messaging}) {
    final container = ProviderContainer(
      overrides: [
        pushMessagingProvider.overrideWithValue(messaging),
        pushTokensRepositoryProvider.overrideWithValue(devices),
      ],
    );
    addTearDown(container.dispose);
    return container.read(pushRegistrationProvider.notifier);
  }

  test('once allowed, this device is registered', () async {
    await registration(messaging: push).start();

    expect(push.permissionRequests, 1);
    expect(devices.devices, {'token-1': PushPlatform.android});
  });

  test('refused, nothing is registered', () async {
    push.allowed = false;

    await registration(messaging: push).start();

    expect(devices.devices, isEmpty);
  });

  test('without Firebase, nothing happens', () async {
    await registration().start();

    expect(devices.devices, isEmpty);
  });

  test('without a token, nothing is registered', () async {
    push.currentToken = null;

    await registration(messaging: push).start();

    expect(devices.devices, isEmpty);
  });

  test('started twice, the user is asked once', () async {
    final pushes = registration(messaging: push);

    await pushes.start();
    await pushes.start();

    expect(push.permissionRequests, 1);
    expect(devices.registrations['token-1'], 1);
  });

  test('a renewed token is registered too', () async {
    await registration(messaging: push).start();

    push.renew('token-2');
    await pumpEventQueue();

    expect(devices.registrations['token-2'], 1);
  });

  test('a registration that fails is not thrown', () async {
    devices.failure = const NetworkFailure();

    await registration(messaging: push).start();

    expect(devices.devices, isEmpty);
  });

  test('stopping unregisters the device, and stops the renewals', () async {
    final pushes = registration(messaging: push);
    await pushes.start();

    await pushes.stop();
    push.renew('token-2');
    await pumpEventQueue();

    expect(devices.devices, isEmpty);
  });

  test(
    'stopping unregisters a device registered at an earlier launch',
    () async {
      devices.devices['token-1'] = PushPlatform.android;
      push.allowed = false;
      final pushes = registration(messaging: push);
      await pushes.start();

      await pushes.stop();

      expect(devices.devices, isEmpty);
    },
  );

  test('stopping offline does not throw', () async {
    final pushes = registration(messaging: push);
    await pushes.start();
    devices.failure = const NetworkFailure();

    await expectLater(pushes.stop(), completes);
  });

  test('after stopping, the next account registers again', () async {
    final pushes = registration(messaging: push);
    await pushes.start();
    await pushes.stop();

    await pushes.start();

    expect(devices.devices, {'token-1': PushPlatform.android});
  });
}
