import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/errors/failure_mapper.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/core/models/map_area.dart';
import 'package:evasion/core/supabase/supabase_client_provider.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/event_draft.dart';
import 'package:evasion/features/groups/domain/events_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_events_repository.g.dart';

@Riverpod(keepAlive: true)
EventsRepository eventsRepository(Ref ref) =>
    SupabaseEventsRepository(ref.watch(supabaseClientProvider));

/// Goes through the SQL functions of the events, which check every rule and
/// never show the exact place to anyone but accepted members.
class SupabaseEventsRepository implements EventsRepository {
  SupabaseEventsRepository(this._client, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SupabaseClient _client;
  final DateTime Function() _now;

  @override
  Future<String> createEvent(
    EventDraft draft, {
    required GeoPoint devicePosition,
  }) => guard(() async {
    if (draft.problemsAt(_now(), devicePosition: devicePosition).isNotEmpty) {
      throw const InvalidInputFailure();
    }
    return _client.rpc<String>(
      'create_event',
      params: _params(draft, devicePosition),
    );
  });

  @override
  Future<void> updateEvent(
    String eventId,
    EventDraft draft, {
    required GeoPoint devicePosition,
    required DateTime currentStart,
  }) => guard(() async {
    final problems = draft.problemsAt(
      _now(),
      devicePosition: devicePosition,
      keptStart: currentStart,
    );
    if (problems.isNotEmpty) throw const InvalidInputFailure();
    await _client.rpc<void>(
      'update_event',
      params: {'event_id': eventId, ..._params(draft, devicePosition)},
    );
  });

  @override
  Future<void> cancelEvent(String eventId) => guard(
    () => _client.rpc<void>('cancel_event', params: {'event_id': eventId}),
  );

  @override
  Future<List<Event>> fetchEventsInArea(GeoBounds area) => guard(() async {
    if (!isValidMapArea(area)) throw const InvalidInputFailure();
    final (:southWest, :northEast) = area;
    final rows = await _client.rpc<List<dynamic>>(
      'events_in_area',
      params: {
        'min_latitude': southWest.latitude,
        'min_longitude': southWest.longitude,
        'max_latitude': northEast.latitude,
        'max_longitude': northEast.longitude,
      },
    );
    // Already sorted by the server, the soonest first.
    return [
      for (final row in rows.cast<Map<String, dynamic>>()) ?eventFromRow(row),
    ];
  });

  @override
  Future<Event> fetchEvent(String eventId) => guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'event_details',
      params: {'event_id': eventId},
    );
    // No row when the user cannot see it, whatever the reason.
    final event = rows.isEmpty
        ? null
        : eventFromRow(rows.first as Map<String, dynamic>);
    if (event == null) throw const NotFoundFailure();
    return event;
  });

  @override
  Future<MembershipStatus> joinEvent(String eventId) => guard(() async {
    final status = await _client.rpc<String>(
      'join_event',
      params: {'event_id': eventId},
    );
    return MembershipStatus.values.byName(status);
  });

  @override
  Future<void> leaveEvent(String eventId) => guard(
    () => _client.rpc<void>('leave_event', params: {'event_id': eventId}),
  );

  @override
  Future<void> acceptRequest(String eventId, String userId) =>
      _decide('accept_request', eventId, userId);

  @override
  Future<void> refuseRequest(String eventId, String userId) =>
      _decide('refuse_request', eventId, userId);

  @override
  Future<void> removeMember(String eventId, String userId) =>
      _decide('remove_member', eventId, userId);

  @override
  Future<List<EventMember>> fetchMembers(String eventId) => guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'event_members',
      params: {'event_id': eventId},
    );
    // Already sorted by the server.
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        ?eventMemberFromRow(row),
    ];
  });

  /// An organizer's decision about [userId] in [eventId].
  Future<void> _decide(String function, String eventId, String userId) => guard(
    () => _client.rpc<void>(
      function,
      params: {'event_id': eventId, 'user_id': userId},
    ),
  );

  Map<String, Object?> _params(EventDraft draft, GeoPoint devicePosition) => {
    'title': draft.trimmedTitle,
    'description': draft.trimmedDescription,
    'category': draft.category.name,
    'join_mode': draft.joinMode.sqlName,
    'max_participants': draft.maxParticipants,
    'latitude': draft.place.latitude,
    'longitude': draft.place.longitude,
    'device_latitude': devicePosition.latitude,
    'device_longitude': devicePosition.longitude,
    'starts_at': draft.startsAt.toUtc().toIso8601String(),
    'ends_at': draft.endsAt?.toUtc().toIso8601String(),
  };
}
