import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../models/attendance.dart';

enum JourneyLocation { always, whileInUse, off, denied, settings, unavailable }

class JourneyDevice {
  const JourneyDevice();

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<JourneyLocation> status({bool prompt = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return JourneyLocation.off;
    }
    var permission = await Geolocator.checkPermission();
    if (prompt &&
        (permission == LocationPermission.denied ||
            permission == LocationPermission.unableToDetermine)) {
      permission = await Geolocator.requestPermission();
    }
    return switch (permission) {
      LocationPermission.always =>
        _android || _ios ? JourneyLocation.always : JourneyLocation.whileInUse,
      LocationPermission.whileInUse => JourneyLocation.whileInUse,
      LocationPermission.denied => JourneyLocation.denied,
      LocationPermission.deniedForever => JourneyLocation.settings,
      LocationPermission.unableToDetermine => JourneyLocation.unavailable,
    };
  }

  Stream<bool> get serviceChanges async* {
    if (!kIsWeb) {
      yield* Geolocator.getServiceStatusStream().map(
        (status) => status == ServiceStatus.enabled,
      );
    }
  }

  Stream<AttendanceFix> positions({required bool background}) {
    final settings = _android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            intervalDuration: const Duration(seconds: 15),
            foregroundNotificationConfig: background
                ? const ForegroundNotificationConfig(
                    notificationTitle:
                        'Teklyn HR is recording your work journey',
                    notificationText: 'Location recording follows your active attendance session.',
                    setOngoing: true,
                  )
                : null,
          )
        : _ios
        ? AppleSettings(
            accuracy: LocationAccuracy.high,
            allowBackgroundLocationUpdates: background,
            showBackgroundLocationIndicator: background,
            pauseLocationUpdatesAutomatically: false,
          )
        : const LocationSettings(accuracy: LocationAccuracy.high);
    return Geolocator.getPositionStream(locationSettings: settings).map(
      (position) => AttendanceFix(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        capturedAt: position.timestamp,
      ),
    );
  }

  Future<void> resolve(JourneyLocation location) async {
    if (location == JourneyLocation.off) {
      await Geolocator.openLocationSettings();
    } else if (location == JourneyLocation.settings ||
        location == JourneyLocation.whileInUse) {
      await Geolocator.openAppSettings();
    } else {
      await status(prompt: true);
    }
  }
}
