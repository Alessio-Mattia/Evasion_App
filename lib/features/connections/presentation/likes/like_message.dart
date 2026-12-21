import 'package:flutter/material.dart';

/// The message of a like, under [label], which tells whose it is.
class LikeMessage extends StatelessWidget {
  const LikeMessage({required this.label, required this.message, super.key});

  final String label;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(message, style: theme.textTheme.bodyLarge),
      ],
    );
  }
}
