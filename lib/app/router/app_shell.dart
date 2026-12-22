import 'dart:async';

import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/app/router/push_route.dart';
import 'package:evasion/core/models/location_mode.dart';
import 'package:evasion/core/push/push_messaging.dart';
import 'package:evasion/features/auth/presentation/current_user.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/encounters/presentation/location_reporting.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_controller.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:evasion/features/notifications/presentation/notifications_controller.dart';
import 'package:evasion/features/notifications/presentation/push_registration.dart';
import 'package:evasion/features/settings/presentation/settings_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The tabs. While they show, the position is sent for crossings if the user
/// is visible: this joins the settings and the encounters, which do not know
/// each other. Showing them registers this device for push notifications,
/// a notification tapped opens its page, and one arriving while the app is
/// open updates the notifications.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    required this.navigationShell,
    required this.currentPath,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  /// The page shown, such as `/messages`.
  final String currentPath;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// Tabs left on a page the user only passes through: they open on their
  /// root next time.
  final Set<int> _tabsToReset = {};

  @override
  void initState() {
    super.initState();
    // The tabs show once signed in with a complete profile: the moment to
    // ask for notifications and register this device, for whoever is signed
    // in.
    ref.listenManual(currentUserProvider, (_, user) {
      if (user == null) return;
      unawaited(ref.read(pushRegistrationProvider.notifier).start(user.id));
    }, fireImmediately: true);
    _followTaps();
  }

  StreamSubscription<Map<String, String>>? _taps;
  StreamSubscription<Map<String, String>>? _received;

  /// Opens the page of each notification the user taps: the one that
  /// launched the app, then those tapped while it runs. Only while the tabs
  /// show, so once signed in; signed out, a tap only opens the app.
  void _followTaps() {
    final messaging = ref.read(pushMessagingProvider);
    if (messaging == null) return;
    _taps = messaging.taps.listen(_open);
    _received = messaging.received.listen(_refreshNotifications);
    unawaited(() async {
      if (await messaging.launchTap() case final data?) _open(data);
    }());
  }

  /// A push with a notification kept in the app arrived without a banner:
  /// the bell shows it, and the groups their invitation or new admin.
  void _refreshNotifications(Map<String, String> data) {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null || !isNotificationPush(data['type'])) return;
    if (data['type'] case 'group_invited' || 'group_handed_over') {
      if (ref.exists(groupsControllerProvider)) {
        unawaited(ref.read(groupsControllerProvider.notifier).refresh());
      }
      ref.invalidate(groupPageControllerProvider);
    }
    unawaited(
      ref.read(notificationsControllerProvider(userId).notifier).refresh(),
    );
  }

  void _open(Map<String, String> data) {
    final route = routeForPush(data);
    if (route != null && mounted) context.go(route);
  }

  @override
  void dispose() {
    unawaited(_taps?.cancel());
    unawaited(_received?.cancel());
    super.dispose();
  }

  void _selectTab(int index) {
    final shell = widget.navigationShell;
    final current = shell.currentIndex;
    if (index != current && AppRoutes.isPassingPage(widget.currentPath)) {
      _tabsToReset.add(current);
    }
    shell.goBranch(
      index,
      // Tapping the active tab also returns to its root.
      initialLocation: index == current || _tabsToReset.remove(index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final l10n = AppLocalizations.of(context);
    final mode = ref.watch(settingsControllerProvider).value?.locationMode;
    // Watched here, so that the conversations stay loaded and live while the
    // tabs show, for the badge.
    final userId = ref.watch(currentUserProvider)?.id;
    final unreadCounts = userId == null
        ? (private: 0, events: 0)
        : ref.watch(unreadCountsProvider(userId));
    final unread = unreadCounts.private + unreadCounts.events;
    return Scaffold(
      body: LocationReporter(
        isSharing: mode == LocationMode.foreground,
        child: navigationShell,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: _selectTab,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.map_outlined),
            selectedIcon: const Icon(Icons.map),
            label: l10n.tabMap,
          ),
          NavigationDestination(
            // Two circles that cross, like the logo.
            icon: const Icon(Icons.join_inner_outlined),
            selectedIcon: const Icon(Icons.join_inner),
            label: l10n.tabCrossings,
          ),
          NavigationDestination(
            icon: _UnreadBadge(
              count: unread,
              child: const Icon(Icons.chat_bubble_outline),
            ),
            selectedIcon: _UnreadBadge(
              count: unread,
              child: const Icon(Icons.chat_bubble),
            ),
            label: l10n.tabMessages,
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person),
            label: l10n.tabProfile,
          ),
        ],
      ),
    );
  }
}

/// The user's unread messages, on the messages tab: seen by them only.
class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Badge(
      isLabelVisible: count > 0,
      label: Text(count > 99 ? '99+' : '$count'),
      child: child,
    );
  }
}
