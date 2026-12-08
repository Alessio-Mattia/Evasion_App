import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_messages_repository.dart';

void main() {
  late FakeMessagesRepository messages;
  late ProviderContainer container;

  setUp(() {
    messages = FakeMessagesRepository()..friends['lea'] = 'Léa';
    container = ProviderContainer(
      overrides: [messagesRepositoryProvider.overrideWithValue(messages)],
    );
    addTearDown(container.dispose);
  });

  ConversationsControllerProvider provider() =>
      conversationsControllerProvider(messages.me);

  test('a conversation opened during a load is in the list once open '
      'returns', () async {
    container.listen(provider(), (_, _) {});
    await container.read(provider().future);
    messages.fetchDelay = const Duration(milliseconds: 20);

    // A load already under way, as when a message arrives.
    final refreshing = container.read(provider().notifier).refresh();
    final id = await container.read(provider().notifier).open('lea');

    expect(
      container.read(provider()).value!.map((conversation) => conversation.id),
      contains(id),
    );
    await refreshing;
  });
}
