import 'package:evasion/core/widgets/failure_snack_bar.dart';
import 'package:evasion/features/connections/presentation/friends/friends_message.dart';
import 'package:evasion/features/connections/presentation/likes/like_tile.dart';
import 'package:evasion/features/connections/presentation/likes/likes_controller.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The user's matches, and the likes they gave that wait for one. Touching
/// a person opens their profile, where the like or the match is managed.
/// Nothing tells whether someone liked the user.
class LikesScreen extends ConsumerWidget {
  const LikesScreen({required this.onOpenProfile, super.key});

  final ValueChanged<String> onOpenProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.likesTitle),
          bottom: TabBar(
            tabs: [
              Tab(text: l10n.likesTabMatches),
              Tab(text: l10n.likesTabSent),
            ],
          ),
        ),
        body: switch (ref.watch(likesControllerProvider)) {
          AsyncValue(:final value?) => TabBarView(
            children: [
              _People(
                empty: l10n.likesNoMatch,
                tiles: [
                  for (final match in value.matches)
                    LikeTile(
                      person: match.person,
                      message: match.theirMessage,
                      since: match.matchedAt,
                      onTap: () => onOpenProfile(match.userId),
                    ),
                ],
              ),
              _People(
                empty: l10n.likesNoneSent,
                tiles: [
                  for (final like in value.likes)
                    LikeTile(
                      person: like.person,
                      message: switch (like.message) {
                        final message? => l10n.likesYourMessage(message),
                        null => null,
                      },
                      since: like.likedAt,
                      onTap: () => onOpenProfile(like.userId),
                    ),
                ],
              ),
            ],
          ),
          AsyncValue(:final error?) => FriendsMessage(
            text: failureMessage(context, error),
            action: FilledButton(
              onPressed: () => ref.invalidate(likesControllerProvider),
              child: Text(l10n.retry),
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

/// A list of people, or why it is empty. Pulling reloads it either way.
class _People extends ConsumerWidget {
  const _People({required this.empty, required this.tiles});

  final String empty;
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: ref.read(likesControllerProvider.notifier).refresh,
      child: tiles.isEmpty
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: FriendsMessage(text: empty),
                ),
              ],
            )
          : ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: tiles,
            ),
    );
  }
}
