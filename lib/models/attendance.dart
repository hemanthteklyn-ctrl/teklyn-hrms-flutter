import 'dart:math' as math;

import 'attendance_history.dart';

enum LocationCheck { eligible, weak, outside }

class AttendanceFix {
  const AttendanceFix({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracy;
  final DateTime capturedAt;
}

class AttendanceWorksite {
  const AttendanceWorksite({
    required this.id,
    required this.name,
    this.address,
    required this.latitude,
    required this.longitude,
    required this.radius,
    required this.maxAccuracy,
    required this.maxFixAge,
    required this.selfieRequired,
  });

  factory AttendanceWorksite.fromJson(Map<String, dynamic> row) =>
      AttendanceWorksite(
        id: row['id'] as String,
        name: row['name'] as String,
        address: row['address'] as String?,
        latitude: (row['latitude'] as num).toDouble(),
        longitude: (row['longitude'] as num).toDouble(),
        radius: (row['radius_m'] as num).toDouble(),
        maxAccuracy: (row['max_accuracy_m'] as num).toDouble(),
        maxFixAge: Duration(seconds: row['max_fix_age_seconds'] as int),
        selfieRequired: true, // Legacy worksite flags cannot disable evidence.
      );

  final String id;
  final String name;
  final String? address;
  final double latitude;
  final double longitude;
  final double radius;
  final double maxAccuracy;
  final Duration maxFixAge;
  final bool selfieRequired;

  bool get hasValidCoordinates =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180 &&
      radius.isFinite &&
      radius > 0;

  AttendanceWorksite copyWith({
    String? id,
    String? name,
    String? address,
    double? latitude,
    double? longitude,
    double? radius,
    double? maxAccuracy,
    Duration? maxFixAge,
    bool? selfieRequired,
  }) => AttendanceWorksite(
    id: id ?? this.id,
    name: name ?? this.name,
    address: address ?? this.address,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    radius: radius ?? this.radius,
    maxAccuracy: maxAccuracy ?? this.maxAccuracy,
    maxFixAge: maxFixAge ?? this.maxFixAge,
    selfieRequired: selfieRequired ?? this.selfieRequired,
  );

  double distanceFrom(AttendanceFix fix) {
    const radians = math.pi / 180;
    final lat = (fix.latitude - latitude) * radians;
    final lon = (fix.longitude - longitude) * radians;
    final a =
        math.pow(math.sin(lat / 2), 2) +
        math.cos(latitude * radians) *
            math.cos(fix.latitude * radians) *
            math.pow(math.sin(lon / 2), 2);
    return 12742000 * math.asin(math.sqrt(a.clamp(0, 1)));
  }

  LocationCheck check(AttendanceFix fix, DateTime now) {
    final age = now.difference(fix.capturedAt);
    if (!hasValidCoordinates ||
        !fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        fix.latitude.abs() > 90 ||
        fix.longitude.abs() > 180 ||
        !fix.accuracy.isFinite ||
        fix.accuracy < 0 ||
        fix.accuracy > maxAccuracy ||
        age > maxFixAge ||
        age < const Duration(seconds: -10)) {
      return LocationCheck.weak;
    }
    final distance = distanceFrom(fix);
    if ((distance - radius).abs() < fix.accuracy) return LocationCheck.weak;
    return distance > radius ? LocationCheck.outside : LocationCheck.eligible;
  }
}

class AttendanceSession {
  const AttendanceSession({
    required this.id,
    required this.checkedInAt,
    required this.worksiteName,
    this.checkedOutAt,
    this.breakStartedAt,
    this.distanceFromOffice,
    this.gpsAccuracy,
  });

  factory AttendanceSession.fromJson(Map<String, dynamic> row, String name) =>
      AttendanceSession(
        id: row['id'] as String,
        checkedInAt: DateTime.parse(row['checked_in_at'] as String),
        checkedOutAt: _timestamp(row['checked_out_at']),
        breakStartedAt: _timestamp(row['break_started_at']),
        distanceFromOffice: (row['distance_m'] as num).toDouble(),
        gpsAccuracy: (row['accuracy_m'] as num).toDouble(),
        worksiteName: name,
      );

  final String id;
  final DateTime checkedInAt;
  final DateTime? checkedOutAt;
  final DateTime? breakStartedAt;
  final String worksiteName;
  final double? distanceFromOffice;
  final double? gpsAccuracy;
}

class AttendancePlanItem {
  const AttendancePlanItem({
    required this.title,
    required this.startsAt,
    this.address,
    this.completedAt,
  });

  factory AttendancePlanItem.fromJson(Map<String, dynamic> row) =>
      AttendancePlanItem(
        title: row['title'] as String,
        address: row['address'] as String?,
        startsAt: DateTime.parse(row['starts_at'] as String),
        completedAt: _timestamp(row['completed_at']),
      );

  final String title;
  final String? address;
  final DateTime startsAt;
  final DateTime? completedAt;
}

class AttendanceDashboard {
  const AttendanceDashboard({
    required this.serverNow,
    this.worksite,
    this.session,
    this.remotePending = false,
    this.plan = const [],
    this.day,
    this.activeDay,
  });

  factory AttendanceDashboard.fromJson(Map<String, dynamic> row) {
    final site = row['worksite'] as Map<String, dynamic>?;
    final session = row['session'] as Map<String, dynamic>?;
    return AttendanceDashboard(
      serverNow: DateTime.parse(row['server_now'] as String),
      worksite: site == null ? null : AttendanceWorksite.fromJson(site),
      session: session == null
          ? null
          : AttendanceSession.fromJson(
              session,
              row['session_site_name'] as String,
            ),
      remotePending: row['remote'] != null,
      day: switch (row['day']) {
        final Map<String, dynamic> day => AttendanceDay.fromJson(day),
        _ => null,
      },
      activeDay: switch (row['active_day']) {
        final Map<String, dynamic> day => AttendanceDay.fromJson(day),
        _ => null,
      },
      plan: (row['plan'] as List<dynamic>)
          .map(
            (item) => AttendancePlanItem.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  final DateTime serverNow;
  final AttendanceWorksite? worksite;
  final AttendanceSession? session;
  final bool remotePending;
  final List<AttendancePlanItem> plan;
  final AttendanceDay? day;
  final AttendanceDay? activeDay;
}

DateTime? _timestamp(Object? value) =>
    value is String ? DateTime.parse(value) : null;

enum AttendanceAction { breakStart, resume, checkout }
