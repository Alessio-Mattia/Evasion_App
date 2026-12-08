import 'package:evasion/features/settings/domain/notification_prefs.dart';
import 'package:evasion/features/settings/domain/user_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> row(Object? prefs) => {
    'location_mode': 'invisible',
    'detection_radius_m': 100,
    'pref_genders': ['woman', 'man', 'other'],
    'pref_age_min': 18,
    'pref_age_max': null,
    'notification_prefs': ?prefs,
  };

  test('every push notification is on until turned off', () {
    final settings = UserSettings.fromJson(row(<String, dynamic>{}));

    expect(settings.notificationPrefs, const NotificationPrefs());
    expect(settings.notificationPrefs.messages, isTrue);
  });

  test('reads the categories turned off', () {
    final settings = UserSettings.fromJson(
      row({'messages': false, 'groups': true}),
    );

    expect(
      settings.notificationPrefs,
      const NotificationPrefs(messages: false),
    );
  });

  test('settings read before the preferences existed are all on', () {
    final settings = UserSettings.fromJson(row(null));

    expect(settings.notificationPrefs, const NotificationPrefs());
  });

  test('saves every category, as the server checks them', () {
    expect(const NotificationPrefs(events: false).toJson(), {
      'messages': true,
      'matches': true,
      'events': false,
      'groups': true,
    });
  });
}
