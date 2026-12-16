import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/moderation/data/supabase_moderation_repository.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/moderation/presentation/report/report_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_moderation_repository.dart';

void main() {
  late FakeModerationRepository moderation;
  late ProviderContainer container;

  setUp(() {
    moderation = FakeModerationRepository();
    container = ProviderContainer(
      overrides: [moderationRepositoryProvider.overrideWithValue(moderation)],
    );
    addTearDown(container.dispose);
    container.listen(reportControllerProvider, (_, _) {});
  });

  Future<AppFailure?> send() => container
      .read(reportControllerProvider.notifier)
      .send(
        target: ReportTarget.post,
        targetId: 'post-1',
        reason: ReportReason.spam,
        details: '  Une pub  ',
      );

  test('sends the report', () async {
    expect(await send(), isNull);

    expect(moderation.reports.single, (
      target: ReportTarget.post,
      targetId: 'post-1',
      reason: ReportReason.spam,
      details: 'Une pub',
    ));
    expect(container.read(reportControllerProvider).isLoading, isFalse);
  });

  test('a report refused says why', () async {
    moderation.failure = const LimitReachedFailure();

    expect(await send(), isA<LimitReachedFailure>());
    expect(moderation.reports, isEmpty);
    expect(container.read(reportControllerProvider).isLoading, isFalse);
  });
}
