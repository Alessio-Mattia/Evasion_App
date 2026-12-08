import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/chat/domain/messages_repository.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Where the user writes: up to 5 lines, a counter near the limit, and the
/// one green action of the screen, sending. A text that fails to send stays.
class Composer extends StatefulWidget {
  const Composer({required this.onSend, super.key});

  /// Returns why it failed, if it did.
  final Future<AppFailure?> Function(String body) onSend;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final sent = _text.text;
    setState(() => _sending = true);
    final failure = await widget.onSend(sent);
    if (!mounted) return;
    setState(() => _sending = false);
    if (failure != null) {
      showFailureSnackBar(context, failure);
      return;
    }
    // Only the text sent goes: what the user typed meanwhile stays.
    final now = _text.text;
    if (now == sent) {
      _text.clear();
    } else if (now.startsWith(sent)) {
      _text.text = now.substring(sent.length).trimLeft();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final length = _text.text.trim().runes.length;
    const max = BusinessRules.messageMaxLength;
    final nearLimit = length > max * 0.9;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: l10n.conversationInputHint,
                  counterText: nearLimit
                      ? l10n.lengthCounter(length, max)
                      : null,
                  counterStyle: length > max
                      ? TextStyle(color: theme.colorScheme.error)
                      : null,
                ),
              ),
            ),
            IconButton.filled(
              tooltip: l10n.conversationSend,
              onPressed: !_sending && isValidMessageBody(_text.text)
                  ? () => unawaited(_send())
                  : null,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

/// In place of the composer, once the user can no longer write.
class ClosedComposer extends StatelessWidget {
  const ClosedComposer(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
