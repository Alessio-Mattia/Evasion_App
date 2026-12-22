import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/core/widgets/storage_image.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A member of a private group, or someone invited to it.
class GroupMemberTile extends StatelessWidget {
  const GroupMemberTile({
    required this.member,
    required this.isMe,
    this.onTap,
    this.onRemove,
    super.key,
  });

  final EventMember member;
  final bool isMe;

  /// Opens their profile.
  final VoidCallback? onTap;

  /// For the admin: removes them, or cancels their invitation.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final avatar = member.avatarPath;
    final pending = member.status == MembershipStatus.pending;
    return ListTile(
      onTap: onTap,
      leading: ClipOval(
        child: SizedBox.square(
          dimension: 40,
          child: avatar == null
              ? ColoredBox(color: colors.surfaceContainerHighest)
              : StorageImage(bucket: StorageBucket.avatars, path: avatar),
        ),
      ),
      title: Text(
        isMe ? l10n.groupMemberMe(member.displayName) : member.displayName,
      ),
      subtitle: switch ((member.role, pending)) {
        (_, true) => Text(l10n.groupPending),
        (GroupRole.organizer, _) => Text(l10n.groupAdmin),
        _ => null,
      },
      trailing: switch (onRemove) {
        final onRemove? when pending => TextButton(
          onPressed: onRemove,
          child: Text(l10n.groupCancelInvitation),
        ),
        final onRemove? => IconButton(
          onPressed: onRemove,
          tooltip: l10n.groupRemoveMember,
          icon: const Icon(Icons.person_remove_outlined),
        ),
        null => null,
      },
    );
  }
}
