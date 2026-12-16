import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/domain/moderation_repository.dart';
import 'package:evasion/features/moderation/domain/report.dart';

/// A report sent to [FakeModerationRepository].
typedef SentReport = ({
  ReportTarget target,
  String targetId,
  ReportReason reason,
  String? details,
});

/// Records the reports, for tests of controllers and screens. Like the
/// server, it refuses details too long and ignores a second report of the
/// same thing.
class FakeModerationRepository implements ModerationRepository {
  /// The reports sent, in order, details trimmed.
  final List<SentReport> reports = [];

  /// Set to make the next calls fail, for example with `NotFoundFailure`.
  AppFailure? failure;

  /// Set to make each report take that long, like a slow network.
  Duration? delay;

  @override
  Future<void> report({
    required ReportTarget target,
    required String targetId,
    required ReportReason reason,
    String? details,
  }) async {
    if (delay case final delay?) await Future<void>.delayed(delay);
    if (failure case final failure?) throw failure;
    if (!isValidReportDetails(details)) throw const InvalidInputFailure();
    final already = reports.any(
      (sent) => sent.target == target && sent.targetId == targetId,
    );
    if (already) return;
    final trimmed = details?.trim();
    reports.add((
      target: target,
      targetId: targetId,
      reason: reason,
      details: trimmed == null || trimmed.isEmpty ? null : trimmed,
    ));
  }
}
