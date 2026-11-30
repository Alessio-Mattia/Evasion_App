import 'package:evasion/features/moderation/domain/report.dart';

/// Reports profiles, posts and messages to the moderators, who review them
/// outside the app. Every method throws an `AppFailure` on error.
abstract interface class ModerationRepository {
  /// Reports [targetId], a [target], for [reason], with optional [details].
  /// A reported post or message disappears for the user at once (reload
  /// it); a reported profile does not: offer to block the person instead.
  /// Reporting the same thing again does nothing. The user never learns
  /// what the moderators decide.
  ///
  /// Fails with:
  /// - `InvalidInputFailure`, without calling the server, for details too
  ///   long (see `isValidReportDetails`), and for the user's own content;
  /// - `NotFoundFailure` when the user cannot see it, or it is gone;
  /// - `LimitReachedFailure` over `BusinessRules.reportsPerDayMax` reports
  ///   in 24 hours;
  /// - `PermissionDeniedFailure` for an incomplete profile.
  Future<void> report({
    required ReportTarget target,
    required String targetId,
    required ReportReason reason,
    String? details,
  });
}
