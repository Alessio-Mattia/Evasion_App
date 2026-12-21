import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/notifications/data/supabase_notifications_repository.dart';
import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notifications_controller.g.dart';

/// The notifications of [userId], the most recent first. Loaded again when
/// the app comes back to the front, and on [refresh]: for example when a
/// push arrives while the app is open.
@riverpod
class NotificationsController extends _$NotificationsController {
  @override
  Future<List<AppNotification>> build(String userId) {
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    return ref.read(notificationsRepositoryProvider).fetchNotifications();
  }

  /// Loads the notifications again. A failure keeps those shown, if any.
  Future<void> refresh() async {
    try {
      final notifications = await ref
          .read(notificationsRepositoryProvider)
          .fetchNotifications();
      if (ref.mounted) state = AsyncData(notifications);
    } on AppFailure catch (failure, stackTrace) {
      if (ref.mounted && !state.hasValue) {
        state = AsyncError(failure, stackTrace);
      }
    }
  }

  /// Marks the notifications shown as read, those arrived since staying
  /// unread. A failure leaves them unread: the next opening tries again.
  Future<void> markAllRead() async {
    final ids = [
      for (final notification in state.value ?? const <AppNotification>[])
        if (notification.readAt == null) notification.id,
    ];
    if (ids.isEmpty) return;
    try {
      await ref.read(notificationsRepositoryProvider).markRead(ids: ids);
    } on AppFailure {
      return;
    }
    final notifications = state.value;
    if (!ref.mounted || notifications == null) return;
    final now = DateTime.now();
    state = AsyncData([
      for (final notification in notifications)
        ids.contains(notification.id)
            ? notification.copyWith(readAt: notification.readAt ?? now)
            : notification,
    ]);
  }
}

/// How many notifications of [userId] are unread: none while loading.
@riverpod
int unreadNotifications(Ref ref, String userId) =>
    ref
        .watch(notificationsControllerProvider(userId))
        .value
        ?.where((notification) => notification.readAt == null)
        .length ??
    0;
