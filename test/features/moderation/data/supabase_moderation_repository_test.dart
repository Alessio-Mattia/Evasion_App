import 'dart:convert';
import 'dart:io';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/data/supabase_moderation_repository.dart';
import 'package:evasion/features/moderation/domain/report.dart';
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
  late SupabaseModerationRepository repository;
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
    repository = SupabaseModerationRepository(
      SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
    );
  });

  tearDown(() => server.close(force: true));

  Future<void> reportPost({String? details}) => repository.report(
    target: ReportTarget.post,
    targetId: 'post-1',
    reason: ReportReason.fakeProfile,
    details: details,
  );

  test('sends what is reported, why, and the trimmed details', () async {
    await reportPost(details: '  Photo volée  ');

    expect(requests.single.uri.path, '/rest/v1/rpc/report_content');
    expect(requests.single.body, {
      'target_type': 'post',
      'target_id': 'post-1',
      'reason': 'fake_profile',
      'details': 'Photo volée',
    });
  });

  test('sends no details when there are none, or blank ones', () async {
    await reportPost();
    await reportPost(details: '   ');

    for (final request in requests) {
      expect((request.body! as Map).containsKey('details'), isFalse);
    }
  });

  test('refuses details too long without calling the server', () async {
    await expectLater(
      reportPost(details: 'a' * 501),
      throwsA(isA<InvalidInputFailure>()),
    );

    expect(requests, isEmpty);
  });

  test('says when the user cannot see it, or reports themselves', () async {
    answer = (_) =>
        (status: 404, body: {'code': 'P0002', 'message': 'nothing to report'});
    await expectLater(reportPost(), throwsA(isA<NotFoundFailure>()));

    answer = (_) => (
      status: 400,
      body: {'code': '23514', 'message': 'a user cannot report themselves'},
    );
    await expectLater(reportPost(), throwsA(isA<InvalidInputFailure>()));
  });

  test('says when the user reported too much today', () async {
    answer = (_) => (
      status: 400,
      body: {'code': '54000', 'message': 'too many reports today'},
    );

    await expectLater(reportPost(), throwsA(isA<LimitReachedFailure>()));
  });
}
