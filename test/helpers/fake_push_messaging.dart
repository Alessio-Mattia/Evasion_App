import 'dart:async';

import 'package:evasion/core/push/push_messaging.dart';

/// The phone's push notifications, for tests: the user's answer, the token,
/// and its renewals on demand.
class FakePushMessaging implements PushMessaging {
  FakePushMessaging({this.allowed = true, this.currentToken = 'token-1'});

  /// Whether the user allows notifications.
  bool allowed;

  /// The token of this device, or null when it cannot be had.
  String? currentToken;

  /// How many times the user was asked.
  int permissionRequests = 0;

  final _renewals = StreamController<String>.broadcast();

  /// Renews the token, as Firebase does from time to time.
  void renew(String token) {
    currentToken = token;
    _renewals.add(token);
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed;
  }

  @override
  Future<String?> token() async => currentToken;

  @override
  Stream<String> get tokenRefreshes => _renewals.stream;
}
