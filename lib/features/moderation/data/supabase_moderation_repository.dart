import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/errors/failure_mapper.dart';
import 'package:evasion/core/supabase/supabase_client_provider.dart';
import 'package:evasion/features/moderation/domain/moderation_repository.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_moderation_repository.g.dart';

@Riverpod(keepAlive: true)
ModerationRepository moderationRepository(Ref ref) =>
    SupabaseModerationRepository(ref.watch(supabaseClientProvider));

/// Reports through `report_content`, which checks that the user sees what
/// they report and hides it for them.
class SupabaseModerationRepository implements ModerationRepository {
  SupabaseModerationRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> report({
    required ReportTarget target,
    required String targetId,
    required ReportReason reason,
    String? details,
  }) => guard(() async {
    if (!isValidReportDetails(details)) throw const InvalidInputFailure();
    final trimmed = details?.trim();
    await _client.rpc<void>(
      'report_content',
      params: {
        'target_type': target.sqlName,
        'target_id': targetId,
        'reason': reason.sqlName,
        if (trimmed != null && trimmed.isNotEmpty) 'details': trimmed,
      },
    );
  });
}
