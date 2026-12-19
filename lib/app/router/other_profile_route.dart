import 'dart:async';

import 'package:evasion/app/router/block_refresh.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/moderation/presentation/blocks/block_dialog.dart';
import 'package:evasion/features/moderation/presentation/report/report_sheet.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// The profile of [userId], wherever it is opened from: it can be reported,
/// or blocked. Once blocked, the user goes to [afterBlock], a page that no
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
