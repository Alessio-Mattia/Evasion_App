import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/chat/domain/message.dart';
import 'package:evasion/features/chat/domain/messages_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> row({Object? body = 'Salut !', Object? deletedAt}) => {
    'id': 'message-1',
    'conversation_id': 'conversation-1',
    'sender_id': 'user-2',
    'body': body,
    'created_at': '2026-11-30T14:00:00.123456+00:00',
    'deleted_at': deletedAt,
  };

  group('messageFromRow', () {
    test('reads a message', () {
      final message = messageFromRow(row())!;

      expect(message.id, 'message-1');
      expect(message.conversationId, 'conversation-1');
      expect(message.senderId, 'user-2');
      expect(message.body, 'Salut !');
      expect(message.isDeleted, isFalse);
      expect(message.sentAt, DateTime.utc(2026, 11, 30, 14, 0, 0, 123, 456));
    });

    test('reads a deleted message, without its text', () {
      final message = messageFromRow(
        row(body: null, deletedAt: '2026-11-30T14:05:00+00:00'),
      )!;

      expect(message.isDeleted, isTrue);
      expect(message.body, isNull);
    });

    test('reads the time format of Realtime too', () {
      final message = messageFromRow({
        ...row(),
        'created_at': '2026-11-30 14:00:00.123456+00',
      })!;

      expect(message.sentAt, DateTime.utc(2026, 11, 30, 14, 0, 0, 123, 456));
    });

    test('leaves out a row it cannot read', () {
      expect(messageFromRow({...row(), 'sender_id': null}), isNull);
      expect(messageFromRow({...row(), 'created_at': 'hier'}), isNull);
      // A Realtime update without its row, for example.
      expect(messageFromRow({'id': 'message-1'}), isNull);
    });
  });

  group('isValidMessageBody', () {
    const max = BusinessRules.messageMaxLength;

    test('needs some text once trimmed', () {
      expect(isValidMessageBody('Salut'), isTrue);
      expect(isValidMessageBody(''), isFalse);
      expect(isValidMessageBody('  \n '), isFalse);
    });

    test('counts code points up to the limit, spaces around excluded', () {
      expect(isValidMessageBody('a' * max), isTrue);
      expect(isValidMessageBody('  ${'a' * max}  '), isTrue);
      expect(isValidMessageBody('a' * (max + 1)), isFalse);
      // An emoji is one code point, though two UTF-16 units.
      expect(isValidMessageBody('😀' * max), isTrue);
      expect(isValidMessageBody('😀' * (max + 1)), isFalse);
    });
  });
}
