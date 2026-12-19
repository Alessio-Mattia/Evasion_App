import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/push/push_messaging.dart';
import 'package:evasion/features/notifications/data/supabase_push_tokens_repository.dart';
import 'package:evasion/features/notifications/domain/push_tokens_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_registration.g.dart';

/// Tells the server which device to push the signed-in user's notifications
/// to: from [start], once they are allowed, until [stop].
@Riverpod(keepAlive: true)
class PushRegistration extends _$PushRegistration {
  StreamSubscription<String>? _renewals;

  /// The user this device is registered for, or being registered for. A
  /// session can end without [stop] (account deleted, session ended by the
  /// server): the next account to sign in then starts again.
  String? _userId;

  /// The token last registered.
  String? _token;

  @override
  void build() {
    ref.onDispose(() => unawaited(_renewals?.cancel()));
  }

  /// Asks to allow notifications, the first time, then registers this
  /// device for [userId]: at each launch, so that the server keeps it, and
  /// again each time its token is renewed. Does nothing without Firebase,
  /// when already started for [userId], or when notifications are refused.
  Future<void> start(String userId) async {
    final messaging = ref.read(pushMessagingProvider);
    if (messaging == null || _userId == userId) return;
    _userId = userId;
    unawaited(_renewals?.cancel());
    _renewals = null;
    final allowed = await messaging.requestPermission();
    if (!allowed || _userId != userId) return;
    _renewals = messaging.tokenRefreshes.listen(
      (token) => unawaited(_register(token)),
    );
    final token = await messaging.token();
    if (token != null && _userId == userId) await _register(token);
  }

  /// Unregisters this device: before signing out, while the user still is,
  /// so that the next person on the phone does not receive their
  /// notifications. Never throws.
  Future<void> stop() async {
    _userId = null;
    unawaited(_renewals?.cancel());
    _renewals = null;
    // Registered at an earlier launch, if not at this one.
    final token = _token ?? await ref.read(pushMessagingProvider)?.token();
    _token = null;
    if (token == null) return;
    try {
      await ref.read(pushTokensRepositoryProvider).unregister(token);
    } on AppFailure {
      // Offline: the next account signed in on the phone takes the device.
    }
  }

  Future<void> _register(String token) async {
    _token = token;
    try {
      await ref.read(pushTokensRepositoryProvider).register(token, _platform);
    } on AppFailure {
      // The next launch, or the next renewal, tries again.
    }
  }

  PushPlatform get _platform => defaultTargetPlatform == TargetPlatform.iOS
      ? PushPlatform.ios
      : PushPlatform.android;
}
