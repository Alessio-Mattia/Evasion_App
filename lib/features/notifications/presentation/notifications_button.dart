import 'package:evasion/features/notifications/presentation/notifications_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A bell opening the notifications of [userId], with a dot while some are
/// unread. Keeps them loaded while it shows.
class NotificationsButton extends ConsumerWidget {
  const NotificationsButton({
    required this.userId,
    required this.onPressed,
    super.key,
  });

  final String userId;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unread = ref.watch(unreadNotificationsProvider(userId));
    return Semantics(
      label: unread > 0 ? l10n.notificationsUnread(unread) : null,
      child: IconButton.filledTonal(
        onPressed: onPressed,
        tooltip: l10n.notificationsTitle,
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: Icon(
            unread > 0 ? Icons.notifications : Icons.notifications_outlined,
          ),
        ),
      ),
    );
  }
}
