/// The system a device runs, for its push notifications.
enum PushPlatform {
  android,
  ios;

  /// As stored in `push_tokens.platform`.
  String get sqlName => name;
}

/// The devices that receive the signed-in user's push notifications, known
/// by their FCM registration token. Which push notifications they receive
/// is a setting (`NotificationPrefs`). Every method throws an `AppFailure`
/// on error.
abstract interface class PushTokensRepository {
  /// Registers this device, with its FCM [token]: at each launch, so that
  /// the server does not forget it (`BusinessRules.pushDeviceForgottenAfter`),
  /// and each time FCM renews the token. Registering the same token again
  /// only refreshes it; a phone signed in to another account before moves
  /// to this one. Beyond `BusinessRules.pushDevicesMax` devices, the least
  /// recently registered ones are forgotten.
  ///
  /// Fails with `InvalidInputFailure` for an empty or too long token.
  Future<void> register(String token, PushPlatform platform);

  /// Unregisters this device: call it before signing out, while the user
  /// still is, so that the next person on the phone does not receive their
  /// notifications. Does nothing for a token of another account.
  Future<void> unregister(String token);
}
