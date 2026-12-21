import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'blocked_user_ids.g.dart';

/// The ids of the people the signed-in user blocked, for features that
/// must not depend on moderation, such as the chat folding their messages
/// in groups and events. Nobody by default: the app plugs in moderation.
///
/// Disposed once nothing watches it, so that the next account to sign in
/// never starts from the previous one's blocks.
@riverpod
Future<Set<String>> blockedUserIds(Ref ref) async => const {};
