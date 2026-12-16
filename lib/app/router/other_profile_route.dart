import 'dart:async';

import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/moderation/presentation/report/report_sheet.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/widgets.dart';

/// The profile of [userId], wherever it is opened from: it can be reported.
OtherProfileScreen otherProfileScreen(
  BuildContext context,
  String userId, {
  Widget? meetingNote,
  bool showBackButton = true,
}) => OtherProfileScreen(
  userId: userId,
  meetingNote: meetingNote,
  showBackButton: showBackButton,
  onReport: () => unawaited(
    showReportSheet(context, target: ReportTarget.profile, targetId: userId),
  ),
);
