import 'package:evasion/features/chat/domain/chat_member.dart';
import 'package:evasion/features/chat/domain/conversation.dart';
import 'package:evasion/features/groups/data/supabase_events_repository.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/groups/domain/event.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// The members of the chat of [party], from the groups: joins the chat and
/// the groups, which do not know each other.
Future<List<ChatMember>> chatMembersOf(Ref ref, ConversationParty party) async {
  final members = switch (party) {
    EventParty(:final eventId) =>
      await ref.read(eventsRepositoryProvider).fetchMembers(eventId),
    GroupParty(:final groupId) =>
      await ref.read(groupsRepositoryProvider).fetchMembers(groupId),
    FriendParty() => const <EventMember>[],
  };
  return [
    for (final member in members)
      (
        userId: member.userId,
        displayName: member.displayName,
        avatarPath: member.avatarPath,
      ),
  ];
}
