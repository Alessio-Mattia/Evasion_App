import 'package:evasion/core/moderation/blocked_user_ids.dart';
import 'package:evasion/core/session/before_sign_out.dart';
import 'package:evasion/features/moderation/presentation/blocks/block_controllers.dart';
import 'package:evasion/features/notifications/presentation/push_registration.dart';
import 'package:flutter_riverpod/misc.dart';

/// Ties features that do not know each other, for the app and its tests:
/// signing out first forgets this device for push notifications, and the
/// people blocked come from moderation, updated as the user blocks or
/// unblocks.
final List<Override> appOverrides = [
  beforeSignOutProvider.overrideWith(
    (ref) =>
        () => ref.read(pushRegistrationProvider.notifier).stop(),
  ),
  blockedUserIdsProvider.overrideWith(
    (ref) async => {
      for (final person in await ref.watch(
        blockedPeopleControllerProvider.future,
      ))
        person.userId,
    },
  ),
];
