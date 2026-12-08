import 'package:intl/intl.dart';

/// When something happened, as short as a list allows, in the phone's time
/// zone: "14:30" today, [yesterday] the day before, the day of the week
/// within a week ("Lundi"), then the date ("28 nov.", with the year when it
/// is not the current one).
String shortTime(
  DateTime time,
  DateTime now, {
  required String locale,
  required String yesterday,
}) {
  final local = time.toLocal();
  final localNow = now.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(localNow.year, localNow.month, localNow.day);
  // Counted in calendar days: a change of time does not shift it.
  final daysAgo = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;

  if (daysAgo <= 0) return DateFormat.Hm(locale).format(local);
  if (daysAgo == 1) return yesterday;
  if (daysAgo < 7) return _capitalized(DateFormat.EEEE(locale).format(local));
  if (local.year == localNow.year) return DateFormat.MMMd(locale).format(local);
  return DateFormat.yMMMd(locale).format(local);
}

/// "lundi" becomes "Lundi": the day starts the text.
String _capitalized(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// The day a part of a conversation starts: [today], [yesterday], then the
/// day and the date ("Lundi 1 déc."), with the year when it is not the
/// current one.
String dayLabel(
  DateTime day,
  DateTime now, {
  required String locale,
  required String today,
  required String yesterday,
}) {
  final local = day.toLocal();
  final localNow = now.toLocal();
  final daysAgo = DateTime.utc(
    localNow.year,
    localNow.month,
    localNow.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (daysAgo <= 0) return today;
  if (daysAgo == 1) return yesterday;
  final pattern = local.year == localNow.year ? 'EEEE d MMM' : 'EEEE d MMM y';
  return _capitalized(DateFormat(pattern, locale).format(local));
}
