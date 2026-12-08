import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:flutter/material.dart';

/// Who or which group the conversation is with, in the app bar.
class ConversationHeader extends StatelessWidget {
  const ConversationHeader({required this.party, this.onTap, super.key});

  /// Null until the list of conversations is loaded.
  final ConversationParty? party;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (title, avatar) = switch (party) {
      FriendParty(:final displayName, :final avatarPath) => (
        displayName,
        avatarPath == null
            ? ColoredBox(color: colors.surfaceContainerHighest)
            : StorageImage(bucket: StorageBucket.avatars, path: avatarPath),
      ),
      GroupParty(:final title) => (title, _icon(colors, Icons.group_outlined)),
      EventParty(:final title) => (
        title,
        _icon(colors, Icons.groups_2_outlined),
      ),
      null => ('', const SizedBox.shrink()),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          spacing: 12,
          children: [
            ClipOval(child: SizedBox.square(dimension: 40, child: avatar)),
            Flexible(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }

  Widget _icon(ColorScheme colors, IconData icon) => ColoredBox(
    color: colors.secondaryContainer,
    child: Icon(icon, size: 22, color: colors.onSecondaryContainer),
  );
}
