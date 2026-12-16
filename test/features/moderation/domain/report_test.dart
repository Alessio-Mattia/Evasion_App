import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('targets and reasons use the names of the database', () {
    expect(ReportTarget.values.map((target) => target.sqlName), [
      'profile',
      'post',
      'message',
      'group',
    ]);
    expect(ReportReason.values.map((reason) => reason.sqlName), [
      'inappropriate',
      'harassment',
      'fake_profile',
      'spam',
      'minor',
      'dangerous',
      'other',
    ]);
  });

  test('details are optional, and limited once trimmed', () {
    const max = BusinessRules.reportDetailsMaxLength;

    expect(isValidReportDetails(null), isTrue);
    expect(isValidReportDetails('   '), isTrue);
    expect(isValidReportDetails('  ${'a' * max}  '), isTrue);
    expect(isValidReportDetails('a' * (max + 1)), isFalse);
    // An emoji is one code point, though two UTF-16 units.
    expect(isValidReportDetails('😀' * max), isTrue);
  });

  test('each target offers its own reasons, ending with anything else', () {
    for (final target in ReportTarget.values) {
      expect(reportReasonsFor(target).last, ReportReason.other);
    }
    expect(
      reportReasonsFor(ReportTarget.profile),
      containsAll([ReportReason.fakeProfile, ReportReason.minor]),
    );
    expect(
      reportReasonsFor(ReportTarget.post),
      isNot(contains(ReportReason.minor)),
    );
    expect(reportReasonsFor(ReportTarget.group).first, ReportReason.dangerous);
  });
}
