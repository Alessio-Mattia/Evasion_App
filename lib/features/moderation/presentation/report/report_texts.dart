import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';

/// The title of the sheet reporting a [target].
String reportTitle(AppLocalizations l10n, ReportTarget target) =>
    switch (target) {
      ReportTarget.profile => l10n.reportTitleProfile,
      ReportTarget.post => l10n.reportTitlePost,
      ReportTarget.message => l10n.reportTitleMessage,
      ReportTarget.group => l10n.reportTitleEvent,
    };

/// How [reason] reads in the list of reasons.
String reportReasonLabel(AppLocalizations l10n, ReportReason reason) =>
    switch (reason) {
      ReportReason.inappropriate => l10n.reportReasonInappropriate,
      ReportReason.harassment => l10n.reportReasonHarassment,
      ReportReason.fakeProfile => l10n.reportReasonFakeProfile,
      ReportReason.spam => l10n.reportReasonSpam,
      ReportReason.minor => l10n.reportReasonMinor,
      ReportReason.dangerous => l10n.reportReasonDangerous,
      ReportReason.other => l10n.reportReasonOther,
    };
