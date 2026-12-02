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

  /// The other members of each event, by event id, the user left out: add
  /// some to act as people who joined, or asked to.
  final Map<String, List<EventMember>> members = {};

  /// Ids of the events the user was removed from, or refused: as on the
  /// server, joining them again fails as if they could not be seen.
  final Set<String> excludedFrom = {};

  /// Set to make the next calls fail.
  AppFailure? failure;

  /// The id of the chat of the event [eventId], given to its members.
  static String chatOf(String eventId) => 'conversation-$eventId';

  var _ids = 0;

  @override
  Future<MembershipStatus> joinEvent(String eventId) async {
    _throwIfFailing();
    final event = events[eventId];
    if (event == null ||
        !event.visibleUntil.isAfter(_now()) ||
        excludedFrom.contains(eventId)) {
      throw const NotFoundFailure();
    }
    final current = event.myStatus;
    if (current != null) return current;
    if (event.joinMode == JoinMode.onRequest) {
      events[eventId] = event.copyWith(
        myRole: GroupRole.member,
        myStatus: MembershipStatus.pending,
      );
      return MembershipStatus.pending;
    }
    if (event.isFull) throw const LimitReachedFailure();
    events[eventId] = event.copyWith(
      myRole: GroupRole.member,
      myStatus: MembershipStatus.accepted,
      isExactPlace: true,
      participantCount: event.participantCount + 1,
      conversationId: chatOf(eventId),
    );
    return MembershipStatus.accepted;
  }

  @override
  Future<void> leaveEvent(String eventId) async {
    _throwIfFailing();
    final event = events[eventId];
    if (event == null || event.myStatus == null) return;
    final others = members[eventId] ?? [];
    final next = others.where((m) => m.status == MembershipStatus.accepted);
    if (event.isOrganizer && next.isEmpty) {
      events.remove(eventId);
      return;
    }
    events[eventId] = event.copyWith(
      myRole: null,
      myStatus: null,
      isExactPlace: false,
      conversationId: null,
      participantCount: event.isMember
          ? event.participantCount - 1
          : event.participantCount,
    );
  }

  @override
  Future<void> acceptRequest(String eventId, String userId) async {
    final (event, others) = _organized(eventId);
    final index = others.indexWhere(
      (m) => m.userId == userId && m.status == MembershipStatus.pending,
    );
    if (index == -1) throw const NotFoundFailure();
    if (event.isFull) throw const LimitReachedFailure();
    others[index] = others[index].copyWith(
      status: MembershipStatus.accepted,
      joinedAt: _now(),
    );
    events[eventId] = event.copyWith(
      participantCount: event.participantCount + 1,
    );
  }

  @override
  Future<void> refuseRequest(String eventId, String userId) async {
    final (_, others) = _organized(eventId);
    final before = others.length;
    others.removeWhere(
      (m) => m.userId == userId && m.status == MembershipStatus.pending,
    );
    if (others.length == before) throw const NotFoundFailure();
  }

  @override
  Future<void> removeMember(String eventId, String userId) async {
    final (event, others) = _organized(eventId);
    final before = others.length;
    others.removeWhere(
      (m) => m.userId == userId && m.status == MembershipStatus.accepted,
    );
    if (others.length == before) throw const NotFoundFailure();
    events[eventId] = event.copyWith(
      participantCount: event.participantCount - 1,
    );
  }

  @override
  Future<List<EventMember>> fetchMembers(String eventId) async {
    _throwIfFailing();
    final event = events[eventId];
    if (event == null || !event.isMember) return [];
    return [
      for (final member in members[eventId] ?? <EventMember>[])
        if (event.isOrganizer || member.status == MembershipStatus.accepted)
          member,
    ];
  }

  /// The user's event [eventId] and its other members; fails like the
  /// server when the user does not organize it.
  (Event, List<EventMember>) _organized(String eventId) {
    _throwIfFailing();
    final event = events[eventId];
    if (event == null || !event.isOrganizer) throw const NotFoundFailure();
    return (event, members.putIfAbsent(eventId, () => []));
  }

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
      conversationId: chatOf(id),
    );
  }

  void _throwIfFailing() {
    if (failure case final failure?) throw failure;
  }
}
