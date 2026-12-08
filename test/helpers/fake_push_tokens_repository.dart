import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/notifications/domain/push_tokens_repository.dart';

/// Keeps the devices of the signed-in user in memory, for tests of
/// controllers and screens.
class FakePushTokensRepository implements PushTokensRepository {
  /// The devices registered, by token.
  final Map<String, PushPlatform> devices = {};

  /// How many times each token was registered, renewals included.
  final Map<String, int> registrations = {};

  /// Set to make the next calls fail, for example with `NetworkFailure`.
  AppFailure? failure;

  @override
  Future<void> register(String token, PushPlatform platform) async {
    if (failure case final failure?) throw failure;
    if (token.isEmpty) throw const InvalidInputFailure();
    devices[token] = platform;
    registrations.update(token, (count) => count + 1, ifAbsent: () => 1);
  }

  @override
  Future<void> unregister(String token) async {
    if (failure case final failure?) throw failure;
    devices.remove(token);
  }
}
