import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads a row of my_blocked_people', () {
    final person = blockedPersonFromRow({
      'user_id': 'user-2',
      'display_name': 'Noah',
      'blocked_at': '2026-12-08T14:00:00+00:00',
    })!;

    expect(
      person,
      BlockedPerson(
        userId: 'user-2',
        displayName: 'Noah',
        blockedAt: DateTime.utc(2026, 12, 8, 14),
      ),
    );
  });

  test('someone who never completed their profile has no name', () {
    final person = blockedPersonFromRow({
      'user_id': 'user-2',
      'display_name': null,
      'blocked_at': '2026-12-08T14:00:00+00:00',
    })!;

    expect(person.displayName, isNull);
  });

  test('skips a row it cannot read', () {
    expect(
      blockedPersonFromRow({
        'user_id': null,
        'blocked_at': '2026-12-08T14:00:00+00:00',
      }),
      isNull,
    );
    expect(blockedPersonFromRow({'user_id': 'user-2'}), isNull);
  });
}
