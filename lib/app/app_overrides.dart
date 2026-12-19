import 'package:evasion/core/session/before_sign_out.dart';
import 'package:evasion/features/notifications/presentation/push_registration.dart';
import 'package:flutter_riverpod/misc.dart';

/// Ties features that do not know each other, for the app and its tests:
/// signing out first forgets this device for push notifications.
final List<Override> appOverrides = [
  beforeSignOutProvider.overrideWith(
    (ref) =>
        () => ref.read(pushRegistrationProvider.notifier).stop(),
  ),
];
