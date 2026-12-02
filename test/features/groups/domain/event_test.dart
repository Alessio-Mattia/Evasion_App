import 'package:evasion/features/groups/domain/event.dart';
import 'package:flutter_test/flutter_test.dart';

/// A row of `event_details`, with [changes] applied.
Map<String, dynamic> row([Map<String, dynamic> changes = const {}]) => {
  'id': 'event-1',
  'title': 'Foot au bord du lac',
  'description': 'Prends à boire',
  'category': 'sport',
  'join_mode': 'on_request',
  'max_participants': 8,
  'participant_count': 6,
  'latitude': 46.5194,
  'longitude': 6.5672,
  'is_exact_place': false,
  'starts_at': '2026-12-05T17:00:00+00:00',
  'ends_at': null,
  'visible_until': '2026-12-05T23:00:00+00:00',
  'organizer_id': 'user-2',
  'organizer_name': 'Léa',
  'organizer_avatar_path': 'user-2/a.jpg',
  'my_role': null,
  'my_status': null,
  ...changes,
};

void main() {
  test('reads an event', () {
    final event = eventFromRow(row())!;

    expect(event.id, 'event-1');
    expect(event.title, 'Foot au bord du lac');
    expect(event.description, 'Prends à boire');
    expect(event.category, EventCategory.sport);
    expect(event.joinMode, JoinMode.onRequest);
    expect((event.participantCount, event.maxParticipants), (6, 8));
    expect(event.place, (latitude: 46.5194, longitude: 6.5672));
    expect(event.isExactPlace, isFalse);
    expect(event.startsAt, DateTime.utc(2026, 12, 5, 17));
    expect(event.endsAt, isNull);
    expect(event.visibleUntil, DateTime.utc(2026, 12, 5, 23));
    expect(event.organizerName, 'Léa');
    expect(event.organizerAvatarPath, 'user-2/a.jpg');
    expect(event.myRole, isNull);
    expect(event.isMember, isFalse);
    expect(event.isFull, isFalse);
  });

  test('reads the part of the user', () {
    final organizer = eventFromRow(
      row({'my_role': 'organizer', 'my_status': 'accepted'}),
    )!;
    expect(organizer.isOrganizer, isTrue);
    expect(organizer.isMember, isTrue);

    final waiting = eventFromRow(
      row({'my_role': 'member', 'my_status': 'pending'}),
    )!;
    expect(waiting.myStatus, MembershipStatus.pending);
    expect(waiting.isMember, isFalse);
  });

  test('is full at its maximum, never without one', () {
    expect(eventFromRow(row({'participant_count': 8}))!.isFull, isTrue);
    expect(eventFromRow(row({'max_participants': null}))!.isFull, isFalse);
  });

  test('a category it does not know reads as other', () {
    expect(
      eventFromRow(row({'category': 'karaoke'}))!.category,
      EventCategory.other,
    );
  });

  test('a map row has no description; whole coordinates are read', () {
    final event = eventFromRow(
      row({'description': null, 'latitude': 46, 'longitude': 6}),
    )!;

    expect(event.description, isNull);
    expect(event.place, (latitude: 46.0, longitude: 6.0));
  });

  test('warns when someone the user blocked takes part', () {
    expect(eventFromRow(row())!.hasBlockedParticipant, isFalse);
    expect(
      eventFromRow(row({'has_blocked_participant': true}))!
          .hasBlockedParticipant,
      isTrue,
    );
  });

  test('gives its members the chat of the event', () {
    expect(eventFromRow(row())!.conversationId, isNull);
    expect(
      eventFromRow(row({'conversation_id': 'conversation-1'}))!.conversationId,
      'conversation-1',
    );
  });

  group('eventMemberFromRow', () {
    Map<String, dynamic> member([Map<String, dynamic> changes = const {}]) => {
      'user_id': 'user-3',
      'display_name': 'Noé',
      'avatar_path': null,
      'role': 'member',
      'status': 'pending',
      'joined_at': '2026-11-30T12:00:00+00:00',
      ...changes,
    };

    test('reads a member', () {
      final read = eventMemberFromRow(member())!;

      expect(read.userId, 'user-3');
      expect(read.displayName, 'Noé');
      expect(read.role, GroupRole.member);
      expect(read.status, MembershipStatus.pending);
      expect(read.joinedAt, DateTime.utc(2026, 11, 30, 12));
    });

    test('leaves out a row it cannot read', () {
      expect(eventMemberFromRow(member({'role': 'admin'})), isNull);
      expect(eventMemberFromRow(member({'display_name': null})), isNull);
    });
  });

  test('leaves out a row it cannot read', () {
    expect(eventFromRow(row({'title': null})), isNull);
    expect(eventFromRow(row({'join_mode': 'invite_only'})), isNull);
    expect(eventFromRow(row({'starts_at': 'demain'})), isNull);
  });
}
