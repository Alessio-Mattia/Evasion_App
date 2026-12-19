import 'package:evasion/features/moderation/domain/blocked_person.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Someone the user blocked: their initials (their photo stays hidden), their
/// name, since when, and a button to unblock them.
class BlockedPersonTile extends StatelessWidget {
  const BlockedPersonTile({
    required this.person,
    required this.onUnblock,
    super.key,
  });

  final BlockedPerson person;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name = blockedPersonName(context, person);
    final date = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(person.blockedAt.toLocal());
    return ListTile(
      leading: CircleAvatar(child: Text(_initials(person.displayName))),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(l10n.blockedSince(date)),
      trailing: TextButton(
        onPressed: onUnblock,
        child: Text(l10n.unblockAction),
      ),
    );
  }
}

/// The name of [person], or a word saying they never completed their
/// profile.
String blockedPersonName(BuildContext context, BlockedPerson person) =>
    person.displayName ?? AppLocalizations.of(context).blockedPersonUnnamed;

/// The first letters of the first two words of [name], in capitals.
String _initials(String? name) {
  final words = (name ?? '').trim().split(RegExp(r'\s+'));
  return words
      .where((word) => word.isNotEmpty)
      .take(2)
      .map((word) => word.characters.first.toUpperCase())
      .join();
}
