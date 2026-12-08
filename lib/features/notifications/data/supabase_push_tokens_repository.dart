import 'package:evasion/core/errors/failure_mapper.dart';
import 'package:evasion/core/supabase/supabase_client_provider.dart';
import 'package:evasion/features/notifications/domain/push_tokens_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_push_tokens_repository.g.dart';

@Riverpod(keepAlive: true)
PushTokensRepository pushTokensRepository(Ref ref) =>
    SupabasePushTokensRepository(ref.watch(supabaseClientProvider));

/// Registers devices through `register_push_token` and
/// `unregister_push_token`: the app never reads `push_tokens`.
class SupabasePushTokensRepository implements PushTokensRepository {
  SupabasePushTokensRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> register(String token, PushPlatform platform) => guard(
    () => _client.rpc<void>(
      'register_push_token',
      params: {'token': token, 'platform': platform.sqlName},
    ),
  );

  @override
  Future<void> unregister(String token) => guard(
    () => _client.rpc<void>('unregister_push_token', params: {'token': token}),
  );
}
