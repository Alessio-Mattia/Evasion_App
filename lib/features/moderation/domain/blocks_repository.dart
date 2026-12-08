import 'package:evasion/features/moderation/domain/blocked_person.dart';

/// Blocking people. A blocked person disappears for the user, and the user
/// for them, everywhere: map, crossings, profiles, private messages. Inside
/// an event or a group both are in, they still see each other's messages
/// (the app may fold them). The blocked person is never told. Every method
/// throws an `AppFailure` on error.
abstract interface class BlocksRepository {
  /// Blocks [userId]: their friendship ends at once. Blocking again, or an
  /// id that belongs to nobody, does nothing and fails not: the server never
  /// tells whether an id is an account. Fails with `InvalidInputFailure`
  /// for the user themselves.
  Future<void> block(String userId);

  /// Unblocks [userId], if the user blocked them. Their friendship does not
  /// come back: meeting again and scanning a QR code does.
  Future<void> unblock(String userId);

  /// The people the user blocked, the latest first.
  Future<List<BlockedPerson>> fetchBlocked();
}
