import 'package:evasion/features/connections/domain/like.dart';
import 'package:evasion/features/connections/presentation/likes/like_message.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Tells the user about [match], just made, with the friend's message.
/// Returns whether they want to write to them.
Future<bool> showMatchDialog(BuildContext context, MatchedFriend match) async {
  final write = await showDialog<bool>(
    context: context,
    builder: (context) => _MatchDialog(match: match),
  );
  return write ?? false;
}

class _MatchDialog extends StatelessWidget {
  const _MatchDialog({required this.match});

  final MatchedFriend match;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      icon: Icon(
        Icons.favorite,
        size: 40,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: Text(l10n.matchTitle, textAlign: TextAlign.center),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text(
              l10n.matchBody(match.displayName),
              textAlign: TextAlign.center,
            ),
            if (match.theirMessage case final message?)
              LikeMessage(
                label: l10n.matchTheirMessage(match.displayName),
                message: message,
              ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.matchWrite),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.matchLater),
            ),
          ],
        ),
      ),
    );
  }
}
