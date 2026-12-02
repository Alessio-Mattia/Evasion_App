import 'package:evasion/l10n/generated/app_localizations.dart';

/// "à moins de 50 m", "à moins de 2 km": how close the two came, from the
/// band the server gives (`Crossing.distanceBelowMeters`). The number and its
/// unit never split across two lines.
String crossingDistance(AppLocalizations l10n, int belowMeters) =>
    belowMeters < 1000
    ? l10n.crossingDistanceMeters(belowMeters)
    : l10n.crossingDistanceKilometers(belowMeters ~/ 1000);
