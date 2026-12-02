import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/features/encounters/presentation/crossing_distance.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('fr'));

  test('bands under a kilometre are in metres', () {
    expect(crossingDistance(l10n, 50), 'à moins de 50 m');
    expect(crossingDistance(l10n, 500), 'à moins de 500 m');
  });

  test('bands from a kilometre are in kilometres', () {
    expect(crossingDistance(l10n, 1000), 'à moins de 1 km');
    expect(crossingDistance(l10n, 5000), 'à moins de 5 km');
  });

  test('every band of the server reads as a whole number', () {
    for (final band in BusinessRules.crossingDistanceBandsMeters) {
      expect(crossingDistance(l10n, band), matches(RegExp(r'\d k?m$')));
    }
  });
}
