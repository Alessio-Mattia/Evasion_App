import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/connections/data/supabase_connections_repository.dart';
import 'package:evasion/features/connections/presentation/friends/friends_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_connections_repository.dart';

void main() {
  late FakeConnectionsRepository connections;
  late ProviderContainer container;

  setUp(() {
    connections = FakeConnectionsRepository()
      ..friends.addAll([
        testFriend(id: 'noe', name: 'Noé'),
        testFriend(id: 'emile', name: 'émile'),
        testFriend(id: 'lea', name: 'Léa'),
      ]);
    container = ProviderContainer(
      overrides: [connectionsRepositoryProvider.overrideWithValue(connections)],
    );
    addTearDown(container.dispose);
    container.listen(friendsControllerProvider, (_, _) {});
  });

  List<String> names() => [
    for (final friend in container.read(friendsControllerProvider).value!)
      friend.displayName,
  ];

  test('friends come in alphabetical order, whatever the accents', () async {
    await container.read(friendsControllerProvider.future);

    expect(names(), ['émile', 'Léa', 'Noé']);
  });

  test('a friend removed leaves the list, without loading it again', () async {
    await container.read(friendsControllerProvider.future);
    // Made meanwhile: a new load would show them.
    connections.friends.add(testFriend(id: 'zoe', name: 'Zoé'));

    final failure = await container
        .read(friendsControllerProvider.notifier)
        .remove('noe');

    expect(failure, isNull);
    expect(connections.friends.map((friend) => friend.userId), [
      'emile',
      'lea',
      'zoe',
    ]);
    expect(names(), ['émile', 'Léa']);
  });

  test('a removal refused says why, and keeps the list', () async {
    await container.read(friendsControllerProvider.future);
    connections.failure = const NetworkFailure();

    final failure = await container
        .read(friendsControllerProvider.notifier)
        .remove('noe');

    expect(failure, isA<NetworkFailure>());
    expect(names(), ['émile', 'Léa', 'Noé']);
  });
}
