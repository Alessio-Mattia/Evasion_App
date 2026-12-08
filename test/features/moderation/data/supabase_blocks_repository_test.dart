import 'dart:convert';
import 'dart:io';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/data/supabase_blocks_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A request received by the stand-in server.
typedef Received = ({String method, Uri uri, Object? body});

/// An answer of the stand-in server: an HTTP status and a JSON body.
typedef Answer = ({int status, Object? body});

/// Checks the requests sent to Supabase, through a small local HTTP server
/// that stands in for it and answers with [answer].
void main() {
  late HttpServer server;
  late SupabaseBlocksRepository repository;
  late List<Received> requests;
  late Answer Function(Received request) answer;

  setUp(() async {
    requests = [];
    // 200 rather than 204: a 204 must have no body, and this server always
    // writes one.
    answer = (_) => (status: 200, body: null);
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
    repository = SupabaseBlocksRepository(
      SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
    );
  });

  tearDown(() => server.close(force: true));

  test('blocks through block_user', () async {
    await repository.block('user-2');

    expect(requests.single.uri.path, '/rest/v1/rpc/block_user');
    expect(requests.single.body, {'user_id': 'user-2'});
  });

  test('unblocks through unblock_user', () async {
    await repository.unblock('user-2');

    expect(requests.single.uri.path, '/rest/v1/rpc/unblock_user');
    expect(requests.single.body, {'user_id': 'user-2'});
  });

  test('says the user cannot block themselves', () async {
    answer = (_) => (
      status: 400,
      body: {'code': '23514', 'message': 'a user cannot block themselves'},
    );

    await expectLater(
      repository.block('me'),
      throwsA(isA<InvalidInputFailure>()),
    );
  });

  test('lists the people blocked, skipping rows it cannot read', () async {
    answer = (_) => (
      status: 200,
      body: [
        {
          'user_id': 'user-3',
          'display_name': null,
          'blocked_at': '2026-12-08T15:00:00+00:00',
        },
        {
          'user_id': 'user-2',
          'display_name': 'Noah',
          'blocked_at': '2026-12-08T14:00:00+00:00',
        },
        {'user_id': null, 'blocked_at': '2026-12-08T13:00:00+00:00'},
      ],
    );

    final blocked = await repository.fetchBlocked();

    expect(requests.single.uri.path, '/rest/v1/rpc/my_blocked_people');
    expect([for (final person in blocked) person.userId], ['user-3', 'user-2']);
    expect(blocked.last.displayName, 'Noah');
  });

  test('says when the user is no longer signed in', () async {
    answer = (_) =>
        (status: 401, body: {'code': '42501', 'message': 'not signed in'});

    await expectLater(
      repository.fetchBlocked(),
      throwsA(isA<PermissionDeniedFailure>()),
    );
  });
}
