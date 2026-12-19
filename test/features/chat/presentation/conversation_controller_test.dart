import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_messages_repository.dart';

void main() {
  late FakeMessagesRepository messages;
  late ProviderContainer container;
  late String conversation;

  setUp(() async {
    messages = FakeMessagesRepository()..friends['noe'] = 'Noé';
    conversation = await messages.openConversation('noe');
    container = ProviderContainer(
      overrides: [messagesRepositoryProvider.overrideWithValue(messages)],
    );
    addTearDown(container.dispose);
  });

  ConversationControllerProvider provider() =>
      conversationControllerProvider(messages.me, conversation);

  /// Opens the conversation, as its screen does, and keeps it open.
  Future<ConversationView> open() async {
    container.listen(provider(), (_, _) {});
    return container.read(provider().future);
  }

  /// A test that closes the conversation at its end, as leaving its screen
  /// does: its pending timers go with it.
  void chatTest(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      await body(tester);
      container.dispose();
    });
  }

  List<String?> bodies() => [
    for (final message in container.read(provider()).value!.messages)
      message.body,
  ];

  chatTest('shows the latest messages, the oldest first', (tester) async {
    messages
      ..receive('noe', 'Un')
      ..receive('noe', 'Deux');

    final view = await open();

    expect(bodies(), ['Un', 'Deux']);
    expect(view.hasOlder, isFalse);
  });

  chatTest('loads older messages page by page, then stops', (tester) async {
    for (var i = 0; i < BusinessRules.messagesPageSize + 10; i++) {
      messages.receive('noe', 'Message $i');
    }

    var view = await open();
    expect(view.messages, hasLength(BusinessRules.messagesPageSize));
    expect(view.messages.first.body, 'Message 10');
    expect(view.hasOlder, isTrue);

    await container.read(provider().notifier).loadOlder();
    view = container.read(provider()).value!;

    expect(view.messages, hasLength(BusinessRules.messagesPageSize + 10));
    expect(view.messages.first.body, 'Message 0');
    expect(view.hasOlder, isFalse);
  });

  chatTest('a message received live is added, once', (tester) async {
    messages.receive('noe', 'Un');
    await open();

    messages.receive('noe', 'Deux');
    await tester.pump();

    expect(bodies(), ['Un', 'Deux']);
  });

  chatTest('messages sent while the connection was cut are caught up', (
    tester,
  ) async {
    await open();
    // Sent while cut: never sent live.
    messages.messages.add(
      Message(
        id: 'missed',
        conversationId: conversation,
        senderId: 'noe',
        sentAt: DateTime.now(),
        body: 'Tu es là ?',
      ),
    );

    messages
      ..cutLiveConnection()
      ..reconnect();
    await tester.pump();

    expect(bodies(), ['Tu es là ?']);
  });

  chatTest('a reported message leaves the conversation', (tester) async {
    final rude = messages.receive('noe', 'Message méchant');
    messages.receive('noe', 'Salut !');
    await open();

    await container.read(provider().notifier).hide(rude.id);

    expect(bodies(), ['Salut !']);
  });

  chatTest('a reported message stays hidden when the conversation reloads', (
    tester,
  ) async {
    final rude = messages.receive('noe', 'Message méchant');
    messages.receive('noe', 'Salut !');
    await open();
    await container.read(provider().notifier).hide(rude.id);

    // A page loaded again still has it, as a load sent before the report
    // reached the server would: the fake repository never filters it out.
    messages
      ..cutLiveConnection()
      ..reconnect();
    await tester.pump();

    expect(bodies(), ['Salut !']);
  });

  chatTest('a reported message stays hidden when it changes live', (
    tester,
  ) async {
    final rude = messages.receive('noe', 'Message méchant');
    await open();
    await container.read(provider().notifier).hide(rude.id);

    messages
      ..receive('noe', 'Salut !')
      // Its author deletes it afterwards: the change comes live.
      ..deleteAsSender(rude.id);
    await tester.pump();

    expect(bodies(), ['Salut !']);
  });

  chatTest('a message sent shows at once', (tester) async {
    await open();

    final failure = await container
        .read(provider().notifier)
        .send('  À ce soir !  ');
    await tester.pump();

    expect(failure, isNull);
    expect(bodies(), ['À ce soir !']);
  });

  chatTest('a message that cannot be sent says why, and is not shown', (
    tester,
  ) async {
    await open();
    messages.friends.clear();

    final failure = await container.read(provider().notifier).send('Salut');

    expect(failure, isA<PermissionDeniedFailure>());
    expect(bodies(), isEmpty);
  });

  chatTest('a message deleted shows as deleted', (tester) async {
    await open();
    await container.read(provider().notifier).send('Oups');
    await tester.pump();
    final sent = container.read(provider()).value!.messages.single;

    final failure = await container.read(provider().notifier).delete(sent);
    await tester.pump();

    expect(failure, isNull);
    expect(container.read(provider()).value!.messages.single.isDeleted, isTrue);
  });

  chatTest('the conversation is marked as read once messages stop', (
    tester,
  ) async {
    messages.receive('noe', 'Un');
    await open();
    expect(messages.readAt[conversation], isNull);

    await tester.pump(BusinessRules.markAsReadDelay);

    expect(messages.readAt[conversation], isNotNull);
  });
}
