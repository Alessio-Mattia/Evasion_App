import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/connections/domain/like.dart';
import 'package:evasion/features/connections/presentation/likes/like_message.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The button that likes a friend, and that they will not know.
class NotLikedCard extends StatelessWidget {
  const NotLikedCard({required this.onLike, super.key});

  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _LikeCard(
      children: [
        FilledButton.icon(
          onPressed: onLike,
          icon: const Icon(Icons.favorite_border),
          label: Text(l10n.likeAction),
        ),
        _Note(l10n.likeSecretHint),
      ],
    );
  }
}

/// A like without a match: its message, and from when it can be removed.
class LikedCard extends StatelessWidget {
  const LikedCard({
    required this.like,
    required this.onEdit,
    required this.onRemove,
    super.key,
  });

  final PendingLike like;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final removableAt = like.removableAt.toLocal();
    final message = like.message;
    return _LikeCard(
      children: [
        _Title(l10n.likedTitle(like.displayName)),
        if (message != null)
          LikeMessage(label: l10n.likeYourMessage, message: message),
        OutlinedButton(
          onPressed: onEdit,
          child: Text(
            message == null ? l10n.likeAddMessage : l10n.likeEditMessage,
          ),
        ),
        if (DateTime.now().isBefore(removableAt))
          _Note(
            l10n.likeRemovableFrom(
              DateFormat.MMMMd(locale).format(removableAt),
              DateFormat.Hm(locale).format(removableAt),
            ),
          )
        else
          TextButton(onPressed: onRemove, child: Text(l10n.likeRemove)),
      ],
    );
  }
}

/// A match: both messages, writing to them, cancelling it.
class MatchedCard extends StatelessWidget {
  const MatchedCard({
    required this.match,
    required this.onWrite,
    required this.onCancel,
    super.key,
  });

  final MatchedFriend match;
  final VoidCallback onWrite;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _LikeCard(
      children: [
        _Title(l10n.matchTitle),
        if (match.theirMessage case final message?)
          LikeMessage(
            label: l10n.matchTheirMessage(match.displayName),
            message: message,
          ),
        if (match.myMessage case final message?)
          LikeMessage(label: l10n.likeYourMessage, message: message),
        FilledButton(onPressed: onWrite, child: Text(l10n.matchWrite)),
        TextButton(onPressed: onCancel, child: Text(l10n.matchCancel)),
      ],
    );
  }
}

/// The like could not be loaded.
class LikeFailureCard extends StatelessWidget {
  const LikeFailureCard({
    required this.error,
    required this.onRetry,
    super.key,
  });

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _LikeCard(
      children: [
        _Note(failureMessage(context, error)),
        TextButton(
          onPressed: onRetry,
          child: Text(AppLocalizations.of(context).retry),
        ),
      ],
    );
  }
}

class _LikeCard extends StatelessWidget {
  const _LikeCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: children,
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: 10,
      children: [
        Icon(Icons.favorite, size: 20, color: theme.colorScheme.secondary),
        Expanded(child: Text(text, style: theme.textTheme.titleMedium)),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
