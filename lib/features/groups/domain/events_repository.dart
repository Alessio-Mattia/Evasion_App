import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/event_draft.dart';

/// Public events: creating, changing, cancelling, and finding them on the
/// map. Events of someone blocked either way, or suspended, never show.
/// Every method throws an `AppFailure` on error.
abstract interface class EventsRepository {
  /// Creates an event organized by the user, with the phone at
  /// [devicePosition], and returns its id.
  ///
  /// Fails with:
  /// - `InvalidInputFailure`, without calling the server, when the draft
  ///   has problems (see `EventDraft.problemsAt`), and when the server
  ///   refuses a field all the same;
  /// - `LimitReachedFailure` with `BusinessRules.upcomingEventsMax`
  ///   upcoming events already;
  /// - `PermissionDeniedFailure` for an incomplete profile.
  Future<String> createEvent(
    EventDraft draft, {
    required GeoPoint devicePosition,
  });

  /// Replaces every field of the user's event [eventId] with [draft].
  /// [currentStart] is its start now: kept as it is, it is not checked, so
  /// that an event that has started can still change. The maximum cannot go
  /// under the accepted participants.
  ///
  /// Fails with `NotFoundFailure` when the user does not organize it or it
  /// is over, and like [createEvent] otherwise.
  Future<void> updateEvent(
    String eventId,
    EventDraft draft, {
    required GeoPoint devicePosition,
    required DateTime currentStart,
  });

  /// Cancels the user's event [eventId]: it is deleted. Fails with
  /// `NotFoundFailure` when the user does not organize it.
  Future<void> cancelEvent(String eventId);

  /// The events of [area] not over yet, the soonest first. Fails with
  /// `InvalidInputFailure`, without calling the server, when the area is
  /// not valid (see `isValidMapArea`).
  Future<List<Event>> fetchEventsInArea(GeoBounds area);

  /// The event [eventId] with its description. Fails with `NotFoundFailure`
  /// when the user cannot see it: the user never learns why.
  Future<Event> fetchEvent(String eventId);

  /// Joins [eventId] and returns where the user stands: accepted at once
  /// for an open event, pending for one on request (its organizer is told).
  /// Joining again returns where they stand. Before joining, check
  /// `Event.hasBlockedParticipant` to warn the user.
  ///
  /// Fails with:
  /// - `NotFoundFailure` when the user cannot see it, it is over, or they
  ///   were removed from it or refused (never said, to them);
  /// - `LimitReachedFailure` when an open event is full;
  /// - `PermissionDeniedFailure` for an incomplete profile.
  Future<MembershipStatus> joinEvent(String eventId);

  /// Leaves [eventId], or withdraws a request. An organizer who leaves hands
  /// the event over to the member who arrived first; alone, the event is
  /// deleted. Leaving an event the user is not in does nothing.
  Future<void> leaveEvent(String eventId);

  /// The organizer accepts the request of [userId], who is told. Fails with
  /// `NotFoundFailure` without such a request, or when the user does not
  /// organize the event, and `LimitReachedFailure` when it is full.
  Future<void> acceptRequest(String eventId, String userId);

  /// The organizer refuses the request of [userId], who is not told and
  /// cannot ask again. Fails with `NotFoundFailure` without such a request.
  Future<void> refuseRequest(String eventId, String userId);

  /// The organizer removes the member [userId], who is told neutrally and
  /// cannot join again. Fails with `NotFoundFailure` without such a member.
  Future<void> removeMember(String eventId, String userId);

  /// The members of [eventId], the organizer first, then by arrival; the
  /// organizer also sees the pending requests. Empty for someone who is not
  /// an accepted member.
  Future<List<EventMember>> fetchMembers(String eventId);
}
