import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/core/models/map_area.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/event_draft.dart';
import 'package:evasion/features/groups/domain/events_repository.dart';

/// An event of someone else, for tests of controllers and screens.
Event testEvent({
  String id = 'event-1',
  String title = 'Foot au bord du lac',
  DateTime? startsAt,
  int participantCount = 3,
  int? maxParticipants = 10,
  GeoPoint place = (latitude: 46.5191, longitude: 6.5668),
}) {
  final start = startsAt ?? DateTime.utc(2026, 12, 5, 17);
  return Event(
    id: id,
    title: title,
    category: EventCategory.sport,
    joinMode: JoinMode.open,
    participantCount: participantCount,
    maxParticipants: maxParticipants,
    place: place,
    isExactPlace: false,
    startsAt: start,
    visibleUntil: start.add(const Duration(hours: 3)),
    organizerId: 'organizer-$id',
    organizerName: 'Léa',
  );
}

/// In-memory events, for tests of controllers and screens. Like the server,
/// it checks the draft, the quota of upcoming events and who organizes, and
/// leaves events over off the map. The signed-in user is [me].
class FakeEventsRepository implements EventsRepository {
  FakeEventsRepository({this.me = 'user-1', DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final String me;
  final DateTime Function() _now;

  /// Every event, by id: those of others, and those the user created.
  final Map<String, Event> events = {};

  /// Set to make the next calls fail.
  AppFailure? failure;

  var _ids = 0;

  @override
  Future<String> createEvent(
    EventDraft draft, {
    required GeoPoint devicePosition,
  }) async {
    _throwIfFailing();
    if (draft.problemsAt(_now(), devicePosition: devicePosition).isNotEmpty) {
      throw const InvalidInputFailure();
    }
    final upcoming = events.values.where(
      (event) => event.isOrganizer && event.visibleUntil.isAfter(_now()),
    );
    if (upcoming.length >= BusinessRules.upcomingEventsMax) {
      throw const LimitReachedFailure();
    }
    final id = 'created-${++_ids}';
    events[id] = _fromDraft(id, draft, participantCount: 1);
    return id;
  }

  @override
  Future<void> updateEvent(
    String eventId,
    EventDraft draft, {
    required GeoPoint devicePosition,
    required DateTime currentStart,
  }) async {
    _throwIfFailing();
    final event = events[eventId];
    if (event == null || !event.isOrganizer) throw const NotFoundFailure();
    final problems = draft.problemsAt(
      _now(),
      devicePosition: devicePosition,
      keptStart: currentStart,
    );
    final max = draft.maxParticipants;
    if (problems.isNotEmpty || (max != null && max < event.participantCount)) {
      throw const InvalidInputFailure();
    }
    events[eventId] = _fromDraft(
      eventId,
      draft,
      participantCount: event.participantCount,
    );
  }

  @override
  Future<void> cancelEvent(String eventId) async {
    _throwIfFailing();
    final event = events[eventId];
    if (event == null || !event.isOrganizer) throw const NotFoundFailure();
    events.remove(eventId);
  }

  @override
  Future<List<Event>> fetchEventsInArea(GeoBounds area) async {
    _throwIfFailing();
    if (!isValidMapArea(area)) throw const InvalidInputFailure();
    final (:southWest, :northEast) = area;
    bool inArea(GeoPoint place) =>
        place.latitude >= southWest.latitude &&
        place.latitude <= northEast.latitude &&
        place.longitude >= southWest.longitude &&
        place.longitude <= northEast.longitude;
    return [
      for (final event in events.values)
        if (event.visibleUntil.isAfter(_now()) && inArea(event.place)) event,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<Event> fetchEvent(String eventId) async {
    _throwIfFailing();
    return events[eventId] ?? (throw const NotFoundFailure());
  }

  Event _fromDraft(
    String id,
    EventDraft draft, {
    required int participantCount,
  }) {
    final start = draft.startsAt;
    final midnight = DateTime(start.year, start.month, start.day + 1);
    return Event(
      id: id,
      title: draft.trimmedTitle,
      description: draft.trimmedDescription,
      category: draft.category,
      joinMode: draft.joinMode,
      participantCount: participantCount,
      maxParticipants: draft.maxParticipants,
      place: draft.place,
      isExactPlace: true,
      startsAt: start,
      endsAt: draft.endsAt,
      visibleUntil: draft.endsAt ?? midnight,
      organizerId: me,
      organizerName: 'Moi',
      myRole: GroupRole.organizer,
      myStatus: MembershipStatus.accepted,
    );
  }

  void _throwIfFailing() {
    if (failure case final failure?) throw failure;
  }
}
