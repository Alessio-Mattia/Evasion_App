import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/profile/domain/profile_page.dart';
import 'package:evasion/features/profile/presentation/carousel/profile_carousel.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_providers.dart';
import 'package:evasion/features/profile/presentation/profile_sections.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _ProfileAction { report, block }

/// The profile of someone else, read only: the carousel, how the user met
/// them, then the bio.
class OtherProfileScreen extends ConsumerWidget {
  const OtherProfileScreen({
    required this.userId,
    this.meetingNote,
    this.likeSection,
    this.onRefresh,
    this.showBackButton = true,
    this.onReport,
    this.onBlock,
    super.key,
  });

  final String userId;

  /// Provided by the router, so that this feature does not depend on the
  /// one the profile was opened from: for example when the two crossed.
  final Widget? meetingNote;

  /// Provided by the router, as [meetingNote]: likes the person, or shows
  /// the match.
  final Widget? likeSection;

  /// Provided by the router: reloads [likeSection] when the user pulls to
  /// refresh. Never throws.
  final Future<void> Function()? onRefresh;

  /// False when the screen it was opened from is gone, such as the connect
  /// screen after a new connection.
  final bool showBackButton;

  /// Provided by the router, so that this feature does not depend on
  /// moderation: reports the person. Their profile stays.
  final VoidCallback? onReport;

  /// Provided by the router, as [onReport]: blocks the person, named as
  /// given, once the user confirms, then leaves the profile.
  final void Function(String name)? onBlock;

  Future<void> _reload(WidgetRef ref) async {
    ref
      ..invalidate(publicProfileProvider(userId))
      ..invalidate(otherPagesProvider(userId));
    final refreshed = onRefresh?.call();
    await ref.read(publicProfileProvider(userId).future);
    await refreshed;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Always watched, so that the pages load with the profile.
    final pages =
        ref.watch(otherPagesProvider(userId)).value ?? const <ProfilePage>[];

    final profile = ref.watch(publicProfileProvider(userId));
    final onReport = this.onReport;
    final onBlock = this.onBlock;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: showBackButton,
        actions: [
          if (profile.value case final value?
              when onReport != null || onBlock != null)
            PopupMenuButton<_ProfileAction>(
              tooltip: l10n.profileMenu,
              onSelected: (action) => switch (action) {
                _ProfileAction.report => onReport?.call(),
                _ProfileAction.block => onBlock?.call(value.displayName),
              },
              itemBuilder: (context) => [
                if (onReport != null)
                  PopupMenuItem(
                    value: _ProfileAction.report,
                    child: Text(l10n.reportAction),
                  ),
                if (onBlock != null)
                  PopupMenuItem(
                    value: _ProfileAction.block,
                    child: Text(l10n.blockAction),
                  ),
              ],
            ),
        ],
      ),
      body: switch (profile) {
        AsyncValue(:final value?) => RefreshIndicator(
          onRefresh: () => _reload(ref),
          child: ListView(
            padding: const EdgeInsets.only(left: 16, top: 8, bottom: 24),
            children: [
              // Pages that fail to load leave the page built from the profile.
              ProfileCarousel(profile: value, pages: pages),
              ?meetingNote,
              ?likeSection,
              AboutSection(profile: value),
            ],
          ),
        ),
        // Deleted, not complete, or blocked: the user never learns which.
        AsyncValue(error: NotFoundFailure()) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n.otherProfileUnavailable,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        AsyncValue(:final error?) => ProfileFailureView(
          error: error,
          onRetry: () => _reload(ref),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
