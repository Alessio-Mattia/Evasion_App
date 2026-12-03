import 'dart:async';

import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'location_service.g.dart';

/// The [LocationFailure] for an error of geolocator while reading the
/// position, or the error itself when it is not about the position.
Object locationFailureFrom(Object error, StackTrace stackTrace) =>
    switch (error) {
      LocationFailure() => error,
      LocationServiceDisabledException() => LocationFailure(
        LocationProblem.disabled,
        cause: error,
        stackTrace: stackTrace,
      ),
      PermissionDeniedException() => LocationFailure(
        LocationProblem.denied,
        cause: error,
        stackTrace: stackTrace,
      ),
      TimeoutException() => LocationFailure(
        LocationProblem.timeout,
        cause: error,
        stackTrace: stackTrace,
      ),
      _ => error,
    };

/// A position read from the phone, with how precise it is: the radius, in
/// metres, within which the phone is likely to be.
typedef LocationFix = ({GeoPoint position, double accuracyMeters});

/// The phone's position, read once, while the app is open: never in the
/// background, and never stored by the app.
abstract interface class LocationService {
  /// Asks for the permission the first time, then reads the position. Throws
  /// a [LocationFailure] when it cannot.
  Future<GeoPoint> currentPosition();

  /// The same as [currentPosition], with the accuracy of the position, which
  /// crossings need: a position too imprecise, such as an approximate one
  /// the user chose in the phone settings, creates no crossing.
  Future<LocationFix> currentFix();

  /// Opens the app's page of the phone settings, where a permission refused
  /// for good can be granted again.
  Future<void> openSettings();

  /// Asks again for the precise position, when the user chose the
  /// approximate one: a system prompt on iOS, the app's settings on Android.
  Future<void> askForPreciseLocation();
}

@Riverpod(keepAlive: true)
LocationService locationService(Ref ref) => DeviceLocationService();

/// Uses the phone's location services, through geolocator.
class DeviceLocationService implements LocationService {
  /// Long enough for a first fix outdoors, short enough not to leave the
  /// user waiting.
  static const _timeLimit = Duration(seconds: 15);

  @override
  Future<GeoPoint> currentPosition() async => (await currentFix()).position;

  @override
  Future<LocationFix> currentFix() async {
    try {
      return await _readFix();
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        locationFailureFrom(error, stackTrace),
        stackTrace,
      );
    }
  }

  Future<LocationFix> _readFix() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationFailure(LocationProblem.disabled);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    switch (permission) {
      case LocationPermission.denied:
        throw const LocationFailure(LocationProblem.denied);
      case LocationPermission.deniedForever:
        throw const LocationFailure(LocationProblem.deniedForever);
      case LocationPermission.whileInUse ||
          LocationPermission.always ||
          LocationPermission.unableToDetermine:
        break;
    }
    // Location can be turned off, or the permission revoked, meanwhile: the
    // errors of geolocator are turned into a LocationFailure above.
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(timeLimit: _timeLimit),
    );
    return (
      position: (latitude: position.latitude, longitude: position.longitude),
      accuracyMeters: position.accuracy,
    );
  }

  @override
  Future<void> openSettings() => Geolocator.openAppSettings();

  @override
  Future<void> askForPreciseLocation() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // The purpose key of NSLocationTemporaryUsageDescriptionDictionary.
      await Geolocator.requestTemporaryFullAccuracy(purposeKey: 'Crossings');
    } else {
      await Geolocator.openAppSettings();
    }
  }
}
