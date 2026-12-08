import 'package:freezed_annotation/freezed_annotation.dart';

part 'blocked_person.freezed.dart';

/// Someone the signed-in user blocked, to unblock them. Only a name: their
/// photo stays hidden while they are blocked. Never the people who blocked
/// the user.
@freezed
abstract class BlockedPerson with _$BlockedPerson {
  const factory BlockedPerson({
    required String userId,
    required DateTime blockedAt,

    /// Null for a profile never completed.
    String? displayName,
  }) = _BlockedPerson;
}

/// Reads a row of `my_blocked_people`, or returns null for one this version
/// of the app cannot read.
BlockedPerson? blockedPersonFromRow(Map<String, dynamic> row) {
  final userId = row['user_id'];
  final blockedAt = DateTime.tryParse(row['blocked_at'] as String? ?? '');
  if (userId is! String || blockedAt == null) return null;
  return BlockedPerson(
    userId: userId,
    blockedAt: blockedAt,
    displayName: row['display_name'] as String?,
  );
}
