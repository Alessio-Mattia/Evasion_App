import 'dart:async';

import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/app/router/block_refresh.dart';
import 'package:evasion/features/auth/presentation/current_user.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/connections/presentation/likes/like_controller.dart';
import 'package:evasion/features/connections/presentation/likes/like_section.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/moderation/presentation/blocks/block_dialog.dart';
import 'package:evasion/features/moderation/presentation/report/report_sheet.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// The profile of [userId], wherever it is opened from: it can be liked
/// if they are a friend, reported, or blocked. Once blocked, the user goes to [afterBlock], a page that no
/// longer leads to the person.
OtherProfileScreen otherProfileScreen(
  BuildContext context,
  Ref ref,
  String userId, {
  required String afterBlock,
  Widget? meetingNote,
  bool showBackButton = true,
}) => OtherProfileScreen(
  userId: userId,
  meetingNote: meetingNote,
  likeSection: LikeSection(
    userId: userId,
    onWrite: () async {
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      final id = await ref
          .read(conversationsControllerProvider(user.id).notifier)
          .open(userId);
      // Not over the profile, which may itself be over that conversation.
      if (context.mounted) context.go(AppRoutes.conversation(id));
    },
  ),
  onRefresh: () => ref.read(likeControllerProvider(userId).notifier).refresh(),
  showBackButton: showBackButton,
  onReport: () => unawaited(
    showReportSheet(context, target: ReportTarget.profile, targetId: userId),
  ),
  onBlock: (name) => unawaited(() async {
    final blocked = await showBlockDialog(context, userId: userId, name: name);
    if (!blocked) return;
    refreshAfterBlockChange(ref);
    if (context.mounted) context.go(afterBlock);
  }()),
);
