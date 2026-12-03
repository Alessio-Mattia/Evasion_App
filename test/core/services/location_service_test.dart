import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/services/location_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

void main() {
  final stackTrace = StackTrace.current;

  LocationProblem? problemOf(Object error) =>
      switch (locationFailureFrom(error, stackTrace)) {
        LocationFailure(:final problem) => problem,
        _ => null,
      };

  test('the errors of geolocator become a LocationFailure', () {
    expect(
      problemOf(const LocationServiceDisabledException()),
      LocationProblem.disabled,
    );
    expect(
      problemOf(const PermissionDeniedException('refused')),
      LocationProblem.denied,
    );
    expect(problemOf(TimeoutException('no fix')), LocationProblem.timeout);
  });

  test('the original error is kept, for the logs', () {
    const error = LocationServiceDisabledException();

    final failure = locationFailureFrom(error, stackTrace) as LocationFailure;

    expect(failure.cause, same(error));
    expect(failure.stackTrace, same(stackTrace));
  });

  test('a LocationFailure goes through as it is', () {
    const failure = LocationFailure(LocationProblem.deniedForever);

    expect(locationFailureFrom(failure, stackTrace), same(failure));
  });

  test('an error that is not about the position goes through as it is', () {
    final error = StateError('a bug');

    expect(locationFailureFrom(error, stackTrace), same(error));
  });
}
