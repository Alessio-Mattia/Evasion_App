import 'dart:async';

import 'package:evasion/features/chat/domain/chat_member.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_authors.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMember member(String id, String name) =>
    (userId: id, displayName: name, avatarPath: null);

Message from(String sender, {DateTime? sentAt}) => Message(
  id: '$sender-${sentAt?.microsecondsSinceEpoch ?? 0}',
  conversationId: 'c',
  senderId: sender,
  sentAt: sentAt ?? DateTime(2026, 12, 8, 10),
  body: 'Salut',
);

void main() {
  late List<ChatMember> members;
  late int loads;
  late int changes;
  Exception? failure;
  Completer<void>? pending;

  ChatAuthors authors() => ChatAuthors(
    me: 'me',
    load: () async {
      loads++;
      await pending?.future;
      if (failure case final failure?) throw failure;
      return [...members];
    },
    onChanged: () => changes++,
  );

  String? label(ChatAuthors authors, String id) =>
      switch (authors.labelOf(id)) {
        AuthorName(:final name) => name,
        FormerAuthor() => 'former',
        null => null,
      };

  setUp(() {
    members = [member('lea', 'Léa')];
    loads = 0;
    changes = 0;
    failure = null;
    pending = null;
  });

  test('loads the members once, and names them', () async {
    final chat = authors()..see([from('lea')]);
    await pumpEventQueue();
    chat.see([from('lea')]);
    await pumpEventQueue();

    expect(loads, 1);
    expect(label(chat, 'lea'), 'Léa');
    expect(changes, 1);
  });

  test(
    'someone who joined after the opening is named once they write',
    () async {
      final chat = authors()..see([from('lea')]);
      await pumpEventQueue();

      members.add(member('sam', 'Sam'));
      chat.see([from('lea'), from('sam')]);
      await pumpEventQueue();

      expect(loads, 2);
      expect(label(chat, 'sam'), 'Sam');
    },
  );

  test(
    'a real former participant is checked once, not at each message',
    () async {
      final chat = authors()..see([from('lea'), from('max')]);
      await pumpEventQueue();
      expect(label(chat, 'max'), 'former');

      chat
        ..see([from('lea'), from('max')])
        ..see([from('lea'), from('max')]);
      await pumpEventQueue();

      expect(loads, 1);
    },
  );

  test(
    'a failed load names nobody former, and the next unknown retries',
    () async {
      failure = Exception('offline');
      final chat = authors()..see([from('lea')]);
      await pumpEventQueue();

      expect(label(chat, 'lea'), isNull);
      chat.see([from('lea')]);
      await pumpEventQueue();
      // Not again for the same people.
      expect(loads, 1);

      failure = null;
      members.add(member('sam', 'Sam'));
      chat.see([from('lea'), from('sam')]);
      await pumpEventQueue();

      expect(loads, 2);
      expect(label(chat, 'lea'), 'Léa');
      expect(label(chat, 'sam'), 'Sam');
    },
  );

  test('someone writing during a load is looked for after it', () async {
    pending = Completer();
    final chat = authors()..see([from('lea')]);

    members.add(member('sam', 'Sam'));
    chat.see([from('lea'), from('sam')]);
    pending!.complete();
    pending = null;
    await pumpEventQueue();

    expect(label(chat, 'sam'), 'Sam');
  });

  test('a former participant who came back is named again', () async {
    final chat = authors()..see([from('max')]);
    await pumpEventQueue();
    expect(label(chat, 'max'), 'former');

    members.add(member('max', 'Max'));
    chat.see([
      from('max'),
      from('max', sentAt: DateTime.now().add(const Duration(seconds: 1))),
    ]);
    await pumpEventQueue();

    expect(label(chat, 'max'), 'Max');
  });
}
