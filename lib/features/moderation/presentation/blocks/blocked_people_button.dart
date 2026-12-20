import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Opens the list of the people the user blocked, from the settings.
class BlockedPeopleButton extends StatelessWidget {
  const BlockedPeopleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.block),
      title: Text(AppLocalizations.of(context).blockedPeopleTitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.blockedPeople),
    );
  }
}
