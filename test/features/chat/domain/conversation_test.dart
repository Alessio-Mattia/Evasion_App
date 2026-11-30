import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> row({
    Object? body = 'À demain',
    Object? isMine = false,
  }) => {
    'conversation_id': 'conversation-1',
    'user_id': 'user-2',
    'display_name': 'Noé',
    'avatar_path': 'user-2/a.jpg',
    'can_write': true,
    'last_message_body': body,
    'last_message_is_mine': isMine,
    'last_message_at': '2026-11-30T14:00:00+00:00',
    'unread_count': 2,
  };

  test('reads a conversation with its last message', () {
    final conversation = conversationFromRow(row())!;

    expect(conversation.id, 'conversation-1');
    expect(conversation.friendId, 'user-2');
    expect(conversation.displayName, 'Noé');
    expect(conversation.avatarPath, 'user-2/a.jpg');
    expect(conversation.canWrite, isTrue);
    expect(conversation.unreadCount, 2);
    expect(conversation.lastActivityAt, DateTime.utc(2026, 11, 30, 14));
    expect(
      conversation.lastMessage,
      const LastMessage(isMine: false, body: 'À demain'),
    );
  });

  test('a last message deleted has no text', () {
    final last = conversationFromRow(row(body: null, isMine: true))!
        .lastMessage!;

    expect(last.isDeleted, isTrue);
    expect(last.isMine, isTrue);
  });

  test('a conversation nobody wrote in yet has no last message', () {
    final conversation = conversationFromRow(row(body: null, isMine: null))!;

    expect(conversation.lastMessage, isNull);
  });

  test('a former friend cannot be written to', () {
    final conversation = conversationFromRow({...row(), 'can_write': false})!;

    expect(conversation.canWrite, isFalse);
  });

  test('leaves out a row it cannot read', () {
    expect(conversationFromRow({...row(), 'display_name': null}), isNull);
    expect(conversationFromRow({...row(), 'last_message_at': null}), isNull);
  });
}
