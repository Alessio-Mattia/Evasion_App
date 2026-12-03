import 'package:evasion/core/utils/short_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  // A Wednesday.
  final now = DateTime(2026, 12, 3, 15, 20);

  String at(DateTime time) =>
      shortTime(time, now, locale: 'fr', yesterday: 'Hier');

  test('today shows the time', () {
    expect(at(DateTime(2026, 12, 3, 9, 5)), '09:05');
    expect(at(DateTime(2026, 12, 3, 0, 1)), '00:01');
  });

  test('the day before is "yesterday", even late at night', () {
    expect(at(DateTime(2026, 12, 2, 23, 59)), 'Hier');
    expect(at(DateTime(2026, 12, 2, 0, 1)), 'Hier');
  });

  test('within a week, the day of the week, capitalized', () {
    expect(at(DateTime(2026, 12, 1, 12)), 'Mardi');
    expect(at(DateTime(2026, 11, 27, 12)), 'Vendredi');
  });

  test('earlier this year, the date', () {
    expect(at(DateTime(2026, 11, 26, 12)), '26 nov.');
  });

  test('another year, the date with the year', () {
    expect(at(DateTime(2025, 12, 24, 12)), '24 déc. 2025');
  });
}
