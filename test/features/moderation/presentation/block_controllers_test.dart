import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/data/supabase_blocks_repository.dart';
import 'package:evasion/features/moderation/presentation/blocks/block_controllers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_blocks_repository.dart';

void main() {
  late FakeBlocksRepository blocks;
  late ProviderContainer container;

  setUp(() {
    blocks = FakeBlocksRepository()..names['noe'] = 'Noé';
    container = ProviderContainer(
      overrides: [blocksRepositoryProvider.overrideWithValue(blocks)],
    );
    addTearDown(container.dispose);
    container.listen(blockControllerProvider, (_, _) {});
  });

  Future<AppFailure?> block(String userId) =>
      container.read(blockControllerProvider.notifier).block(userId);

  /// The names in the list of the people blocked, loaded the first time
  /// and kept, as while its screen shows.
  Future<List<String?>> blockedNames() async {
    container.listen(blockedPeopleControllerProvider, (_, _) {});
    return [
      for (final person in await container.read(
        blockedPeopleControllerProvider.future,
      ))
        person.displayName,
    ];
  }

  test('blocks someone, who joins the list of the people blocked', () async {
    expect(await blockedNames(), isEmpty);

    expect(await block('noe'), isNull);

    expect(blocks.blockedIds, {'noe'});
    expect(await blockedNames(), ['Noé']);
    expect(container.read(blockControllerProvider).isLoading, isFalse);
  });

  test('a block that fails says why', () async {
    blocks.failure = const NetworkFailure();

    expect(await block('noe'), isA<NetworkFailure>());

    expect(blocks.blockedIds, isEmpty);
    expect(container.read(blockControllerProvider).isLoading, isFalse);
  });

  test('lists the people blocked, the latest first', () async {
    blocks.names['lea'] = 'Léa';
    await blocks.block('noe');
    await blocks.block('lea');

    expect(await blockedNames(), ['Léa', 'Noé']);
  });

  test('unblocks someone, who leaves the list', () async {
    await blocks.block('noe');
    expect(await blockedNames(), ['Noé']);

    final failure = await container
        .read(blockedPeopleControllerProvider.notifier)
        .unblock('noe');

    expect(failure, isNull);
    expect(blocks.blockedIds, isEmpty);
    expect(await blockedNames(), isEmpty);
  });

  test('an unblock that fails says why, and the list stays', () async {
    await blocks.block('noe');
    expect(await blockedNames(), ['Noé']);
    blocks.failure = const NetworkFailure();

    final failure = await container
        .read(blockedPeopleControllerProvider.notifier)
        .unblock('noe');

    expect(failure, isA<NetworkFailure>());
    expect(await blockedNames(), ['Noé']);
  });
}
