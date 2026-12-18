import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../models/attendance.dart';
import '../screens/attendance/selfie_camera_page.dart';

enum LocationProblem { permission, settings, disabled, unavailable }

class AttendanceDevice {
  const AttendanceDevice();

  LocationSettings _locationSettings({
    required LocationAccuracy accuracy,
    Duration? timeLimit,
    int distanceFilter = 0,
  }) {
    if (kIsWeb) {
      return WebSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        timeLimit: timeLimit,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        timeLimit: timeLimit,
        intervalDuration: const Duration(seconds: 6),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        timeLimit: timeLimit,
      );
    }
    return LocationSettings(
      accuracy: accuracy,
      distanceFilter: distanceFilter,
      timeLimit: timeLimit,
    );
  }

  AttendanceFix _fixFromPosition(Position position) {
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        !position.accuracy.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180) {
      throw LocationProblem.unavailable;
    }
    return AttendanceFix(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      capturedAt: position.timestamp,
    );
  }

  Future<AttendanceFix> locate({required bool requestPermission}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationProblem.disabled;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermission) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw LocationProblem.settings;
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine) {
      throw LocationProblem.permission;
    }
    Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: _locationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 15),
        ),
      );
    } on TimeoutException {
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: _locationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: const Duration(seconds: 10),
          ),
        );
      } on TimeoutException {
        final cached = kIsWeb ? null : await Geolocator.getLastKnownPosition();
        // Accept recent fused/cached readings within maxFixAge window; the
        // worksite check enforces exact accuracy and age limits before submit.
        if (cached == null ||
            DateTime.now().difference(cached.timestamp) >
                const Duration(seconds: 120)) {
          throw LocationProblem.unavailable;
        }
        position = cached;
      } on LocationServiceDisabledException {
        throw LocationProblem.disabled;
      } on PermissionDeniedException {
        throw LocationProblem.permission;
      }
    } on LocationServiceDisabledException {
      throw LocationProblem.disabled;
    } on PermissionDeniedException {
      throw LocationProblem.permission;
    }
    return _fixFromPosition(position);
  }

  /// Streams live GPS coordinates filtered by [distanceFilterMeters].
  ///
  /// Subclasses that override [locate] in tests without overriding this method
  /// return `null` so widget tests avoid platform channel dependencies.
  Stream<AttendanceFix>? watchLocation({int distanceFilterMeters = 10}) {
    if (runtimeType != AttendanceDevice) return null;
    return Geolocator.getPositionStream(
      locationSettings: _locationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterMeters,
      ),
    ).map(_fixFromPosition);
  }

  /// Streams location service enabled/disabled transitions on Android and iOS.
  Stream<bool>? watchLocationService() {
    if (runtimeType != AttendanceDevice || kIsWeb) return null;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return null;
    }
    return Geolocator.getServiceStatusStream().map(
      (status) => status == ServiceStatus.enabled,
    );
  }

  Future<bool> openLocationSettings(LocationProblem problem) =>
      problem == LocationProblem.disabled
      ? Geolocator.openLocationSettings()
      : Geolocator.openAppSettings();

  Future<Uint8List?> captureSelfie(BuildContext context) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      throw UnsupportedError(
        'Selfie check-in requires the Android or iOS app.',
      );
    }
    return Navigator.of(context, rootNavigator: true).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => const SelfieCameraPage(),
        fullscreenDialog: true,
      ),
    );
  }
}
