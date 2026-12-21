import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Asks to confirm [action], such as cancelling a match, then does it. The
/// dialog stays meanwhile, and closes with what [action] returns: why it
/// failed, if it did.
Future<AppFailure?> showLikeConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  required Future<AppFailure?> Function() action,
}) => showDialog<AppFailure>(
  context: context,
  builder: (context) => _LikeConfirmDialog(
    title: title,
    body: body,
    confirm: confirm,
    action: action,
  ),
);

class _LikeConfirmDialog extends StatefulWidget {
  const _LikeConfirmDialog({
    required this.title,
    required this.body,
    required this.confirm,
    required this.action,
  });

  final String title;
  final String body;
  final String confirm;
  final Future<AppFailure?> Function() action;

  @override
  State<_LikeConfirmDialog> createState() => _LikeConfirmDialogState();
}

class _LikeConfirmDialogState extends State<_LikeConfirmDialog> {
  bool _acting = false;

  Future<void> _act() async {
    setState(() => _acting = true);
    final failure = await widget.action();
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_acting,
      child: AlertDialog(
        title: Text(widget.title),
        content: SingleChildScrollView(child: Text(widget.body)),
        actions: [
          TextButton(
            onPressed: _acting ? null : () => Navigator.of(context).pop(),
            child: Text(AppLocalizations.of(context).likeKeep),
          ),
          TextButton(
            onPressed: _acting ? null : () => unawaited(_act()),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: _acting
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(widget.confirm),
          ),
        ],
      ),
    );
  }
}
