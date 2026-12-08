import 'package:evasion/features/chat/domain/conversation.dart';

/// Someone writing in the chat of a group or an event, to sign their
/// messages.
typedef ChatMember = ({String userId, String displayName, String? avatarPath});

/// Loads the members of the chat of [party], a group or an event. Given by
/// the app, which knows the groups: this feature does not depend on them.
typedef ChatMembersLoader = Future<List<ChatMember>> Function(
  ConversationParty party,
);
