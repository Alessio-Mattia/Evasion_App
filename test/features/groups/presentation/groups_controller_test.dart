import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_groups_repository.dart';

void main() {
  late FakeGroupsRepository groups;
  late ProviderContainer container;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    groups = FakeGroupsRepository()..friends['noe'] = 'Noé';
    container = ProviderContainer(
      overrides: [groupsRepositoryProvider.overrideWithValue(groups)],
    );
    addTearDown(container.dispose);
  });

  /// Loads the groups, kept alive as by the screen watching them.
  Future<void> load() {
    container.listen(groupsControllerProvider, (_, _) {});
    return container.read(groupsControllerProvider.future);
  }

  GroupsController controller() =>
      container.read(groupsControllerProvider.notifier);

  test('lists the invitations apart', () async {
    groups.invite('invited');
    await groups.createGroup('Coloc', const []);
    await load();

    expect(container.read(groupInvitationsProvider).map((group) => group.id), [
      'invited',
    ]);
  });

  test('a group created gives its chat', () async {
    await load();
    final outcome = await controller().create('Révisions', ['noe']);

    expect(outcome.failure, isNull);
    expect(outcome.conversationId, FakeGroupsRepository.chatOf('group-1'));
    expect(container.read(groupsControllerProvider).value, hasLength(1));
  });

  test('a creation that fails says why', () async {
    await load();
    final outcome = await controller().create('Révisions', ['stranger']);

    expect(outcome.failure, isA<PermissionDeniedFailure>());
    expect(outcome.conversationId, isNull);
  });

  test('an invitation accepted gives the chat of the group', () async {
    groups.invite('group-1');
    await load();

    final outcome = await controller().accept('group-1');

    expect(outcome.conversationId, FakeGroupsRepository.chatOf('group-1'));
    expect(container.read(groupInvitationsProvider), isEmpty);
  });

  test('an invitation gone meanwhile leaves the list', () async {
    groups.invite('group-1');
    await load();
    groups.members.remove('group-1');

    final outcome = await controller().accept('group-1');

    expect(outcome.failure, isA<NotFoundFailure>());
    expect(container.read(groupInvitationsProvider), isEmpty);
  });

  test('declining an invitation already gone is no failure', () async {
    groups.invite('group-1');
    await load();
    groups.members.remove('group-1');

    expect(await controller().decline('group-1'), isNull);
    expect(container.read(groupInvitationsProvider), isEmpty);
  });

  test('a refresh that fails keeps the groups shown', () async {
    groups.invite('group-1');
    await load();
    groups.failure = const NetworkFailure();

    await controller().refresh();

    expect(container.read(groupsControllerProvider).value, hasLength(1));
  });
}
