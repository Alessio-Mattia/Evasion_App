import 'package:evasion/core/utils/short_time.dart';
import 'package:evasion/features/connections/domain/friend.dart';
import 'package:evasion/features/connections/presentation/friends/friend_identity.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// A person the user liked or matched with, the message on one line, if any,
/// and since when.
class LikeTile extends StatelessWidget {
  const LikeTile({
    required this.person,
    required this.since,
    required this.onTap,
    this.message,
    super.key,
  });

  final Friend person;
  final String? message;
  final DateTime since;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: FriendAvatar(friend: person),
      title: FriendName(friend: person),
      subtitle: switch (message) {
        final message? => Text(
          message.replaceAll(RegExp(r'\s+'), ' '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        null => null,
      },
      trailing: Text(
        shortTime(
          since,
          DateTime.now(),
          locale: Localizations.localeOf(context).toLanguageTag(),
          yesterday: AppLocalizations.of(context).timeYesterday,
        ),
        style: theme.textTheme.bodySmall?.copyWith(color: muted),
      ),
    );
  }
}
