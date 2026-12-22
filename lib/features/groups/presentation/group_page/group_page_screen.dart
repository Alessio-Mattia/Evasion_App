import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/presentation/group_page/group_member_tile.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_actions.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The page of a private group: its members, the admin first, then by
/// arrival. The admin renames it, invites friends, and removes members or
/// cancels invitations; anyone leaves it.
class GroupPageScreen extends ConsumerStatefulWidget {
  const GroupPageScreen({
    required this.groupId,
    required this.userId,
    required this.onOpenProfile,
    required this.onChooseFriends,
    required this.onChanged,
    required this.onLeft,
    super.key,
  });

  final String groupId;

  /// Provided by the router, so that this feature does not depend on auth.
  final String userId;

  /// Opens the profile of a member.
  final ValueChanged<String> onOpenProfile;

  /// Chooses friends to invite, those already in the group left out. Null
  /// when nothing was chosen.
  final Future<List<String>?> Function(List<String> memberIds) onChooseFriends;

  /// Tells the chat that the group changed, such as its name.
  final Future<void> Function() onChanged;

  /// Leaves the page once the user left the group.
  final Future<void> Function() onLeft;

  @override
  ConsumerState<GroupPageScreen> createState() => _GroupPageScreenState();
}

class _GroupPageScreenState extends ConsumerState<GroupPageScreen>
    with GroupPageActions {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = groupPageControllerProvider(widget.groupId);
    final page = ref.watch(provider);
    final group = page.error is NotFoundFailure ? null : page.value?.group;
    return Scaffold(
      appBar: AppBar(
        title: Text(group?.title ?? ''),
        actions: [
          if (group != null && group.isAdmin)
            IconButton(
              onPressed: busy ? null : () => unawaited(rename(group.title)),
              tooltip: l10n.groupRename,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: switch (page) {
        // Out of the group: what was shown no longer holds.
        AsyncValue(error: NotFoundFailure()) => _Message(text: l10n.groupGone),
        AsyncValue(:final value?) => RefreshIndicator(
          onRefresh: ref.read(provider.notifier).refresh,
          child: _members(value),
        ),
        AsyncValue(:final error?) => _Message(
          text: failureMessage(context, error),
          retry: () => ref.invalidate(provider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _members(GroupPage page) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final admin = page.group.isAdmin;
    final accepted = [
      for (final member in page.members)
        if (member.status == MembershipStatus.accepted) member,
    ];
    final pending = [
      for (final member in page.members)
        if (member.status == MembershipStatus.pending) member,
    ];
    GroupMemberTile tile(EventMember member) {
      final isMe = member.userId == widget.userId;
      return GroupMemberTile(
        member: member,
        isMe: isMe,
        onTap: isMe ? null : () => widget.onOpenProfile(member.userId),
        onRemove: !admin || isMe || busy
            ? null
            : () => unawaited(remove(member)),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        if (admin)
          ListTile(
            enabled: !busy,
            leading: const Icon(Icons.person_add_alt),
            title: Text(l10n.groupInviteFriends),
            onTap: () => unawaited(invite(page.members)),
          ),
        _Header(l10n.groupMemberCount(accepted.length)),
        ...accepted.map(tile),
        if (pending.isNotEmpty) ...[
          _Header(l10n.groupPendingHeader),
          ...pending.map(tile),
        ],
        Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton.icon(
            onPressed: busy ? null : () => unawaited(leave(page)),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            icon: const Icon(Icons.logout),
            label: Text(l10n.groupLeave),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// In place of the page: why it cannot show, and maybe a retry.
class _Message extends StatelessWidget {
  const _Message({required this.text, this.retry});

  final String text;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 20,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (retry != null)
              FilledButton(
                onPressed: retry,
                child: Text(AppLocalizations.of(context).retry),
              ),
          ],
        ),
      ),
    );
  }
}
