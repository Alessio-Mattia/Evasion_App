import 'package:evasion/core/utils/text_search.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/features/connections/presentation/friends/friend_identity.dart';
import 'package:evasion/features/connections/presentation/friends/friends_controller.dart';
import 'package:evasion/features/connections/presentation/friends/friends_message.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Chooses some of the user's friends, searched by name whatever the
/// accents. Pops the ids of those chosen, in alphabetical order; leaving
/// without validating pops nothing.
class FriendsPickerScreen extends ConsumerStatefulWidget {
  const FriendsPickerScreen({
    required this.initialIds,
    required this.onConnect,
    this.hiddenIds = const [],
    super.key,
  });

  /// The friends chosen before, checked from the start.
  final List<String> initialIds;

  /// Opens the QR code screen, to make friends.
  final VoidCallback onConnect;

  /// The friends left out, such as those already in a group.
  final List<String> hiddenIds;

  @override
  ConsumerState<FriendsPickerScreen> createState() =>
      _FriendsPickerScreenState();
}

class _FriendsPickerScreenState extends ConsumerState<FriendsPickerScreen> {
  late final Set<String> _chosen = {...widget.initialIds};
  String _query = '';

  /// The friends chosen among [friends]: someone chosen before who is no
  /// longer a friend is left out.
  List<String> _chosenAmong(List<Friend> friends) => [
    for (final friend in friends)
      if (_chosen.contains(friend.userId)) friend.userId,
  ];

  /// The friends who can be chosen: all but those hidden.
  List<Friend> _shownOf(List<Friend> friends) => [
    for (final friend in friends)
      if (!widget.hiddenIds.contains(friend.userId)) friend,
  ];

  void _toggle(String friendId) => setState(() {
    if (!_chosen.remove(friendId)) _chosen.add(friendId);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final friends = ref.watch(friendsControllerProvider);
    final chosen = _chosenAmong(_shownOf(friends.value ?? const []));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.friendsPickerTitle)),
      body: switch (friends) {
        AsyncValue(:final value?) => _list(_shownOf(value)),
        AsyncValue(:final error?) => FriendsMessage(
          text: failureMessage(context, error),
          action: FilledButton(
            onPressed: () => ref.invalidate(friendsControllerProvider),
            child: Text(l10n.retry),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: chosen.isEmpty
                ? null
                : () => Navigator.of(context).pop(chosen),
            child: Text(l10n.friendsPickerDone(chosen.length)),
          ),
        ),
      ),
    );
  }

  Widget _list(List<Friend> friends) {
    final l10n = AppLocalizations.of(context);
    if (friends.isEmpty && widget.hiddenIds.isNotEmpty) {
      return FriendsMessage(text: l10n.friendsPickerNoneLeft);
    }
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
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            onChanged: (query) => setState(() => _query = query),
            decoration: InputDecoration(
              hintText: l10n.friendsSearchHint,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? FriendsMessage(text: l10n.friendsNoMatch(_query.trim()))
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    final friend = shown[index];
                    return CheckboxListTile(
                      value: _chosen.contains(friend.userId),
                      onChanged: (_) => _toggle(friend.userId),
                      secondary: FriendAvatar(friend: friend),
                      title: FriendName(friend: friend),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
