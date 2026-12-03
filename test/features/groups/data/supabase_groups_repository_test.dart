import 'dart:convert';
import 'dart:io';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/groups/domain/event.dart';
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
  late SupabaseGroupsRepository repository;
  late List<Received> requests;
  late Answer Function(Received request) answer;

  setUp(() async {
    requests = [];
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
    repository = SupabaseGroupsRepository(
      SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
    );
  });

  tearDown(() => server.close(force: true));

  Answer error(String code) => (status: 400, body: {'code': code});

  group('createGroup', () {
    test('sends the title, trimmed, and the friends', () async {
      answer = (_) => (status: 200, body: 'group-1');

      final id = await repository.createGroup('  Révisions ', ['user-2']);

      expect(id, 'group-1');
      expect(requests.single.uri.path, '/rest/v1/rpc/create_private_group');
      expect(requests.single.body, {
        'title': 'Révisions',
        'friend_ids': ['user-2'],
      });
    });

    test('refuses an empty title without the server', () async {
      await expectLater(
        repository.createGroup(' ', []),
        throwsA(isA<InvalidInputFailure>()),
      );
      expect(requests, isEmpty);
    });

    test('says when there are too many groups or members', () async {
      answer = (_) => error('54000');

      await expectLater(
        repository.createGroup('Révisions', []),
        throwsA(isA<LimitReachedFailure>()),
      );
    });

    test('says when someone is not a friend', () async {
      answer = (_) => error('42501');

      await expectLater(
        repository.createGroup('Révisions', ['user-9']),
        throwsA(isA<PermissionDeniedFailure>()),
      );
    });
  });

  test('inviteFriends sends the group and the friends', () async {
    await repository.inviteFriends('group-1', ['user-2', 'user-3']);

    expect(requests.single.uri.path, '/rest/v1/rpc/invite_to_group');
    expect(requests.single.body, {
      'group_id': 'group-1',
      'friend_ids': ['user-2', 'user-3'],
    });
  });

  group('respondToInvitation', () {
    test('sends the answer', () async {
      await repository.respondToInvitation('group-1', accept: false);

      expect(requests.single.uri.path, '/rest/v1/rpc/respond_to_invitation');
      expect(requests.single.body, {'group_id': 'group-1', 'accept': false});
    });

    test('says when there is no such invitation', () async {
      answer = (_) => error('P0002');

      await expectLater(
        repository.respondToInvitation('group-1', accept: true),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });

  group('renameGroup', () {
    test('sends the title, trimmed', () async {
      await repository.renameGroup('group-1', ' Partiels ');

      expect(requests.single.uri.path, '/rest/v1/rpc/rename_group');
      expect(requests.single.body, {
        'group_id': 'group-1',
        'title': 'Partiels',
      });
    });

    test('refuses a title too long without the server', () async {
      await expectLater(
        repository.renameGroup('group-1', 'a' * 61),
        throwsA(isA<InvalidInputFailure>()),
      );
      expect(requests, isEmpty);
    });
  });

  test('removeMember sends the group and the member', () async {
    await repository.removeMember('group-1', 'user-2');

    expect(requests.single.uri.path, '/rest/v1/rpc/remove_group_member');
    expect(requests.single.body, {'group_id': 'group-1', 'user_id': 'user-2'});
  });

  test('leaveGroup sends the group', () async {
    await repository.leaveGroup('group-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/leave_group');
    expect(requests.single.body, {'group_id': 'group-1'});
  });

  test('fetchGroups reads the groups, skipping what it cannot read', () async {
    answer = (_) => (
      status: 200,
      body: [
        {
          'id': 'group-1',
          'title': 'Révisions',
          'admin_id': 'user-2',
          'admin_name': 'Léa',
          'member_count': 3,
          'my_role': 'member',
          'my_status': 'pending',
          'since': '2026-12-03T12:00:00+00:00',
          'has_blocked_member': false,
          'conversation_id': null,
        },
        {'id': 'group-2'},
      ],
    );

    final groups = await repository.fetchGroups();

    expect(requests.single.uri.path, '/rest/v1/rpc/my_groups');
    expect(groups.single.id, 'group-1');
    expect(groups.single.isInvitation, isTrue);
  });

  test('fetchMembers reads the members of the group', () async {
    answer = (_) => (
      status: 200,
      body: [
        {
          'user_id': 'user-2',
          'display_name': 'Léa',
          'avatar_path': null,
          'role': 'organizer',
          'status': 'accepted',
          'joined_at': '2026-12-03T12:00:00+00:00',
        },
      ],
    );

    final members = await repository.fetchMembers('group-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/group_members');
    expect(requests.single.body, {'group_id': 'group-1'});
    expect(members.single.role, GroupRole.organizer);
  });
}
