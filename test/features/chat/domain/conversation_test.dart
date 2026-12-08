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
    expect(
      conversation.party,
      const ConversationParty.friend(
        friendId: 'user-2',
        displayName: 'Noé',
        avatarPath: 'user-2/a.jpg',
      ),
    );
    expect(conversation.canWrite, isTrue);
    expect(conversation.unreadCount, 2);
    expect(conversation.lastActivityAt, DateTime.utc(2026, 11, 30, 14));
    expect(
      conversation.lastMessage,
      const LastMessage(isMine: false, body: 'À demain'),
    );
  });

  test('reads who wrote the last message of a group', () {
    final conversation = conversationFromRow({
      ...row(),
      'user_id': null,
      'display_name': null,
      'avatar_path': null,
      'kind': 'group',
      'group_id': 'group-1',
      'group_title': 'Révisions',
      'group_kind': 'private',
      'last_message_sender_id': 'user-3',
      'last_message_sender_name': 'Léa',
    })!;

    expect(
      conversation.lastMessage,
      const LastMessage(
        isMine: false,
        body: 'À demain',
        senderId: 'user-3',
        senderName: 'Léa',
      ),
    );
  });

  test('a sender no longer in the group has no name', () {
    final last = conversationFromRow({
      ...row(),
      'last_message_sender_id': 'user-3',
      'last_message_sender_name': null,
    })!.lastMessage!;

    expect(last.senderId, 'user-3');
    expect(last.senderName, isNull);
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

  test('reads the chat of an event', () {
    final conversation = conversationFromRow({
      ...row(),
      'kind': 'group',
      'user_id': null,
      'display_name': null,
      'avatar_path': null,
      'group_id': 'event-1',
      'group_title': 'Pique-nique',
    })!;

    expect(
      conversation.party,
      const ConversationParty.event(eventId: 'event-1', title: 'Pique-nique'),
    );
    expect(conversation.unreadCount, 2);
  });

  test('reads the chat of a private group', () {
    final conversation = conversationFromRow({
      ...row(),
      'kind': 'group',
      'user_id': null,
      'display_name': null,
      'avatar_path': null,
      'group_id': 'group-1',
      'group_title': 'Révisions',
      'group_kind': 'private',
    })!;

    expect(
      conversation.party,
      const ConversationParty.group(groupId: 'group-1', title: 'Révisions'),
    );
  });

  test('leaves out a kind of group it does not know', () {
    expect(
      conversationFromRow({
        ...row(),
        'kind': 'group',
        'group_id': 'group-1',
        'group_title': 'Révisions',
        'group_kind': 'club',
      }),
      isNull,
    );
  });

  test('reads a private conversation from a server without kinds', () {
    expect(conversationFromRow(row())!.party, isA<FriendParty>());
  });

  test('leaves out a row it cannot read', () {
    expect(conversationFromRow({...row(), 'display_name': null}), isNull);
    expect(conversationFromRow({...row(), 'last_message_at': null}), isNull);
    expect(
      conversationFromRow({...row(), 'kind': 'group', 'group_title': null}),
      isNull,
    );
    expect(conversationFromRow({...row(), 'kind': 'channel'}), isNull);
  });

  test('a conversation with a friend is listed once someone wrote', () {
    ConversationSummary summary(ConversationParty party, {LastMessage? last}) =>
        ConversationSummary(
          id: 'conversation-1',
          party: party,
          canWrite: true,
          lastActivityAt: DateTime.utc(2026, 12, 8),
          unreadCount: 0,
          lastMessage: last,
        );
    const friend = ConversationParty.friend(
      friendId: 'user-2',
      displayName: 'Noé',
    );

    expect(summary(friend).isListed, isFalse);
    expect(
      summary(
        friend,
        last: const LastMessage(isMine: true, body: 'Salut'),
      ).isListed,
      isTrue,
    );
    // A deleted message still counts: someone wrote.
    expect(
      summary(friend, last: const LastMessage(isMine: true)).isListed,
      isTrue,
    );
    expect(
      summary(const ConversationParty.event(eventId: 'e', title: 'Pique-nique'))
          .isListed,
      isTrue,
    );
    expect(
      summary(const ConversationParty.group(groupId: 'g', title: 'Coloc'))
          .isListed,
      isTrue,
    );
  });
}
