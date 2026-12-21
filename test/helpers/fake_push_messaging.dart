import 'dart:async';

import 'package:evasion/core/push/push_messaging.dart';

/// The phone's push notifications, for tests: the user's answer, the token,
/// its renewals, and the notifications tapped, on demand.
class FakePushMessaging implements PushMessaging {
  FakePushMessaging({this.allowed = true, this.currentToken = 'token-1'});

  /// Whether the user allows notifications.
  bool allowed;

  /// The token of this device, or null when it cannot be had.
  String? currentToken;

  /// How many times the user was asked.
  int permissionRequests = 0;

  final _renewals = StreamController<String>.broadcast();
  final _taps = StreamController<Map<String, String>>.broadcast();
  final _received = StreamController<Map<String, String>>.broadcast();

  /// The data of the notification that launched the app, given once.
  Map<String, String>? _launch;

  /// Launches the app from a notification holding [data].
  void launchedFrom(Map<String, String> data) => _launch = data;

  /// Taps a notification holding [data] while the app runs.
  void tap(Map<String, String> data) => _taps.add(data);

  /// A notification holding [data] arrives while the app is open.
  void receive(Map<String, String> data) => _received.add(data);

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

  @override
  Future<Map<String, String>?> launchTap() async {
    final launch = _launch;
    _launch = null;
    return launch;
  }

  @override
  Stream<Map<String, String>> get taps => _taps.stream;

  @override
  Stream<Map<String, String>> get received => _received.stream;
}
