import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/event_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);
  const epfl = (latitude: 46.5191, longitude: 6.5668);

  EventDraft draft({
    String title = 'Foot au bord du lac',
    String description = '',
    Duration starts = const Duration(days: 2),
    Duration? ends,
    int? maxParticipants,
    GeoPoint place = epfl,
  }) => EventDraft(
    title: title,
    description: description,
    category: EventCategory.sport,
    place: place,
    startsAt: now.add(starts),
    endsAt: ends == null ? null : now.add(ends),
    maxParticipants: maxParticipants,
  );

  Set<EventDraftProblem> problems(EventDraft draft, {DateTime? keptStart}) =>
      draft.problemsAt(now, devicePosition: epfl, keptStart: keptStart);

  test('a valid event has no problem', () {
    expect(
      problems(
        draft(maxParticipants: 8, ends: const Duration(days: 2, hours: 3)),
      ),
      isEmpty,
    );
  });

  test('texts are trimmed, and a blank description dropped', () {
    final trimmed = draft(title: '  Foot  ', description: '   ');

    expect(trimmed.trimmedTitle, 'Foot');
    expect(trimmed.trimmedDescription, isNull);
  });

  test('a title is required, and limited', () {
    expect(problems(draft(title: '   ')), {EventDraftProblem.emptyTitle});
    expect(
      problems(draft(title: 'a' * (BusinessRules.eventTitleMaxLength + 1))),
      {EventDraftProblem.titleTooLong},
    );
    expect(
      problems(draft(title: '😀' * BusinessRules.eventTitleMaxLength)),
      isEmpty,
    );
  });

  test('a description is limited', () {
    expect(
      problems(
        draft(description: 'a' * (BusinessRules.eventDescriptionMaxLength + 1)),
      ),
      {EventDraftProblem.descriptionTooLong},
    );
  });

  test('an event starts in the future, within 30 days', () {
    expect(problems(draft(starts: Duration.zero)), {
      EventDraftProblem.startNotInFuture,
    });
    expect(
      problems(
        draft(starts: BusinessRules.eventMaxAdvance + const Duration(hours: 1)),
      ),
      {EventDraftProblem.startTooFar},
    );
    expect(problems(draft(starts: const Duration(days: 29))), isEmpty);
  });

  test('an event that has started keeps its start', () {
    final started = draft(starts: const Duration(hours: -1));

    expect(problems(started, keptStart: started.startsAt), isEmpty);
    expect(problems(started, keptStart: now), {
      EventDraftProblem.startNotInFuture,
    });
  });

  test('an end comes after the start, within 7 days', () {
    expect(problems(draft(ends: const Duration(days: 1))), {
      EventDraftProblem.endNotAfterStart,
    });
    expect(problems(draft(ends: const Duration(days: 9, hours: 1))), {
      EventDraftProblem.tooLong,
    });
    expect(problems(draft(ends: const Duration(days: 9))), isEmpty);
  });

  test('a maximum from 2 to 100', () {
    expect(problems(draft(maxParticipants: 1)), {
      EventDraftProblem.invalidMaxParticipants,
    });
    expect(problems(draft(maxParticipants: 101)), {
      EventDraftProblem.invalidMaxParticipants,
    });
    expect(problems(draft(maxParticipants: 2)), isEmpty);
    expect(problems(draft(maxParticipants: 100)), isEmpty);
  });

  test('a place at most 50 km from the phone', () {
    // About 111 m per thousandth of a degree of latitude.
    expect(
      problems(draft(place: (latitude: 46.5191 + 0.46, longitude: 6.5668))),
      {EventDraftProblem.placeTooFar},
    );
    expect(
      problems(draft(place: (latitude: 46.5191 + 0.44, longitude: 6.5668))),
      isEmpty,
    );
  });
}
