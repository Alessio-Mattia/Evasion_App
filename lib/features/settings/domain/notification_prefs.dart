import 'package:freezed_annotation/freezed_annotation.dart';

part 'notification_prefs.freezed.dart';
part 'notification_prefs.g.dart';

/// Which push notifications the user wants, by category. Every one is on
/// until the user turns it off; in-app notifications always show.
@freezed
abstract class NotificationPrefs with _$NotificationPrefs {
  const factory NotificationPrefs({
    /// New messages, from friends, groups and events.
    @Default(true) bool messages,

    /// Matches.
    @Default(true) bool matches,

    /// Requests, acceptances, changes and cancellations of events.
    @Default(true) bool events,

    /// Invitations to private groups, and groups handed over.
    @Default(true) bool groups,
  }) = _NotificationPrefs;

  factory NotificationPrefs.fromJson(Map<String, dynamic> json) =>
      _$NotificationPrefsFromJson(json);
}
