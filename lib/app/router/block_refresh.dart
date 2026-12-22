import 'dart:async';

import 'package:evasion/features/auth/presentation/current_user.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/connections/presentation/friends/friends_controller.dart';
import 'package:evasion/features/connections/presentation/likes/likes_controller.dart';
import 'package:evasion/features/encounters/presentation/crossings_provider.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:evasion/features/notifications/presentation/notifications_controller.dart';
import 'package:evasion/features/posts/presentation/map/map_feed_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// Reloads what other features show once the user blocked or unblocked
/// someone, who disappears or may show again: friends, likes,
/// conversations, invitations to groups, notifications, crossings and the
/// posts of the map. Those not loaded load anew anyway.
void refreshAfterBlockChange(Ref ref) {
  ref
    ..invalidate(friendsControllerProvider)
    ..invalidate(likesControllerProvider)
    ..invalidate(crossingsProvider);
  if (ref.read(currentUserProvider) case final user?) {
    final conversations = conversationsControllerProvider(user.id);
    if (ref.exists(conversations)) {
      unawaited(ref.read(conversations.notifier).refresh());
    }
    // Kept by the bell: the server no longer names a person blocked.
    final notifications = notificationsControllerProvider(user.id);
    if (ref.exists(notifications)) {
      unawaited(ref.read(notifications.notifier).refresh());
    }
  }
  // An invitation tells whether someone blocked is in the group.
  if (ref.exists(groupsControllerProvider)) {
    unawaited(ref.read(groupsControllerProvider.notifier).refresh());
  }
  if (ref.exists(mapFeedControllerProvider)) {
    unawaited(ref.read(mapFeedControllerProvider.notifier).refresh());
  }
}
