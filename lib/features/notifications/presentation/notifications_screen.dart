import 'dart:async';

import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:evasion/features/notifications/presentation/notification_tile.dart';
import 'package:evasion/features/notifications/presentation/notifications_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The notifications of [userId], loaded again as it opens. Opening it
/// marks them as read; those unread until then keep their dot while it
/// shows.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({
    required this.userId,
    required this.routeOf,
    super.key,
  });

  final String userId;

  /// Provided by the router, which knows the other screens: where tapping
  /// a notification leads, or null when nothing is left to open.
  final String? Function(AppNotification notification) routeOf;

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// The notifications seen unread on this screen.
  final Set<String> _unread = {};

  @override
  void initState() {
    super.initState();
    final provider = notificationsControllerProvider(widget.userId);
    ref.listenManual(provider, (_, next) {
      final unread = [
        for (final notification in next.value ?? const <AppNotification>[])
          if (notification.readAt == null) notification.id,
      ];
      if (unread.isEmpty) return;
      // No setState: the screen rebuilds with the list that changed.
      _unread.addAll(unread);
      unawaited(ref.read(provider.notifier).markAllRead());
    }, fireImmediately: true);
    // Kept loaded by the bell: some arrive without a push, or with pushes
    // refused.
    unawaited(ref.read(provider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = notificationsControllerProvider(widget.userId);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.notificationsTitle)),
      body: switch (ref.watch(provider)) {
        AsyncValue(:final value?) => RefreshIndicator(
          onRefresh: ref.read(provider.notifier).refresh,
          child: value.isEmpty
              ? const _EmptyNotifications()
              : ListView.builder(
                  itemCount: value.length,
                  itemBuilder: (context, index) {
                    final notification = value[index];
                    final route = widget.routeOf(notification);
                    return NotificationTile(
                      notification: notification,
                      unread: _unread.contains(notification.id),
                      onTap: route == null ? null : () => context.go(route),
                    );
                  },
                ),
        ),
        AsyncValue(:final error?) => _NotificationsFailure(
          error: error,
          onRetry: () => ref.invalidate(provider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Scrollable, so that pulling still refreshes.
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 120, 32, 32),
      children: [
        Icon(
          Icons.notifications_none,
          size: 48,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 16),
        Text(
          l10n.notificationsEmpty,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          l10n.notificationsEmptyHint,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _NotificationsFailure extends StatelessWidget {
  const _NotificationsFailure({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(failureMessage(context, error), textAlign: TextAlign.center),
            FilledButton(
              onPressed: onRetry,
              child: Text(AppLocalizations.of(context).retry),
            ),
          ],
        ),
      ),
    );
  }
}
