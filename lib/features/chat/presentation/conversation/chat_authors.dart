import 'dart:async';

import 'package:evasion/features/chat/domain/chat_member.dart';
import 'package:evasion/features/chat/domain/message.dart';

/// What signs a message in the chat of a group or an event.
sealed class AuthorLabel {
  const AuthorLabel();
}

/// A member: their name.
final class AuthorName extends AuthorLabel {
  const AuthorName(this.name);

  final String name;
}

/// Checked: no longer a member.
final class FormerAuthor extends AuthorLabel {
  const FormerAuthor();
}

/// Who wrote in the chat of a group or an event. The members are loaded when
/// the chat opens, and again when someone not among them writes, since
/// people join while the chat is open. Someone is a former participant only
/// once a load succeeded without them; until then, and after a failure,
/// nothing signs their messages.
class ChatAuthors {
  ChatAuthors({required this.load, required this.me, required this.onChanged});

  /// Loads the members of the chat.
  final Future<List<ChatMember>> Function() load;

  /// Called once new names are known, to show them.
  final void Function() onChanged;

  /// The signed-in user, whose own messages are not signed.
  final String me;

  final Map<String, ChatMember> _members = {};

  /// Senders looked for in a load, so that a real former participant does
  /// not make the members load again with each message.
  final Set<String> _sought = {};
  final Set<String> _former = {};
  bool _tried = false;
  bool _loading = false;
  DateTime? _loadedAt;

  /// The messages seen while a load went on: looked at again after it.
  List<Message>? _seenMeanwhile;

  /// The label of a message of [senderId], or null while unknown.
  AuthorLabel? labelOf(String senderId) {
    if (_members[senderId] case final member?) {
      return AuthorName(member.displayName);
    }
    return _former.contains(senderId) ? const FormerAuthor() : null;
  }

  /// Looks at the messages shown: loads the members the first time, and
  /// again when one of them comes from someone unknown, or from a former
  /// participant who wrote since the last load (they may have come back).
  void see(List<Message> messages) {
    if (_loading) {
      _seenMeanwhile = messages;
      return;
    }
    final unknown = <String>{
      for (final message in messages)
        if (message.senderId != me &&
            !_members.containsKey(message.senderId) &&
            (!_sought.contains(message.senderId) || _wroteSinceLoad(message)))
          message.senderId,
    };
    if (_tried && unknown.isEmpty) return;
    _tried = true;
    _sought.addAll(unknown);
    unawaited(_reload());
  }

  bool _wroteSinceLoad(Message message) {
    final loadedAt = _loadedAt;
    return _former.contains(message.senderId) &&
        loadedAt != null &&
        message.sentAt.isAfter(loadedAt);
  }

  Future<void> _reload() async {
    _loading = true;
    try {
      final startedAt = DateTime.now();
      final members = await load();
      _members
        ..clear()
        ..addAll({for (final member in members) member.userId: member});
      _former
        ..clear()
        ..addAll(_sought.where((id) => !_members.containsKey(id)));
      _loadedAt = startedAt;
      onChanged();
    } on Object {
      // Nothing signs them yet; the next unknown sender tries again.
    } finally {
      _loading = false;
      if (_seenMeanwhile case final messages?) {
        _seenMeanwhile = null;
        see(messages);
      }
    }
  }
}
