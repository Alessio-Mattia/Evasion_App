import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/domain/message_merge.dart';
import 'package:flutter_test/flutter_test.dart';

Message message(String id, int minute, {String? body = 'Salut'}) => Message(
  id: id,
  conversationId: 'c',
  senderId: 'noe',
  sentAt: DateTime.utc(2026, 12, 8, 10, minute),
  body: body,
);

void main() {
  test('messages come the oldest first, whatever their order', () {
    final merged = mergeMessages(
      [message('b', 2)],
      [message('c', 3), message('a', 1)],
    );

    expect(merged.map((m) => m.id), ['a', 'b', 'c']);
  });

  test('a message received twice shows once', () {
    final merged = mergeMessages([message('a', 1)], [message('a', 1)]);

    expect(merged, hasLength(1));
  });

  test('a deleted message replaces the one shown', () {
    final merged = mergeMessages(
      [message('a', 1), message('b', 2)],
      [message('a', 1, body: null)],
    );

    expect(merged.first.isDeleted, isTrue);
    expect(merged.map((m) => m.id), ['a', 'b']);
  });

  test('the server time of a message sent replaces the phone time', () {
    final merged = mergeMessages(
      [message('a', 1), message('mine', 9)],
      [message('mine', 0)],
    );

    expect(merged.map((m) => m.id), ['mine', 'a']);
  });

  test('messages sent at the same time keep the same order', () {
    final merged = mergeMessages([message('b', 1)], [message('a', 1)]);

    expect(merged.map((m) => m.id), ['a', 'b']);
  });
}
