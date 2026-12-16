import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_messaging.g.dart';

/// The phone's push notifications: whether the user allows them, and the
/// token through which Firebase Cloud Messaging reaches this device.
abstract interface class PushMessaging {
  /// Asks the user to allow notifications, the first time only: the system
  /// answers alone afterwards. Returns whether they are allowed.
  Future<bool> requestPermission();

  /// The token of this device, or null when it cannot be had, for example
  /// without Google Play services.
  Future<String?> token();

  /// The new token each time Firebase renews it.
  Stream<String> get tokenRefreshes;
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
}
