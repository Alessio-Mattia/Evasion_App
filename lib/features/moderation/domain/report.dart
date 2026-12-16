import 'package:evasion/core/config/business_rules.dart';

/// What can be reported.
enum ReportTarget {
  profile('profile'),
  post('post'),
  message('message'),

  /// An event on the map.
  group('group');

  const ReportTarget(this.sqlName);

  /// Its name in the database (`report_target`).
  final String sqlName;
}

/// Why something is reported.
enum ReportReason {
  /// Inappropriate or sexual content.
  inappropriate('inappropriate'),

  /// Harassment or threats.
  harassment('harassment'),

  /// A fake profile, or someone pretending to be someone else.
  fakeProfile('fake_profile'),

  /// Spam or a scam.
  spam('spam'),

  /// Someone who seems under age.
  minor('minor'),

  /// An event that puts people in danger.
  dangerous('dangerous'),

  /// Anything else: say what in the details.
  other('other');

  const ReportReason(this.sqlName);

  /// Its name in the database (`report_reason`).
  final String sqlName;
}

/// The reasons offered to report a [target], the most likely first; the
/// server accepts any reason for any target.
List<ReportReason> reportReasonsFor(ReportTarget target) => switch (target) {
  ReportTarget.profile => const [
    ReportReason.fakeProfile,
    ReportReason.harassment,
    ReportReason.inappropriate,
    ReportReason.minor,
    ReportReason.spam,
    ReportReason.other,
  ],
  ReportTarget.post => const [
    ReportReason.inappropriate,
    ReportReason.harassment,
    ReportReason.spam,
    ReportReason.other,
  ],
  ReportTarget.message => const [
    ReportReason.harassment,
    ReportReason.inappropriate,
    ReportReason.spam,
    ReportReason.other,
  ],
  ReportTarget.group => const [
    ReportReason.dangerous,
    ReportReason.inappropriate,
    ReportReason.spam,
    ReportReason.other,
  ],
};

/// Whether the server accepts [details] for a report: none, or at most
/// `BusinessRules.reportDetailsMaxLength` code points once trimmed.
bool isValidReportDetails(String? details) =>
    (details?.trim() ?? '').runes.length <=
    BusinessRules.reportDetailsMaxLength;
