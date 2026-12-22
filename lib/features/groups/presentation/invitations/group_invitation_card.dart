import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// An invitation to [group]: who invites, to what, and the answers.
class GroupInvitationCard extends StatelessWidget {
  const GroupInvitationCard({
    required this.group,
    required this.answering,
    required this.onAccept,
    required this.onDecline,
    super.key,
  });

  final PrivateGroup group;

  /// While an answer is sent: both buttons wait.
  final bool answering;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final avatar = group.adminAvatarPath;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                ClipOval(
                  child: SizedBox.square(
                    dimension: 44,
                    child: avatar == null
                        ? ColoredBox(
                            color: theme.colorScheme.secondaryContainer,
                            child: Icon(
                              Icons.group_outlined,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          )
                        : StorageImage(
                            bucket: StorageBucket.avatars,
                            path: avatar,
                          ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        l10n.groupInvitationFrom(group.adminName, group.title),
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        l10n.groupMemberCount(group.memberCount),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: answering ? null : onDecline,
                    child: Text(l10n.groupInvitationDecline),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: answering ? null : onAccept,
                    child: Text(l10n.groupInvitationAccept),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
