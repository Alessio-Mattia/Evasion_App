import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:evasion/features/moderation/presentation/blocks/block_controllers.dart';
import 'package:evasion/features/moderation/presentation/blocks/blocked_person_tile.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The people the user blocked, the latest first, to unblock them.
class BlockedPeopleScreen extends ConsumerWidget {
  const BlockedPeopleScreen({this.onUnblocked, super.key});

  /// Provided by the router, so that the screens of other features show
  /// the person again.
  final VoidCallback? onUnblocked;

  Future<void> _unblock(
    BuildContext context,
    WidgetRef ref,
    BlockedPerson person,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.unblockTitle(blockedPersonName(context, person))),
        content: Text(l10n.unblockBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.unblockConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    final failure = await ref
        .read(blockedPeopleControllerProvider.notifier)
        .unblock(person.userId);
    if (failure == null) {
      onUnblocked?.call();
    } else if (context.mounted) {
      showFailureSnackBar(context, failure);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.blockedPeopleTitle)),
      body: switch (ref.watch(blockedPeopleControllerProvider)) {
        AsyncValue(value: final people?) when people.isEmpty => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(l10n.blockedPeopleEmpty, textAlign: TextAlign.center),
          ),
        ),
        AsyncValue(value: final people?) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final person in people)
              BlockedPersonTile(
                key: ValueKey(person.userId),
                person: person,
                onUnblock: () => _unblock(context, ref, person),
              ),
          ],
        ),
        AsyncValue(:final error?) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(failureMessage(context, error), textAlign: TextAlign.center),
              FilledButton(
                onPressed: () =>
                    ref.invalidate(blockedPeopleControllerProvider),
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
