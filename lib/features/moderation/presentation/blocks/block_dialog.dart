import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/moderation/presentation/blocks/block_controllers.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks whether to block [userId], named [name], saying what it does, then
/// blocks them. Returns whether they are blocked. The dialog stays while
/// blocking, and says why it failed, if it did.
Future<bool> showBlockDialog(
  BuildContext context, {
  required String userId,
  required String name,
}) async {
  final blocked = await showDialog<bool>(
    context: context,
    builder: (context) => _BlockDialog(userId: userId, name: name),
  );
  return blocked ?? false;
}

class _BlockDialog extends ConsumerStatefulWidget {
  const _BlockDialog({required this.userId, required this.name});

  final String userId;
  final String name;

  @override
  ConsumerState<_BlockDialog> createState() => _BlockDialogState();
}

class _BlockDialogState extends ConsumerState<_BlockDialog> {
  Object? _failure;

  Future<void> _block() async {
    setState(() => _failure = null);
    final failure = await ref
        .read(blockControllerProvider.notifier)
        .block(widget.userId);
    if (!mounted) return;
    if (failure != null) {
      setState(() => _failure = failure);
    } else if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final blocking = ref.watch(blockControllerProvider).isLoading;
    final failure = _failure;

    return PopScope(
      // Neither back nor a tap outside leaves while blocking: the result
      // would be lost.
      canPop: !blocking,
      child: AlertDialog(
        title: Text(l10n.blockTitle(widget.name)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(l10n.blockBody),
              if (failure != null)
                Text(
                  failureMessage(context, failure),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: blocking ? null : () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: blocking ? null : _block,
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            child: blocking
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.blockConfirm),
          ),
        ],
      ),
    );
  }
}
