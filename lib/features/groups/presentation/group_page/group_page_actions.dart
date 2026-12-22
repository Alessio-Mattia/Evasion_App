import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:evasion/features/groups/presentation/group_page/group_dialogs.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_controller.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_screen.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the page of a group does: each change asks first when it cannot be
/// undone, then says how it went. One change at a time.
mixin GroupPageActions on ConsumerState<GroupPageScreen> {
  /// While a change is sent: the buttons wait.
  bool busy = false;

  GroupPageController get _controller =>
      ref.read(groupPageControllerProvider(widget.groupId).notifier);

  Future<void> rename(String current) async {
    final title = await askGroupTitle(context, current);
    if (title == null || !mounted) return;
    if (await _send(() => _controller.rename(title))) {
      await widget.onChanged();
    }
  }

  Future<void> invite(List<EventMember> members) async {
    final ids = await widget.onChooseFriends([
      for (final member in members) member.userId,
    ]);
    if (ids == null || ids.isEmpty || !mounted) return;
    if (await _send(() => _controller.invite(ids)) && mounted) {
      _say(AppLocalizations.of(context).groupInvitationsSent(ids.length));
    }
  }

  Future<void> remove(EventMember member) async {
    final l10n = AppLocalizations.of(context);
    // An invitation is cancelled without asking: it can be sent again.
    if (member.status == MembershipStatus.accepted &&
        !await confirmGroupChange(
          context,
          title: l10n.groupRemoveTitle(member.displayName),
          body: l10n.groupRemoveBody(member.displayName),
          confirm: l10n.groupRemoveConfirm,
        )) {
      return;
    }
    await _send(() => _controller.remove(member.userId));
  }

  Future<void> leave(GroupPage page) async {
    final l10n = AppLocalizations.of(context);
    final next = page.group.isAdmin
        ? nextAdminOf(page.members, widget.userId)
        : null;
    final body = [
      l10n.groupLeaveBody,
      if (page.group.isAdmin)
        next == null
            ? l10n.groupLeaveLast
            : l10n.groupLeaveNextAdmin(next.displayName),
    ].join('\n\n');
    if (!await confirmGroupChange(
      context,
      title: l10n.groupLeaveTitle(page.group.title),
      body: body,
      confirm: l10n.groupLeaveConfirm,
    )) {
      return;
    }
    if (await _send(_controller.leave)) await widget.onLeft();
  }

  /// Sends [change]; true once it worked, otherwise says why.
  Future<bool> _send(Future<AppFailure?> Function() change) async {
    if (!mounted) return false;
    setState(() => busy = true);
    final failure = await change();
    if (!mounted) return false;
    setState(() => busy = false);
    if (failure == null) return true;
    final l10n = AppLocalizations.of(context);
    switch (failure) {
      case LimitReachedFailure():
        _say(l10n.groupMembersLimit(BusinessRules.privateGroupMembersMax));
      case PermissionDeniedFailure():
        _say(l10n.groupFriendsChanged);
      // No longer there, or no longer the admin: the page now shows it.
      case NotFoundFailure():
        break;
      default:
        showFailureSnackBar(context, failure);
    }
    return false;
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}
