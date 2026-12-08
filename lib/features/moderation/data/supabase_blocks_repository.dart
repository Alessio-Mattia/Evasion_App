import 'package:evasion/core/errors/failure_mapper.dart';
import 'package:evasion/core/supabase/supabase_client_provider.dart';
import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:evasion/features/moderation/domain/blocks_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_blocks_repository.g.dart';

@Riverpod(keepAlive: true)
BlocksRepository blocksRepository(Ref ref) =>
    SupabaseBlocksRepository(ref.watch(supabaseClientProvider));

/// Blocks through `block_user`, `unblock_user` and `my_blocked_people`: the
/// table itself is not written from the app.
class SupabaseBlocksRepository implements BlocksRepository {
  SupabaseBlocksRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> block(String userId) =>
      guard(() => _client.rpc<void>('block_user', params: {'user_id': userId}));

  @override
  Future<void> unblock(String userId) => guard(
    () => _client.rpc<void>('unblock_user', params: {'user_id': userId}),
  );

  @override
  Future<List<BlockedPerson>> fetchBlocked() => guard(() async {
    final rows = await _client.rpc<List<dynamic>>('my_blocked_people');
    // Already sorted by the server, the latest first.
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        ?blockedPersonFromRow(row),
    ];
  });
}
