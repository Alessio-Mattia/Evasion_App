import 'package:evasion/core/models/geo_point.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'event.freezed.dart';

/// What an event is about. Its name is the one in the database.
enum EventCategory {
  sport,
  study,
  party,
  culture,
  food,
  games,
  outdoors,
  other,
}

/// How people join an event.
enum JoinMode {
  /// At once, while there is room.
  open('open'),

  /// The organizer accepts or refuses each request.
  onRequest('on_request');

  const JoinMode(this.sqlName);

  /// Its name in the database (`group_join_mode`).
  final String sqlName;
}

/// The part someone plays in an event.
enum GroupRole { organizer, member }

/// Where someone's membership stands.
enum MembershipStatus {
  accepted,

  /// Waiting for the organizer of an event on request.
  pending,
}

/// A public event, as the signed-in user sees it.
@freezed
abstract class Event with _$Event {
  const factory Event({
    required String id,
    required String title,
    required EventCategory category,
    required JoinMode joinMode,

    /// Accepted members, organizer included. Shown as "6/8": a practical
    /// figure, not a measure of popularity.
    required int participantCount,

    /// The exact place for accepted members ([isExactPlace]), the centre of
    /// a fuzzy zone for everyone else: then show an area, never a pin.
    required GeoPoint place,
    required bool isExactPlace,
    required DateTime startsAt,

    /// Until when it is on the map: [endsAt], or midnight of the day it
    /// starts.
    required DateTime visibleUntil,
    required String organizerId,
    required String organizerName,

    /// Only in the details, never on the map.
    String? description,

    /// None: there is no limit.
    int? maxParticipants,

    /// None: the event has no set end.
    DateTime? endsAt,

    /// Path in the `avatars` bucket.
    String? organizerAvatarPath,

    /// The user's part in it, or null when they have not joined.
    GroupRole? myRole,
    MembershipStatus? myStatus,
  }) = _Event;

  const Event._();

  bool get isFull {
    final max = maxParticipants;
    return max != null && participantCount >= max;
  }

  bool get isOrganizer => myRole == GroupRole.organizer;

  /// Whether the user is an accepted member, organizer included.
  bool get isMember => myStatus == MembershipStatus.accepted;
}

/// Reads a row of `events_in_area` or `event_details`, or returns null for
/// one this version of the app cannot show. An unknown category reads as
/// [EventCategory.other].
Event? eventFromRow(Map<String, dynamic> row) {
  final id = row['id'];
  final title = row['title'];
  final organizerId = row['organizer_id'];
  final organizerName = row['organizer_name'];
  final latitude = row['latitude'];
  final longitude = row['longitude'];
  final startsAt = _date(row['starts_at']);
  final visibleUntil = _date(row['visible_until']);
  final joinMode = _byName(JoinMode.values, row['join_mode'], (mode) {
    return mode.sqlName;
  });
  if (id is! String ||
      title is! String ||
      organizerId is! String ||
      organizerName is! String ||
      latitude is! num ||
      longitude is! num ||
      startsAt == null ||
      visibleUntil == null ||
      joinMode == null) {
    return null;
  }
  return Event(
    id: id,
    title: title,
    category:
        _byName(EventCategory.values, row['category'], (c) => c.name) ??
        EventCategory.other,
    joinMode: joinMode,
    participantCount: row['participant_count'] as int? ?? 1,
    place: (latitude: latitude.toDouble(), longitude: longitude.toDouble()),
    isExactPlace: row['is_exact_place'] as bool? ?? false,
    startsAt: startsAt,
    visibleUntil: visibleUntil,
    organizerId: organizerId,
    organizerName: organizerName,
    description: row['description'] as String?,
    maxParticipants: row['max_participants'] as int?,
    endsAt: _date(row['ends_at']),
    organizerAvatarPath: row['organizer_avatar_path'] as String?,
    myRole: _byName(GroupRole.values, row['my_role'], (role) => role.name),
    myStatus: _byName(
      MembershipStatus.values,
      row['my_status'],
      (status) => status.name,
    ),
  );
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

T? _byName<T>(List<T> values, Object? name, String Function(T) nameOf) {
  for (final value in values) {
    if (nameOf(value) == name) return value;
  }
  return null;
}
