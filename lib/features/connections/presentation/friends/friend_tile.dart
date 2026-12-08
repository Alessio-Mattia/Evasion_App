import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

enum _FriendAction { profile, remove }

/// A friend in the list: touching them writes to them; the menu shows their
/// profile or removes them.
class FriendTile extends StatelessWidget {
  const FriendTile({
    required this.friend,
    required this.onWrite,
    required this.onOpenProfile,
    required this.onRemove,
    super.key,
  });

  final Friend friend;
  final VoidCallback onWrite;
  final VoidCallback onOpenProfile;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final avatar = friend.avatarPath;

    return ListTile(
      onTap: onWrite,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: ClipOval(
        child: SizedBox.square(
          dimension: 48,
          child: avatar == null
              ? ColoredBox(color: colors.surfaceContainerHighest)
              : StorageImage(bucket: StorageBucket.avatars, path: avatar),
        ),
      ),
      title: Row(
        spacing: 8,
        children: [
          Flexible(
            child: Text(
              l10n.profileNameAndAge(friend.displayName, friend.age),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (friend.isStudentVerified)
            Icon(Icons.school_outlined, size: 18, color: colors.secondary),
        ],
      ),
      trailing: PopupMenuButton<_FriendAction>(
        tooltip: l10n.friendsMenu,
        onSelected: (action) => switch (action) {
          _FriendAction.profile => onOpenProfile(),
          _FriendAction.remove => onRemove(),
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _FriendAction.profile,
            child: Text(l10n.friendsSeeProfile),
          ),
          PopupMenuItem(
            value: _FriendAction.remove,
            child: Text(l10n.friendsRemove),
          ),
        ],
      ),
    );
  }
}
