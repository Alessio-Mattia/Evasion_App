import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// A message in place of an empty list, with what the user can do. Still
/// scrollable, so that pulling refreshes it.
class MessagesEmpty extends StatelessWidget {
  const MessagesEmpty({required this.message, this.action, super.key});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 20,
                  children: [
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    ?action,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// No private conversation yet: friends are made by meeting in person.
class PrivateChatsEmpty extends StatelessWidget {
  const PrivateChatsEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MessagesEmpty(
      message: l10n.messagesPrivateEmpty,
      action: FilledButton.icon(
        onPressed: () => context.push(AppRoutes.connect),
        icon: const Icon(Icons.qr_code_2),
        label: Text(l10n.messagesConnect),
      ),
    );
  }
}

/// No event chat yet: they come with the events the user joins.
class EventChatsEmpty extends StatelessWidget {
  const EventChatsEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    return MessagesEmpty(
      message: AppLocalizations.of(context).messagesEventsEmpty,
    );
  }
}
