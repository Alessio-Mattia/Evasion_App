import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/utils/text_search.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/features/connections/presentation/friends/friend_tile.dart';
import 'package:evasion/features/connections/presentation/friends/friends_controller.dart';
import 'package:evasion/features/connections/presentation/friends/friends_message.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The user's friends, in alphabetical order, searched by name whatever the
/// accents. Touching one writes to them.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({
    required this.onWrite,
    required this.onOpenProfile,
    required this.onConnect,
    this.onRemoved,
    super.key,
  });

  /// Provided by the router, which knows the conversations: opens the one
  /// with this friend, created if needed. Throws an `AppFailure`.
  final Future<void> Function(String friendId) onWrite;
  final ValueChanged<String> onOpenProfile;

  /// Opens the QR code screen, to make friends.
  final VoidCallback onConnect;

  /// Called once a friend is removed, for the conversations to show it.
  final VoidCallback? onRemoved;

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  String _query = '';

  Future<void> _write(Friend friend) async {
    try {
      await widget.onWrite(friend.userId);
    } on AppFailure catch (failure) {
      if (mounted) showFailureSnackBar(context, failure);
    }
  }

  Future<void> _remove(Friend friend) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.friendsRemoveTitle(friend.displayName)),
        content: Text(l10n.friendsRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.friendsRemoveConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    final failure = await ref
        .read(friendsControllerProvider.notifier)
        .remove(friend.userId);
    if (failure == null) {
      widget.onRemoved?.call();
    } else if (mounted) {
      showFailureSnackBar(context, failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          onChanged: (query) => setState(() => _query = query),
          decoration: InputDecoration(
            hintText: l10n.friendsSearchHint,
            prefixIcon: const Icon(Icons.search),
          ),
        ),
      ),
      body: switch (ref.watch(friendsControllerProvider)) {
        AsyncValue(:final value?) => _list(value),
        AsyncValue(:final error?) => FriendsMessage(
          text: failureMessage(context, error),
          action: FilledButton(
            onPressed: () => ref.invalidate(friendsControllerProvider),
            child: Text(l10n.retry),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _list(List<Friend> friends) {
    final l10n = AppLocalizations.of(context);
    if (friends.isEmpty) {
      return FriendsMessage(
        text: l10n.friendsEmpty,
        action: FilledButton.icon(
          onPressed: widget.onConnect,
          icon: const Icon(Icons.qr_code_2),
          label: Text(l10n.messagesConnect),
        ),
      );
    }
    final shown = [
      for (final friend in friends)
        if (matchesSearch(friend.displayName, _query)) friend,
    ];
    if (shown.isEmpty) {
      return FriendsMessage(text: l10n.friendsNoMatch(_query.trim()));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: shown.length,
      itemBuilder: (context, index) {
        final friend = shown[index];
        return FriendTile(
          friend: friend,
          onWrite: () => _write(friend),
          onOpenProfile: () => widget.onOpenProfile(friend.userId),
          onRemove: () => _remove(friend),
        );
      },
    );
  }
}
