import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:evasion/features/groups/presentation/invitations/group_invitation_card.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The invitations to private groups waiting for an answer, above the
/// private conversations. Nothing without any.
class GroupInvitations extends ConsumerStatefulWidget {
  const GroupInvitations({required this.onAccepted, super.key});

  /// Provided by the router, which knows the conversations: opens the chat
  /// of the group just joined, or nothing when it is not known yet.
  final Future<void> Function(String? conversationId) onAccepted;

  @override
  ConsumerState<GroupInvitations> createState() => _GroupInvitationsState();
}

class _GroupInvitationsState extends ConsumerState<GroupInvitations> {
  /// The invitations being answered.
  final Set<String> _answering = {};

  Future<void> _accept(PrivateGroup group) async {
    if (group.hasBlockedMember && !await _confirmBlocked(group)) return;
    setState(() => _answering.add(group.id));
    final (:conversationId, :failure) = await ref
        .read(groupsControllerProvider.notifier)
        .accept(group.id);
    if (!mounted) return;
    setState(() => _answering.remove(group.id));
    if (failure == null) {
      await widget.onAccepted(conversationId);
    } else {
      _showFailure(failure);
    }
  }

  Future<void> _decline(PrivateGroup group) async {
    setState(() => _answering.add(group.id));
    final failure = await ref
        .read(groupsControllerProvider.notifier)
        .decline(group.id);
    if (!mounted) return;
    setState(() => _answering.remove(group.id));
    if (failure != null) _showFailure(failure);
  }

  void _showFailure(AppFailure failure) {
    if (failure is NotFoundFailure) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).groupInvitationGone),
          ),
        );
    } else {
      showFailureSnackBar(context, failure);
    }
  }

  Future<bool> _confirmBlocked(PrivateGroup group) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.groupBlockedMemberTitle),
        content: Text(l10n.groupBlockedMemberBody(group.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.groupInvitationAccept),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final invitations = ref.watch(groupInvitationsProvider);
    if (invitations.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        spacing: 8,
        children: [
          for (final group in invitations)
            GroupInvitationCard(
              key: ValueKey(group.id),
              group: group,
              answering: _answering.contains(group.id),
              onAccept: () => unawaited(_accept(group)),
              onDecline: () => unawaited(_decline(group)),
            ),
        ],
      ),
    );
  }
}
