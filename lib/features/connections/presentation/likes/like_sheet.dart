import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/core/widgets/limited_text_decoration.dart';
import 'package:evasion/features/connections/domain/likes_repository.dart';
import 'package:evasion/features/connections/presentation/likes/like_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Says what liking [userId], named [name], does, then likes them once the
/// user confirms, with an optional message. With [isLiked], only changes the
/// [message] of the like. Returns whether it made a match.
Future<bool> showLikeSheet(
  BuildContext context, {
  required String userId,
  required String name,
  bool isLiked = false,
  String? message,
}) async {
  final matched = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // A drag would close the sheet while sending, past its PopScope.
    enableDrag: false,
    builder: (context) => _LikeSheet(
      userId: userId,
      name: name,
      isLiked: isLiked,
      message: message,
    ),
  );
  return matched ?? false;
}

class _LikeSheet extends ConsumerStatefulWidget {
  const _LikeSheet({
    required this.userId,
    required this.name,
    required this.isLiked,
    required this.message,
  });

  final String userId;
  final String name;
  final bool isLiked;
  final String? message;

  @override
  ConsumerState<_LikeSheet> createState() => _LikeSheetState();
}

class _LikeSheetState extends ConsumerState<_LikeSheet> {
  late final _message = TextEditingController(text: widget.message);
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final (:matched, :failure) = await ref
        .read(likeControllerProvider(widget.userId).notifier)
        .like(_message.text);
    if (!mounted) return;
    if (failure == null) {
      // Only the sheet itself: never the page under it.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop(matched);
      }
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      _sending = false;
      _error = switch (failure) {
        LimitReachedFailure() => l10n.likeCooldown(
          BusinessRules.likeCooldownAfterRemoval.inDays,
        ),
        PermissionDeniedFailure() => l10n.likeNotFriend,
        _ => failureMessage(context, failure),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final error = _error;

    // While sending, the sheet stays: its answer decides what follows.
    return PopScope(
      canPop: !_sending,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          24,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              widget.isLiked
                  ? l10n.likeEditMessage
                  : l10n.likeSheetTitle(widget.name),
              style: theme.textTheme.titleLarge,
            ),
            if (widget.isLiked)
              Text(l10n.likeEditBody(widget.name))
            else ...[
              Text(l10n.likeSheetSecret(widget.name)),
              Text(
                l10n.likeSheetMinimumTime(BusinessRules.likeMinimumTime.inDays),
              ),
            ],
            TextField(
              controller: _message,
              enabled: !_sending,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: limitedTextDecoration(
                context,
                label: l10n.likeMessageLabel,
                text: _message.text,
                max: BusinessRules.likeMessageMaxLength,
              ),
            ),
            if (error != null)
              Text(error, style: TextStyle(color: theme.colorScheme.error)),
            FilledButton(
              onPressed: !_sending && isValidLikeMessage(_message.text)
                  ? () => unawaited(_send())
                  : null,
              child: _sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(widget.isLiked ? l10n.likeEditSave : l10n.likeConfirm),
            ),
            TextButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              child: Text(l10n.cancel),
            ),
          ],
        ),
      ),
    );
  }
}
