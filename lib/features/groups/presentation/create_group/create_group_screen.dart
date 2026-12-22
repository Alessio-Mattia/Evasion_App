import 'dart:async';

import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/core/widgets/limited_text_decoration.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Creates a private group: its name, and the friends invited, possibly
/// none.
class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({required this.onCreated, super.key});

  /// Provided by the router, which knows the conversations: opens the chat
  /// of the group, or the messages when it is not known yet.
  final Future<void> Function(String? conversationId) onCreated;

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final _title = TextEditingController();
  List<String> _friendIds = const [];
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool get _tooMany =>
      _friendIds.length + 1 > BusinessRules.privateGroupMembersMax;

  Future<void> _chooseFriends() async {
    final ids = await context.push<List<String>>(
      AppRoutes.newGroupFriends,
      extra: _friendIds,
    );
    if (ids != null && mounted) setState(() => _friendIds = ids);
  }

  Future<void> _create() async {
    setState(() {
      _creating = true;
      _error = null;
    });
    final (:conversationId, :failure) = await ref
        .read(groupsControllerProvider.notifier)
        .create(_title.text, _friendIds);
    if (!mounted) return;
    if (failure == null) {
      await widget.onCreated(conversationId);
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      _creating = false;
      _error = switch (failure) {
        LimitReachedFailure() => l10n.groupCreateLimit(
          BusinessRules.privateGroupsMax,
        ),
        PermissionDeniedFailure() => l10n.groupFriendsChanged,
        _ => failureMessage(context, failure),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    // Kept while creating: the chat of the new group comes from its list.
    ref.watch(groupsControllerProvider);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final error = _tooMany
        ? l10n.groupMembersLimit(BusinessRules.privateGroupMembersMax)
        : _error;
    final canCreate = !_creating && !_tooMany && isValidGroupTitle(_title.text);

    return PopScope(
      // While creating, the screen stays: its answer decides what follows.
      canPop: !_creating,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.groupCreateTitle)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _title,
              enabled: !_creating,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: limitedTextDecoration(
                context,
                label: l10n.groupTitleLabel,
                text: _title.text,
                max: BusinessRules.groupTitleMaxLength,
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: !_creating,
              leading: const Icon(Icons.person_add_alt),
              title: Text(l10n.groupInviteFriends),
              subtitle: Text(l10n.groupInvitedCount(_friendIds.length)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(_chooseFriends()),
            ),
            Text(
              l10n.groupCreateHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 16),
              Text(error, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: canCreate ? () => unawaited(_create()) : null,
              child: _creating
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.groupCreateAction),
            ),
          ),
        ),
      ),
    );
  }
}
