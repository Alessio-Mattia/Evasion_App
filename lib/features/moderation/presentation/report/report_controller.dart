import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/data/supabase_moderation_repository.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'report_controller.g.dart';

/// Sends a report. The state is loading while it goes.
@riverpod
class ReportController extends _$ReportController {
  @override
  FutureOr<void> build() {}

  /// Reports [targetId], a [target], for [reason]. Returns why it failed,
  /// if it did.
  Future<AppFailure?> send({
    required ReportTarget target,
    required String targetId,
    required ReportReason reason,
    String? details,
  }) async {
    if (state.isLoading) return null;
    state = const AsyncLoading();
    AppFailure? failure;
    try {
      await ref
          .read(moderationRepositoryProvider)
          .report(
            target: target,
            targetId: targetId,
            reason: reason,
            details: details,
          );
    } on AppFailure catch (error) {
      failure = error;
    }
    if (ref.mounted) state = const AsyncData(null);
    return failure;
  }
}
