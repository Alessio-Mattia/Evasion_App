import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_groups_repository.dart';

void main() {
  late FakeGroupsRepository groups;
  late ProviderContainer container;
  final provider = groupPageControllerProvider('group-1');

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    groups = FakeGroupsRepository()..friends.addAll({'noe': 'Noé'});
    await groups.createGroup('Révisions', ['noe']);
    container = ProviderContainer(
      // Failures as they are, without retries.
      retry: (_, _) => null,
      overrides: [groupsRepositoryProvider.overrideWithValue(groups)],
    );
    addTearDown(container.dispose);
    container.listen(provider, (_, _) {});
  });

  GroupPageController controller() => container.read(provider.notifier);

  test('loads the group and its members, invitations included', () async {
    final page = await container.read(provider.future);

    expect(page.group.title, 'Révisions');
    expect(page.group.isAdmin, isTrue);
    expect(page.members.map((member) => member.userId), ['user-1', 'noe']);
    expect(page.members.last.status, MembershipStatus.pending);
  });

  test('a group the user is only invited to does not show', () async {
    groups.invite('group-2');
    final page = groupPageControllerProvider('group-2');
    container.listen(page, (_, _) {});

    await expectLater(
      container.read(page.future),
      throwsA(isA<NotFoundFailure>()),
    );
  });

  test('a rename shows at once', () async {
    await container.read(provider.future);

    expect(await controller().rename('Partiels'), isNull);
    expect(container.read(provider).value!.group.title, 'Partiels');
  });

  test('cancelling an invitation removes it', () async {
    await container.read(provider.future);

    expect(await controller().remove('noe'), isNull);
    expect(
      container.read(provider).value!.members.map((member) => member.userId),
      ['user-1'],
    );
  });

  test('an invitation beyond the limit says why', () async {
    await container.read(provider.future);
    groups.friends['lea'] = 'Léa';
    groups.failure = const LimitReachedFailure();

    expect(await controller().invite(['lea']), isA<LimitReachedFailure>());
    // The page stays as it was.
    expect(container.read(provider).value!.members, hasLength(2));
  });

  test('once removed from the group, the page says so', () async {
    await container.read(provider.future);
    groups.members.remove('group-1');

    await controller().refresh();

    expect(container.read(provider).error, isA<NotFoundFailure>());
  });

  test('leaving deletes the group of its last member', () async {
    await container.read(provider.future);

    expect(await controller().leave(), isNull);
    expect(groups.members, isEmpty);
  });
}
