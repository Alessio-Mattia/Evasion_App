import 'dart:async';

import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/moderation/presentation/report/report_controller.dart';
import 'package:evasion/features/moderation/presentation/report/report_texts.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks why [targetId], a [target], is reported, then reports it. Returns
/// whether it was reported: a post or a message then disappears for the
/// user. Thanks them once sent.
Future<bool> showReportSheet(
  BuildContext context, {
  required ReportTarget target,
  required String targetId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final thanks = AppLocalizations.of(context).reportSent;
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // A drag would close the sheet while sending, past its PopScope.
    enableDrag: false,
    builder: (context) => ReportSheet(target: target, targetId: targetId),
  );
  if (sent ?? false) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(thanks)));
    return true;
  }
  return false;
}

/// The reasons to report something, optional details, and the button that
/// sends the report. Pops `true` once sent.
class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({required this.target, required this.targetId, super.key});

  final ReportTarget target;
  final String targetId;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  final _details = TextEditingController();
  ReportReason? _reason;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send(ReportReason reason) async {
    final failure = await ref
        .read(reportControllerProvider.notifier)
        .send(
          target: widget.target,
          targetId: widget.targetId,
          reason: reason,
          details: _details.text,
        );
    if (!mounted) return;
    if (failure == null) {
      // Only the sheet itself: never the page under it.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop(true);
      }
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(
      () => _error = switch (failure) {
        LimitReachedFailure() => l10n.reportLimitReached,
        NotFoundFailure() => l10n.reportGone,
        _ => failureMessage(context, failure),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final sending = ref.watch(reportControllerProvider).isLoading;
    final reason = _reason;
    final canSend =
        reason != null && !sending && isValidReportDetails(_details.text);
    final error = _error;

    // While sending, the sheet stays: its answer decides what follows.
    return PopScope(
      canPop: !sending,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(
                reportTitle(l10n, widget.target),
                style: theme.textTheme.titleLarge,
              ),
              Text(
                l10n.reportPrivacy,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              RadioGroup<ReportReason>(
                groupValue: reason,
                onChanged: (choice) => setState(() => _reason = choice),
                child: Column(
                  children: [
                    for (final choice in reportReasonsFor(widget.target))
                      RadioListTile(
                        value: choice,
                        enabled: !sending,
                        title: Text(reportReasonLabel(l10n, choice)),
                        contentPadding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
              TextField(
                controller: _details,
                enabled: !sending,
                minLines: 2,
                maxLines: 4,
                maxLength: BusinessRules.reportDetailsMaxLength,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: l10n.reportDetailsHint),
              ),
              if (error != null)
                Text(
                  error,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              FilledButton(
                onPressed: canSend ? () => unawaited(_send(reason)) : null,
                child: sending
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.reportSend),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
