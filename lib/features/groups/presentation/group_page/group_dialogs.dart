import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/widgets/limited_text_decoration.dart';
import 'package:evasion/features/groups/domain/private_group.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Asks to confirm something that cannot be undone. True once confirmed.
Future<bool> confirmGroupChange(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(AppLocalizations.of(context).cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Asks the new name of a group, now [current]. Null when cancelled.
Future<String?> askGroupTitle(BuildContext context, String current) =>
    showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(current: current),
    );

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current});

  final String current;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _title = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final changed =
        isValidGroupTitle(_title.text) && _title.text.trim() != widget.current;
    return AlertDialog(
      title: Text(l10n.groupRename),
      content: TextField(
        controller: _title,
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
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: changed
              ? () => Navigator.pop(context, _title.text.trim())
              : null,
          child: Text(l10n.groupRenameSave),
        ),
      ],
    );
  }
}
