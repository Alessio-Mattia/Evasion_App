import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// The top bar while a message is selected: what the user can do with it.
/// [onDelete] is for their own messages, [onReport] for the others'.
class MessageActionsBar extends StatelessWidget implements PreferredSizeWidget {
  const MessageActionsBar({
    required this.onClose,
    this.onDelete,
    this.onReport,
    super.key,
  });

  final VoidCallback onClose;
  final VoidCallback? onDelete;
  final VoidCallback? onReport;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: l10n.conversationUnselect,
        onPressed: onClose,
      ),
      actions: [
        if (onDelete case final onDelete?)
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: l10n.conversationDelete,
            onPressed: onDelete,
          ),
        if (onReport case final onReport?)
          IconButton(
            icon: const Icon(Icons.outlined_flag),
            tooltip: l10n.reportAction,
            onPressed: onReport,
          ),
      ],
    );
  }
}

/// Asks whether to delete a message of the user, for everyone.
Future<bool> confirmMessageDeletion(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.conversationDeleteTitle),
      content: Text(l10n.conversationDeleteBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.conversationDelete),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
