import '../models/attendance.dart';

/// Configurable office coordinates and geofence radius loaded from Dart defines
/// (`--dart-define` or `--dart-define-from-file=.env.json`).
///
/// When no overrides are configured, server worksite values from
/// `attendance_dashboard` are preserved unchanged.
class OfficeGeofenceConfig {
  const OfficeGeofenceConfig({
    this.latitude,
    this.longitude,
    this.radiusMeters,
    this.officeName,
    this.officeAddress,
    this.maxAccuracyMeters,
    this.maxFixAge,
    this.invalidConfigurationReason,
  });

  static const double defaultRadiusMeters = 100.0;

  factory OfficeGeofenceConfig.fromEnvironment({
    String rawLatitude = const String.fromEnvironment('OFFICE_LATITUDE'),
    String rawLongitude = const String.fromEnvironment('OFFICE_LONGITUDE'),
    String rawRadius = const String.fromEnvironment(
      'OFFICE_GEOFENCE_RADIUS_M',
    ),
    String rawName = const String.fromEnvironment('OFFICE_NAME'),
    String rawAddress = const String.fromEnvironment('OFFICE_ADDRESS'),
    String rawMaxAccuracy = const String.fromEnvironment(
      'OFFICE_MAX_ACCURACY_M',
    ),
    String rawMaxFixAgeSeconds = const String.fromEnvironment(
      'OFFICE_MAX_FIX_AGE_SECONDS',
    ),
  }) {
    final trimmedLat = rawLatitude.trim();
    final trimmedLng = rawLongitude.trim();
    final parsedLat = trimmedLat.isEmpty ? null : double.tryParse(trimmedLat);
    final parsedLng = trimmedLng.isEmpty ? null : double.tryParse(trimmedLng);
    String? invalidReason;
    if ((trimmedLat.isNotEmpty) != (trimmedLng.isNotEmpty)) {
      invalidReason =
          'Both OFFICE_LATITUDE and OFFICE_LONGITUDE must be configured together.';
    } else if (trimmedLat.isNotEmpty &&
        (parsedLat == null ||
            parsedLng == null ||
            !parsedLat.isFinite ||
            !parsedLng.isFinite ||
            parsedLat.abs() > 90 ||
            parsedLng.abs() > 180)) {
      invalidReason =
          'Configured office coordinates ($trimmedLat, $trimmedLng) are invalid.';
    }

    final trimmedRadius = rawRadius.trim();
    final parsedRadius = trimmedRadius.isEmpty
        ? null
        : double.tryParse(trimmedRadius);
    if (trimmedRadius.isNotEmpty &&
        (parsedRadius == null ||
            !parsedRadius.isFinite ||
            parsedRadius <= 0)) {
      invalidReason ??=
          'Configured OFFICE_GEOFENCE_RADIUS_M ($trimmedRadius) must be a positive number.';
    }

    final trimmedMaxAccuracy = rawMaxAccuracy.trim();
    final parsedMaxAccuracy = trimmedMaxAccuracy.isEmpty
        ? null
        : double.tryParse(trimmedMaxAccuracy);

    final trimmedMaxAge = rawMaxFixAgeSeconds.trim();
    final parsedMaxAge = trimmedMaxAge.isEmpty
        ? null
        : int.tryParse(trimmedMaxAge);

    return OfficeGeofenceConfig(
      latitude: invalidReason == null ? parsedLat : null,
      longitude: invalidReason == null ? parsedLng : null,
      radiusMeters:
          parsedRadius != null && parsedRadius.isFinite && parsedRadius > 0
          ? parsedRadius
          : null,
      officeName: rawName.trim().isEmpty ? null : rawName.trim(),
      officeAddress: rawAddress.trim().isEmpty ? null : rawAddress.trim(),
      maxAccuracyMeters:
          parsedMaxAccuracy != null &&
              parsedMaxAccuracy.isFinite &&
              parsedMaxAccuracy > 0
          ? parsedMaxAccuracy
          : null,
      maxFixAge: parsedMaxAge != null && parsedMaxAge > 0
          ? Duration(seconds: parsedMaxAge)
          : null,
      invalidConfigurationReason: invalidReason,
    );
  }

  static final OfficeGeofenceConfig current =
      OfficeGeofenceConfig.fromEnvironment();

  final double? latitude;
  final double? longitude;
  final double? radiusMeters;
  final String? officeName;
  final String? officeAddress;
  final double? maxAccuracyMeters;
  final Duration? maxFixAge;
  final String? invalidConfigurationReason;

  bool get hasCoordinateOverride => latitude != null && longitude != null;

  bool get hasInvalidConfiguration => invalidConfigurationReason != null;

  double effectiveRadiusFor(AttendanceWorksite site) {
    final configured = radiusMeters;
    if (configured != null && configured.isFinite && configured > 0) {
      return configured;
    }
    if (site.radius.isFinite && site.radius > 0) return site.radius;
    return defaultRadiusMeters;
  }

  /// Returns [serverSite] with any configured geofence overrides applied.
  AttendanceWorksite? applyTo(AttendanceWorksite? serverSite) {
    if (serverSite == null) return null;
    final nextRadius =
        radiusMeters ??
        (serverSite.radius.isFinite && serverSite.radius > 0
            ? serverSite.radius
            : defaultRadiusMeters);
    return serverSite.copyWith(
      name: officeName ?? serverSite.name,
      address: officeAddress ?? serverSite.address,
      latitude: latitude ?? serverSite.latitude,
      longitude: longitude ?? serverSite.longitude,
      radius: nextRadius,
      maxAccuracy: maxAccuracyMeters ?? serverSite.maxAccuracy,
      maxFixAge: maxFixAge ?? serverSite.maxFixAge,
    );
  }
}
