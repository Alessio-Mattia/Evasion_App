import 'dart:convert';
import 'dart:io';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/groups/data/supabase_events_repository.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/event_draft.dart';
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
  late SupabaseEventsRepository repository;
  late List<Received> requests;
  late Answer Function(Received request) answer;

  final now = DateTime.utc(2026, 11, 30, 12);
  const epfl = (latitude: 46.5191, longitude: 6.5668);
  final draft = EventDraft(
    title: '  Foot  ',
    description: 'Prends à boire',
    category: EventCategory.outdoors,
    joinMode: JoinMode.onRequest,
    maxParticipants: 8,
    place: (latitude: 46.52, longitude: 6.57),
    startsAt: DateTime.utc(2026, 12, 5, 17),
    endsAt: DateTime.utc(2026, 12, 5, 20),
  );
  final row = {
    'id': 'event-1',
    'title': 'Foot',
    'category': 'outdoors',
    'join_mode': 'on_request',
    'max_participants': 8,
    'participant_count': 1,
    'latitude': 46.52,
    'longitude': 6.57,
    'is_exact_place': true,
    'starts_at': '2026-12-05T17:00:00+00:00',
    'ends_at': '2026-12-05T20:00:00+00:00',
    'visible_until': '2026-12-05T20:00:00+00:00',
    'organizer_id': 'user-1',
    'organizer_name': 'Sirio',
    'organizer_avatar_path': null,
    'my_role': 'organizer',
    'my_status': 'accepted',
  };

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
    repository = SupabaseEventsRepository(
      SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
      now: () => now,
    );
  });

  tearDown(() => server.close(force: true));

  final sentFields = {
    'title': 'Foot',
    'description': 'Prends à boire',
    'category': 'outdoors',
    'join_mode': 'on_request',
    'max_participants': 8,
    'latitude': 46.52,
    'longitude': 6.57,
    'device_latitude': 46.5191,
    'device_longitude': 6.5668,
    'starts_at': '2026-12-05T17:00:00.000Z',
    'ends_at': '2026-12-05T20:00:00.000Z',
  };

  group('createEvent', () {
    test('sends every field, trimmed, and returns the event', () async {
      answer = (_) => (status: 200, body: 'event-1');

      final id = await repository.createEvent(draft, devicePosition: epfl);

      expect(id, 'event-1');
      expect(requests.single.uri.path, '/rest/v1/rpc/create_event');
      expect(requests.single.body, sentFields);
    });

    test('refuses a draft with problems without the server', () async {
      final tooFar = EventDraft(
        title: 'Foot',
        category: EventCategory.sport,
        place: epfl,
        startsAt: now.add(const Duration(days: 31)),
      );

      await expectLater(
        repository.createEvent(tooFar, devicePosition: epfl),
        throwsA(isA<InvalidInputFailure>()),
      );
      expect(requests, isEmpty);
    });

    test('says when the user organizes too many events', () async {
      answer = (_) => (
        status: 400,
        body: {'code': '54000', 'message': 'too many upcoming events'},
      );

      await expectLater(
        repository.createEvent(draft, devicePosition: epfl),
        throwsA(isA<LimitReachedFailure>()),
      );
    });
  });

  group('updateEvent', () {
    test('sends the event and every field', () async {
      await repository.updateEvent(
        'event-1',
        draft,
        devicePosition: epfl,
        currentStart: draft.startsAt,
      );

      expect(requests.single.uri.path, '/rest/v1/rpc/update_event');
      expect(requests.single.body, {'event_id': 'event-1', ...sentFields});
    });

    test('an event that has started keeps its start', () async {
      final started = EventDraft(
        title: 'Foot',
        category: EventCategory.sport,
        place: epfl,
        startsAt: now.subtract(const Duration(hours: 1)),
      );

      await repository.updateEvent(
        'event-1',
        started,
        devicePosition: epfl,
        currentStart: started.startsAt,
      );

      expect(requests, hasLength(1));
    });

    test('only the organizer changes an event', () async {
      answer = (_) => (
        status: 404,
        body: {'code': 'P0002', 'message': 'no such event of the user'},
      );

      await expectLater(
        repository.updateEvent(
          'event-1',
          draft,
          devicePosition: epfl,
          currentStart: draft.startsAt,
        ),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });

  test('cancelEvent sends the event', () async {
    await repository.cancelEvent('event-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/cancel_event');
    expect(requests.single.body, {'event_id': 'event-1'});
  });

  group('fetchEventsInArea', () {
    test('sends the corners and reads the events', () async {
      answer = (_) => (
        status: 200,
        body: [
          row,
          // A row this version cannot show is left out.
          {'id': 'event-2'},
        ],
      );

      final events = await repository.fetchEventsInArea((
        southWest: (latitude: 46.50, longitude: 6.55),
        northEast: (latitude: 46.54, longitude: 6.59),
      ));

      expect(requests.single.uri.path, '/rest/v1/rpc/events_in_area');
      expect(requests.single.body, {
        'min_latitude': 46.50,
        'min_longitude': 6.55,
        'max_latitude': 46.54,
        'max_longitude': 6.59,
      });
      expect(events.single.title, 'Foot');
    });

    test('refuses an area too large without the server', () async {
      await expectLater(
        repository.fetchEventsInArea((
          southWest: (latitude: 46, longitude: 6),
          northEast: (latitude: 47, longitude: 7),
        )),
        throwsA(isA<InvalidInputFailure>()),
      );
      expect(requests, isEmpty);
    });
  });

  group('joinEvent', () {
    test('sends the event and reads where the user stands', () async {
      answer = (_) => (status: 200, body: 'pending');

      final status = await repository.joinEvent('event-1');

      expect(status, MembershipStatus.pending);
      expect(requests.single.uri.path, '/rest/v1/rpc/join_event');
      expect(requests.single.body, {'event_id': 'event-1'});
    });

    test('says when the event is full', () async {
      answer = (_) => (
        status: 400,
        body: {'code': '54000', 'message': 'the event is full'},
      );

      await expectLater(
        repository.joinEvent('event-1'),
        throwsA(isA<LimitReachedFailure>()),
      );
    });
  });

  test('leaveEvent sends the event', () async {
    await repository.leaveEvent('event-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/leave_event');
    expect(requests.single.body, {'event_id': 'event-1'});
  });

  test('the organizer decides about a person', () async {
    await repository.acceptRequest('event-1', 'user-3');
    await repository.refuseRequest('event-1', 'user-4');
    await repository.removeMember('event-1', 'user-5');

    expect(requests.map((request) => request.uri.path), [
      '/rest/v1/rpc/accept_request',
      '/rest/v1/rpc/refuse_request',
      '/rest/v1/rpc/remove_member',
    ]);
    expect(requests.map((request) => request.body), [
      {'event_id': 'event-1', 'user_id': 'user-3'},
      {'event_id': 'event-1', 'user_id': 'user-4'},
      {'event_id': 'event-1', 'user_id': 'user-5'},
    ]);
  });

  test('fetchMembers reads event_members', () async {
    answer = (_) => (
      status: 200,
      body: [
        {
          'user_id': 'user-1',
          'display_name': 'Sirio',
          'avatar_path': null,
          'role': 'organizer',
          'status': 'accepted',
          'joined_at': '2026-11-30T12:00:00+00:00',
        },
      ],
    );

    final members = await repository.fetchMembers('event-1');

    expect(requests.single.uri.path, '/rest/v1/rpc/event_members');
    expect(requests.single.body, {'event_id': 'event-1'});
    expect(members.single.role, GroupRole.organizer);
  });

  group('fetchEvent', () {
    test('reads the details', () async {
      answer = (_) => (status: 200, body: [row]);

      final event = await repository.fetchEvent('event-1');

      expect(requests.single.uri.path, '/rest/v1/rpc/event_details');
      expect(requests.single.body, {'event_id': 'event-1'});
      expect(event.isOrganizer, isTrue);
    });

    test('an event the user cannot see is not found', () async {
      answer = (_) => (status: 200, body: <Object>[]);

      await expectLater(
        repository.fetchEvent('event-1'),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });
}
