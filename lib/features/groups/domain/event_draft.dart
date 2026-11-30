import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/features/groups/domain/event.dart';

/// Why the server would refuse an event, checked before sending it.
enum EventDraftProblem {
  /// Blank once trimmed.
  emptyTitle,

  /// Over `BusinessRules.eventTitleMaxLength` code points once trimmed.
  titleTooLong,

  /// Over `BusinessRules.eventDescriptionMaxLength` code points once
  /// trimmed.
  descriptionTooLong,

  /// The start is not in the future.
  startNotInFuture,

  /// The start is over `BusinessRules.eventMaxAdvance` ahead.
  startTooFar,

  /// The end is not after the start.
  endNotAfterStart,

  /// Over `BusinessRules.eventMaxDuration` from start to end.
  tooLong,

  /// A maximum out of `BusinessRules.eventParticipantsMin` to
  /// `eventParticipantsMax`.
  invalidMaxParticipants,

  /// Over `BusinessRules.eventPlaceMaxDistanceMeters` from the phone.
  placeTooFar,
}

/// An event being written, before it is created or changed. Every field is
/// sent: changing an event replaces all of them.
class EventDraft {
  const EventDraft({
    required this.title,
    required this.category,
    required this.place,
    required this.startsAt,
    this.description = '',
    this.joinMode = JoinMode.open,
    this.maxParticipants,
    this.endsAt,
  });

  /// As typed; see [trimmedTitle].
  final String title;

  /// As typed; see [trimmedDescription].
  final String description;
  final EventCategory category;
  final JoinMode joinMode;

  /// Organizer included; null for no limit.
  final int? maxParticipants;

  /// The exact place, seen only by accepted members.
  final GeoPoint place;
  final DateTime startsAt;

  /// Null: on the map until midnight of the day it starts.
  final DateTime? endsAt;

  String get trimmedTitle => title.trim();

  /// The description as the server stores it: trimmed, and null when blank.
  String? get trimmedDescription {
    final trimmed = description.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Every reason the server would refuse this event at [now], with the
  /// phone at [devicePosition]. When changing an event that has started,
  /// pass its start as [keptStart]: an unchanged start is not checked.
  Set<EventDraftProblem> problemsAt(
    DateTime now, {
    required GeoPoint devicePosition,
    DateTime? keptStart,
  }) {
    final titleLength = trimmedTitle.runes.length;
    final end = endsAt;
    final max = maxParticipants;
    final startKept = keptStart != null && startsAt.isAtSameMomentAs(keptStart);
    return {
      if (titleLength == 0) EventDraftProblem.emptyTitle,
      if (titleLength > BusinessRules.eventTitleMaxLength)
        EventDraftProblem.titleTooLong,
      if ((trimmedDescription ?? '').runes.length >
          BusinessRules.eventDescriptionMaxLength)
        EventDraftProblem.descriptionTooLong,
      if (!startKept && !startsAt.isAfter(now))
        EventDraftProblem.startNotInFuture,
      if (!startKept &&
          startsAt.isAfter(now.add(BusinessRules.eventMaxAdvance)))
        EventDraftProblem.startTooFar,
      if (end != null && !end.isAfter(startsAt))
        EventDraftProblem.endNotAfterStart,
      if (end != null &&
          end.isAfter(startsAt.add(BusinessRules.eventMaxDuration)))
        EventDraftProblem.tooLong,
      if (max != null &&
          (max < BusinessRules.eventParticipantsMin ||
              max > BusinessRules.eventParticipantsMax))
        EventDraftProblem.invalidMaxParticipants,
      if (distanceMeters(place, devicePosition) >
          BusinessRules.eventPlaceMaxDistanceMeters)
        EventDraftProblem.placeTooFar,
    };
  }
}
