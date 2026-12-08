import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/features/posts/domain/post.dart';
import 'package:evasion/features/posts/presentation/create_post/post_options.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Who sees the post: everyone, the user's friends, or some of them, chosen
/// on their own screen. Leaving that screen without choosing keeps the
/// audience as it was.
class PostAudienceSection extends StatelessWidget {
  const PostAudienceSection({
    required this.audience,
    required this.friendIds,
    required this.onChanged,
    super.key,
  });

  final PostAudience audience;

  /// The friends who can see a post for some of them.
  final List<String> friendIds;

  /// Called with the audience chosen, and its friends for some of them.
  final void Function(PostAudience audience, List<String> friendIds)? onChanged;

  Future<void> _choose(BuildContext context, PostAudience choice) async {
    final onChanged = this.onChanged;
    if (onChanged == null) return;
    if (choice != PostAudience.selected) return onChanged(choice, const []);
    final ids = await context.push<List<String>>(
      AppRoutes.chooseAudience,
      extra: friendIds,
    );
    if (ids != null && ids.isNotEmpty) onChanged(PostAudience.selected, ids);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final enabled = onChanged != null;
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return PostFormSection(
      title: l10n.createPostAudienceTitle,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (choice, label) in [
              (PostAudience.everyone, l10n.postAudienceEveryone),
              (PostAudience.friends, l10n.postAudienceFriends),
              (PostAudience.selected, l10n.postAudienceSelected),
            ])
              ChoiceChip(
                label: Text(label),
                selected: choice == audience,
                onSelected: enabled ? (_) => _choose(context, choice) : null,
              ),
          ],
        ),
        switch (audience) {
          PostAudience.everyone => Text(
            l10n.createPostAudienceEveryoneHint,
            style: hintStyle,
          ),
          PostAudience.friends => Text(
            l10n.createPostAudienceFriendsHint,
            style: hintStyle,
          ),
          PostAudience.selected => Row(
            spacing: 12,
            children: [
              Icon(Icons.group_outlined, color: theme.colorScheme.primary),
              Expanded(
                child: Text(l10n.createPostAudienceCount(friendIds.length)),
              ),
              TextButton(
                onPressed: enabled
                    ? () => _choose(context, PostAudience.selected)
                    : null,
                child: Text(l10n.createPostAudienceEdit),
              ),
            ],
          ),
        },
      ],
    );
  }
}
