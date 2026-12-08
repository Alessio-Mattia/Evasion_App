import 'dart:convert';
import 'dart:io';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/notifications/data/supabase_push_tokens_repository.dart';
import 'package:evasion/features/notifications/domain/push_tokens_repository.dart';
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
  late SupabasePushTokensRepository repository;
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
    repository = SupabasePushTokensRepository(
      SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
    );
  });

  tearDown(() => server.close(force: true));

  test('registers the device through register_push_token', () async {
    await repository.register('fcm-token', PushPlatform.ios);

    expect(requests.single.uri.path, '/rest/v1/rpc/register_push_token');
    expect(requests.single.body, {'token': 'fcm-token', 'platform': 'ios'});
  });

  test('unregisters it through unregister_push_token', () async {
    await repository.unregister('fcm-token');

    expect(requests.single.uri.path, '/rest/v1/rpc/unregister_push_token');
    expect(requests.single.body, {'token': 'fcm-token'});
  });

  test('says when the token is refused', () async {
    answer = (_) => (
      status: 400,
      body: {'code': '23514', 'message': 'push_tokens_token_check'},
    );

    await expectLater(
      repository.register('', PushPlatform.android),
      throwsA(isA<InvalidInputFailure>()),
    );
  });
}
