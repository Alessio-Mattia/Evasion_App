import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_messaging.g.dart';

/// The phone's push notifications: whether the user allows them, the token
/// through which Firebase Cloud Messaging reaches this device, the
/// notifications the user taps, and those arriving while the app is open.
abstract interface class PushMessaging {
  /// Asks the user to allow notifications, the first time only: the system
  /// answers alone afterwards. Returns whether they are allowed.
  Future<bool> requestPermission();

  /// The token of this device, or null when it cannot be had, for example
  /// without Google Play services.
  Future<String?> token();

  /// The new token each time Firebase renews it.
  Stream<String> get tokenRefreshes;

  /// The data of the notification whose tap launched the app, the first
  /// time only: null afterwards, or when the app was launched otherwise.
  Future<Map<String, String>?> launchTap();

  /// The data of each notification tapped while the app runs in the
  /// background.
  Stream<Map<String, String>> get taps;

  /// The data of each notification that arrives while the app is open: the
  /// system shows no banner then.
  Stream<Map<String, String>> get received;
}

/// Null when the environment has no Firebase: no push notifications then.
/// Set by `bootstrap` once Firebase is started.
@Riverpod(keepAlive: true)
PushMessaging? pushMessaging(Ref ref) => null;

/// [PushMessaging] through `firebase_messaging`, with its FCM registration
/// tokens: `send-push` addresses each push to a token. The newer
/// registration by installation id (`register`, `onRegistered`) is off by
/// default and would need `send-push` to address installations instead.
class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging(this._messaging);

  final FirebaseMessaging _messaging;
  bool _launchTapRead = false;

  @override
  Future<bool> requestPermission() async {
    try {
      final settings = await _messaging.requestPermission();
      return const {
        AuthorizationStatus.authorized,
        AuthorizationStatus.provisional,
      }.contains(settings.authorizationStatus);
    } on Exception {
      return false;
    }
  }

  @override
  Future<String?> token() async {
    try {
      // ignore: deprecated_member_use, see the class.
      return await _messaging.getToken();
    } on Exception {
      // No Google Play services, no APNs token yet, or offline: the next
      // launch tries again.
      return null;
    }
  }

  @override
  // ignore: deprecated_member_use, see the class.
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Future<Map<String, String>?> launchTap() async {
    // Read once per launch: signing in again later must not open it again.
    if (_launchTapRead) return null;
    _launchTapRead = true;
    try {
      return switch (await _messaging.getInitialMessage()) {
        final message? => _strings(message.data),
        null => null,
      };
    } on Exception {
      return null;
    }
  }

  @override
  Stream<Map<String, String>> get taps => FirebaseMessaging.onMessageOpenedApp
      .map((message) => _strings(message.data));

  @override
  Stream<Map<String, String>> get received =>
      FirebaseMessaging.onMessage.map((message) => _strings(message.data));

  /// FCM data holds strings only.
  static Map<String, String> _strings(Map<String, dynamic> data) => {
    for (final MapEntry(:key, :value) in data.entries)
      if (value is String) key: value,
  };
}
