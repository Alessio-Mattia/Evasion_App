import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/notifications/data/supabase_notifications_repository.dart';
import 'package:evasion/features/notifications/presentation/notifications_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_notifications_repository.dart';

void main() {
  // The controller listens to the app coming back to the front.
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationsRepository repository;
  late ProviderContainer container;
  final provider = notificationsControllerProvider('me');

  setUp(() {
    repository = FakeNotificationsRepository()
      ..notifications = [
        testNotification(id: 'n2', name: 'Léa'),
        testNotification(name: 'Tom', readAt: DateTime.utc(2026, 12, 2)),
      ];
    container = ProviderContainer(
      // Each failure as it is, without the retries after a delay.
      retry: (_, _) => null,
      overrides: [
        notificationsRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    container.listen(provider, (_, _) {});
  });

  int unread() => container.read(unreadNotificationsProvider('me'));

  test('counts the notifications unread', () async {
    await container.read(provider.future);

    expect(unread(), 1);
  });

  test('marks those shown as read, not those arrived since', () async {
    await container.read(provider.future);
    repository.notifications = [
      testNotification(id: 'n3', name: 'Tom'),
      ...repository.notifications,
    ];

    await container.read(provider.notifier).markAllRead();

    expect(unread(), 0);
    expect(
      [
        for (final notification in repository.notifications)
          if (notification.readAt == null) notification.id,
      ],
      ['n3'],
    );
  });

  test('a failure to mark them leaves them unread', () async {
    await container.read(provider.future);
    repository.failure = const NetworkFailure();

    await container.read(provider.notifier).markAllRead();

    expect(unread(), 1);
  });

  test('refreshing shows the new ones', () async {
    await container.read(provider.future);
    repository.notifications = [
      testNotification(id: 'n3', name: 'Tom'),
      ...repository.notifications,
    ];

    await container.read(provider.notifier).refresh();

    expect(unread(), 2);
  });

  test('a failure to refresh keeps the list shown', () async {
    await container.read(provider.future);
    repository.failure = const NetworkFailure();

    await container.read(provider.notifier).refresh();

    expect(container.read(provider).value, hasLength(2));
    expect(container.read(provider).hasError, isFalse);
  });

  test('a failure to load shows, and a refresh can recover', () async {
    repository.failure = const NetworkFailure();
    container.invalidate(provider);
    await expectLater(
      container.read(provider.future),
      throwsA(isA<AppFailure>()),
    );

    repository.failure = null;
    await container.read(provider.notifier).refresh();

    expect(container.read(provider).value, hasLength(2));
  });
}
