import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/presentation/conversation/chat_items.dart';
import 'package:flutter_test/flutter_test.dart';

Message message(String id, String sender, DateTime sentAt) => Message(
  id: id,
  conversationId: 'c',
  senderId: sender,
  sentAt: sentAt,
  body: id,
);

/// The items from the oldest, as they read on screen from the top.
List<String> describe(List<ChatItem> items) => [
  for (final item in items.reversed)
    switch (item) {
      ChatDay(:final day) => 'day ${day.day}',
      ChatMessage(:final message, :final showAuthor, :final showTime) =>
        '${message.id}${showAuthor ? ' +author' : ''}'
            '${showTime ? ' +time' : ''}',
      ChatFolded(:final id, :final count) => 'folded $id x$count',
    },
];

void main() {
  final monday = DateTime(2026, 12, 7, 18);

  test('each day starts with its date, the most recent at the bottom', () {
    final items = chatItems(
      [
        message('a', 'noe', monday),
        message('b', 'noe', monday.add(const Duration(days: 1))),
      ],
      me: 'me',
      showAuthors: false,
    );

    expect(items.first, isA<ChatMessage>());
    expect(describe(items), ['day 7', 'a +time', 'day 8', 'b +time']);
  });

  test('a run of one sender is timed once, at its end', () {
    final items = chatItems(
      [
        message('a', 'noe', monday),
        message('b', 'noe', monday.add(const Duration(minutes: 1))),
        message('c', 'me', monday.add(const Duration(minutes: 2))),
        message('d', 'noe', monday.add(const Duration(minutes: 3))),
        // Long after: a new run.
        message('e', 'noe', monday.add(const Duration(minutes: 30))),
      ],
      me: 'me',
      showAuthors: false,
    );

    expect(describe(items), [
      'day 7',
      'a',
      'b +time',
      'c +time',
      'd +time',
      'e +time',
    ]);
  });

  test('in a group, the others sign the first message of each run', () {
    final items = chatItems(
      [
        message('a', 'noe', monday),
        message('b', 'noe', monday.add(const Duration(minutes: 1))),
        message('c', 'me', monday.add(const Duration(minutes: 2))),
        message('d', 'lea', monday.add(const Duration(minutes: 3))),
        message('e', 'noe', monday.add(const Duration(minutes: 4))),
      ],
      me: 'me',
      showAuthors: true,
    );

    expect(describe(items), [
      'day 7',
      'a +author',
      'b +time',
      'c +time',
      'd +author +time',
      'e +author +time',
    ]);
  });

  test('a new day signs again, even for the same sender', () {
    final items = chatItems(
      [
        message('a', 'noe', DateTime(2026, 12, 7, 23, 58)),
        message('b', 'noe', DateTime(2026, 12, 8, 0, 1)),
      ],
      me: 'me',
      showAuthors: true,
    );

    expect(describe(items), [
      'day 7',
      'a +author +time',
      'day 8',
      'b +author +time',
    ]);
  });

  group('in a group, the messages of someone blocked', () {
    final at = monday;
    DateTime minutes(int count) => at.add(Duration(minutes: count));

    List<String> items(
      List<Message> messages, {
      Set<String> revealed = const {},
      bool showAuthors = true,
    }) => describe(
      chatItems(
        messages,
        me: 'me',
        showAuthors: showAuthors,
        blocked: {'noe'},
        revealed: revealed,
      ),
    );

    final messages = [
      message('a', 'lea', at),
      message('b', 'noe', minutes(1)),
      message('c', 'noe', minutes(2)),
      message('d', 'noe', minutes(30)),
      message('e', 'me', minutes(31)),
      message('f', 'noe', minutes(32)),
    ];

    test('fold, those that follow each other together', () {
      expect(items(messages), [
        'day 7',
        'a +author +time',
        'folded b x3',
        'e +time',
        'folded f x1',
      ]);
    });

    test('show once their fold is revealed, all of them', () {
      expect(items(messages, revealed: {'b'}), [
        'day 7',
        'a +author +time',
        'b +author',
        'c +time',
        'd +author +time',
        'e +time',
        'folded f x1',
      ]);
    });

    test('fold by day', () {
      expect(
        items([
          message('b', 'noe', at),
          message('c', 'noe', at.add(const Duration(days: 1))),
        ]),
        ['day 7', 'folded b x1', 'day 8', 'folded c x1'],
      );
    });

    test('never fold in a private conversation', () {
      expect(items([message('b', 'noe', at)], showAuthors: false), [
        'day 7',
        'b +time',
      ]);
    });
  });
}
