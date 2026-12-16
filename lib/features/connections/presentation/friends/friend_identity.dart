import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The photo of a friend, round; a plain disc without one.
class FriendAvatar extends StatelessWidget {
  const FriendAvatar({required this.friend, super.key});

  final Friend friend;

  @override
  Widget build(BuildContext context) {
    final avatar = friend.avatarPath;
    return ClipOval(
      child: SizedBox.square(
        dimension: 48,
        child: avatar == null
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              )
            : StorageImage(bucket: StorageBucket.avatars, path: avatar),
      ),
    );
  }
}

/// "Name, age" of a friend, with a sign when they are a verified student.
class FriendName extends StatelessWidget {
  const FriendName({required this.friend, super.key});

  final Friend friend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: 8,
      children: [
        Flexible(
          child: Text(
            AppLocalizations.of(context)
                .profileNameAndAge(friend.displayName, friend.age),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (friend.isStudentVerified)
          Icon(
            Icons.school_outlined,
            size: 18,
            color: theme.colorScheme.secondary,
          ),
      ],
    );
  }
}
