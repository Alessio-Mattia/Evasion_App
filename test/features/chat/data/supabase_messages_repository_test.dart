import 'dart:convert';
import 'dart:io';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A request received by the stand-in server.
typedef Received = ({String method, Uri uri, Object? body});

/// An answer of the stand-in server: an HTTP status and a JSON body.
typedef Answer = ({int status, Object? body});

/// Checks the requests sent to Supabase, through a small local HTTP server
/// that stands in for it and answers with [answer]. Realtime is checked
/// against the local Supabase instead: it needs a real server.
void main() {
  late HttpServer server;
  late SupabaseMessagesRepository repository;
  late List<Received> requests;
  late Answer Function(Received request) answer;

  setUp(() async {
    requests = [];
    answer = (_) => (status: 200, body: <Object>[]);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final bytes = [for (final chunk in await request.toList()) ...chunk];
      final received = (
        method: request.method,
        uri: request.uri,
        body: bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes)),
      );
      requests.add(received);
      final (:status, :body) = answer(received);
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    });
    repository = SupabaseMessagesRepository(
      SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
    );
  });

  tearDown(() => server.close(force: true));

  group('openConversation', () {
    test('sends the friend and returns the conversation', () async {
      answer = (_) => (status: 200, body: 'conversation-1');

      final id = await repository.openConversation('user-2');

      expect(id, 'conversation-1');
      expect(
        requests.single.uri.path,
        '/rest/v1/rpc/open_private_conversation',
      );
      expect(requests.single.body, {'friend_id': 'user-2'});
    });

    test('only with a friend', () async {
      answer = (_) => (
        status: 403,
        body: {'code': '42501', 'message': 'only a friend can be written to'},
      );

      await expectLater(
        repository.openConversation('user-3'),
        throwsA(isA<PermissionDeniedFailure>()),
      );
    });
  });

  group('sendMessage', () {
    test('sends the trimmed text and returns the message', () async {
      answer = (_) => (status: 200, body: 'message-1');

      final id = await repository.sendMessage('conversation-1', '  Salut !\n');

      expect(id, 'message-1');
      expect(requests.single.uri.path, '/rest/v1/rpc/send_message');
      expect(requests.single.body, {
        'conversation_id': 'conversation-1',
        'body': 'Salut !',
      });
    });

    test('refuses an empty or too long text without the server', () async {
      for (final body in ['   ', 'a' * (BusinessRules.messageMaxLength + 1)]) {
        await expectLater(
          repository.sendMessage('conversation-1', body),
          throwsA(isA<InvalidInputFailure>()),
        );
      }

      expect(requests, isEmpty);
    });

    test('refused once no longer friends', () async {
      answer = (_) => (
        status: 403,
        body: {
          'code': '42501',
          'message': 'the user cannot write in this conversation',
        },
      );

      await expectLater(
        repository.sendMessage('conversation-1', 'Salut'),
        throwsA(isA<PermissionDeniedFailure>()),
      );
    });
  });

  test('deleteMessage sends the message', () async {
    answer = (_) => (status: 204, body: null);

    await repository.deleteMessage('message-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/delete_message');
    expect(requests.single.body, {'message_id': 'message-1'});
  });

  test('markAsRead sends the conversation', () async {
    answer = (_) => (status: 204, body: null);

    await repository.markAsRead('conversation-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/mark_conversation_read');
    expect(requests.single.body, {'conversation_id': 'conversation-1'});
  });

  test('fetchConversations reads my_conversations', () async {
    answer = (_) => (
      status: 200,
      body: [
        {
          'conversation_id': 'conversation-1',
          'user_id': 'user-2',
          'display_name': 'Noé',
          'avatar_path': null,
          'can_write': true,
          'last_message_body': null,
          'last_message_is_mine': null,
          'last_message_at': '2026-11-30T14:00:00+00:00',
          'unread_count': 0,
        },
        // A row this version cannot show is left out.
        {'conversation_id': 'conversation-2'},
      ],
    );

    final conversations = await repository.fetchConversations();

    expect(requests.single.uri.path, '/rest/v1/rpc/my_conversations');
    expect(
      conversations.single.party,
      const ConversationParty.friend(friendId: 'user-2', displayName: 'Noé'),
    );
  });

  group('fetchMessages', () {
    final row = {
      'id': 'message-1',
      'conversation_id': 'conversation-1',
      'sender_id': 'user-2',
      'body': 'Salut !',
      'created_at': '2026-11-30T14:00:00+00:00',
      'deleted_at': null,
    };

    test('reads the latest page of the conversation', () async {
      answer = (_) => (status: 200, body: [row]);

      final messages = await repository.fetchMessages('conversation-1');

      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/rest/v1/messages');
      expect(request.uri.queryParameters, {
        'select': 'id,conversation_id,sender_id,body,created_at,deleted_at',
        'conversation_id': 'eq.conversation-1',
        'order': 'created_at.desc.nullslast',
        'limit': '${BusinessRules.messagesPageSize}',
      });
      expect(messages.single.body, 'Salut !');
    });

    test('reads the page before a message', () async {
      final before = DateTime.utc(2026, 11, 30, 14, 0, 0, 0, 1);

      await repository.fetchMessages('conversation-1', before: before);

      expect(
        requests.single.uri.queryParameters['created_at'],
        'lt.2026-11-30T14:00:00.000001Z',
      );
    });
  });
}
