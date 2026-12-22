import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Creates a private group, shown on the private tab only.
class NewGroupButton extends StatelessWidget {
  const NewGroupButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tabs = DefaultTabController.of(context);
    return ListenableBuilder(
      listenable: tabs,
      builder: (context, _) => tabs.index != 0
          ? const SizedBox.shrink()
          : FloatingActionButton(
              // Another tab has its own round button.
              heroTag: null,
              onPressed: onPressed,
              tooltip: AppLocalizations.of(context).groupNew,
              child: const Icon(Icons.group_add_outlined),
            ),
    );
  }
}

/// A tab and its unread messages, if any.
class CountedTab extends StatelessWidget {
  const CountedTab({required this.label, required this.count, super.key});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text(label),
          if (count > 0)
            Semantics(
              label: AppLocalizations.of(context).unreadMessages(count),
              child: ExcludeSemantics(
                child: Badge(label: Text(count > 99 ? '99+' : '$count')),
              ),
            ),
        ],
      ),
    );
  }
}
