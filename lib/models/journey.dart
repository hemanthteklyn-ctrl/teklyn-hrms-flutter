import 'dart:math' as math;

import 'attendance.dart';
import 'attendance_history.dart';

class JourneySession {
  JourneySession.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      date = DateTime.parse(json['date'] as String),
      checkIn = DateTime.parse(json['check_in'] as String),
      endsAt = DateTime.tryParse(json['ends_at'] as String? ?? ''),
      enabled = json['enabled'] as bool,
      onBreak = json['on_break'] as bool,
      trackBreaks = json['track_breaks'] as bool,
      maxAccuracy = (json['max_accuracy_m'] as num).toDouble();

  final String id;
  final DateTime date;
  final DateTime checkIn;
  final DateTime? endsAt;
  final bool enabled;
  final bool onBreak;
  final bool trackBreaks;
  final double maxAccuracy;

  bool get pausedForBreak => onBreak && !trackBreaks;
}

class JourneyContext {
  JourneyContext.fromJson(this.json)
    : serverNow = DateTime.parse(json['server_now'] as String),
      today = DateTime.parse(json['today'] as String),
      timeZone = json['time_zone'] as String,
      utcOffset = Duration(seconds: json['utc_offset_seconds'] as int? ?? 0),
      session = switch (json['active']) {
        final Map<String, dynamic> row => JourneySession.fromJson(row),
        _ => null,
      },
      worksite = switch (json['worksite']) {
        final Map<String, dynamic> row => AttendanceWorksite.fromJson(row),
        _ => null,
      };

  final Map<String, dynamic> json;
  final DateTime serverNow;
  final DateTime today;
  final String timeZone;
  final Duration utcOffset;
  final JourneySession? session;
  final AttendanceWorksite? worksite;
  DateTime get currentDate => session?.date ?? today;

  JourneyContext after(AttendanceAction action) => JourneyContext.fromJson({
    ...json,
    'active': switch ((action, json['active'])) {
      (AttendanceAction.checkout, _) => null,
      (_, final Map<String, dynamic> row) => {
        ...row,
        'on_break': action == AttendanceAction.breakStart,
      },
      _ => null,
    },
  });
}

class JourneyPoint {
  const JourneyPoint({
    required this.id,
    required this.sessionId,
    required this.segmentId,
    required this.time,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.localTime,
  });

  JourneyPoint.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      sessionId = row['session_id'] as String,
      segmentId = row['segment_id'] as String,
      time = DateTime.parse(row['recorded_at'] as String),
      latitude = (row['latitude'] as num).toDouble(),
      longitude = (row['longitude'] as num).toDouble(),
      accuracy = (row['accuracy_m'] as num).toDouble(),
      localTime = row['local_time'] as String?;

  final String id;
  final String sessionId;
  final String segmentId;
  final DateTime time;
  final double latitude;
  final double longitude;
  final double accuracy;
  final String? localTime;

  Map<String, dynamic> toJson() => {
    'id': id,
    'session_id': sessionId,
    'segment_id': segmentId,
    'recorded_at': time.toUtc().toIso8601String(),
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracy,
  };

  double distanceTo(JourneyPoint other) {
    const radians = math.pi / 180;
    final a =
        math.pow(math.sin((latitude - other.latitude) * radians / 2), 2) +
        math.cos(latitude * radians) *
            math.cos(other.latitude * radians) *
            math.pow(math.sin((longitude - other.longitude) * radians / 2), 2);
    return 12742000 * math.asin(math.sqrt(a.clamp(0, 1)));
  }
}

class JourneyBreak {
  JourneyBreak.fromJson(Map<String, dynamic> row)
    : sessionId = row['session_id'] as String,
      start = DateTime.parse(row['start'] as String),
      end = DateTime.tryParse(row['end'] as String? ?? '');

  final String sessionId;
  final DateTime start;
  final DateTime? end;

  bool overlaps(JourneyPoint from, JourneyPoint to) =>
      sessionId == to.sessionId &&
      start.isBefore(to.time) &&
      (end == null || end!.isAfter(from.time));
}

class JourneyVisit {
  JourneyVisit.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String?,
      customerId = row['customer_id'] as String?,
      outcome = row['outcome'] as String?,
      title = row['title'] as String,
      address = row['address'] as String?,
      at = DateTime.parse(row['starts_at'] as String),
      localTime = row['local_time'] as String,
      completed = row['completed_at'] != null;

  final String? id;
  final String? customerId;
  final String? outcome;
  final String title;
  final String? address;
  final DateTime at;
  final String localTime;
  final bool completed;
}

class JourneyDay {
  JourneyDay.fromJson(this.json)
    : context = JourneyContext.fromJson(json),
      date = DateTime.parse(json['date'] as String),
      points = (json['points'] as List)
          .cast<Map<String, dynamic>>()
          .map(JourneyPoint.fromJson)
          .toList(),
      breaks = (json['breaks'] as List)
          .cast<Map<String, dynamic>>()
          .map(JourneyBreak.fromJson)
          .toList(),
      visits = (json['visits'] as List)
          .cast<Map<String, dynamic>>()
          .map(JourneyVisit.fromJson)
          .toList(),
      attendance = AttendanceDay.fromJson(json['day'] as Map<String, dynamic>),
      distance = (json['distance_m'] as num).toDouble(),
      movingSeconds = (json['moving_seconds'] as num).toInt();

  final Map<String, dynamic> json;
  final JourneyContext context;
  final DateTime date;
  final List<JourneyPoint> points;
  final List<JourneyBreak> breaks;
  final List<JourneyVisit> visits;
  final AttendanceDay attendance;
  final double distance;
  final int movingSeconds;

  JourneyRoute route(Iterable<JourneyPoint> pending) {
    final local = pending.toList();
    return JourneyRoute(
      [...points, ...local],
      breaks,
      confirmedDistance: local.isEmpty ? distance : null,
      confirmedMovingSeconds: local.isEmpty ? movingSeconds : null,
    );
  }
}

class JourneyStop {
  const JourneyStop(this.first, this.last);
  final JourneyPoint first;
  final JourneyPoint last;
  Duration get duration => last.time.difference(first.time);
}

class JourneyRoute {
  JourneyRoute(
    Iterable<JourneyPoint> input,
    List<JourneyBreak> breaks, {
    double? confirmedDistance,
    int? confirmedMovingSeconds,
  }) {
    final times = <(String, DateTime)>{};
    points =
        input
            .where((point) => times.add((point.sessionId, point.time.toUtc())))
            .toList()
          ..sort((a, b) {
            final time = a.time.compareTo(b.time);
            return time == 0 ? a.id.compareTo(b.id) : time;
          });
    final previous = <String, JourneyPoint>{};
    final stationary = <String, JourneyPoint>{};
    double metres = 0;
    double seconds = 0;
    for (final point in points) {
      final prior = previous[point.sessionId];
      previous[point.sessionId] = point;
      if (prior == null) {
        stationary[point.sessionId] = point;
        continue;
      }
      final secondsSince =
          point.time.difference(prior.time).inMicroseconds / 1000000;
      final separation = prior.distanceTo(point);
      final continuous =
          point.segmentId == prior.segmentId &&
          secondsSince >= 1 &&
          secondsSince <= 180 &&
          !breaks.any((pause) => pause.overlaps(prior, point));
      if (continuous && separation >= 15 && separation <= secondsSince * 55) {
        metres += separation;
        seconds += secondsSince;
        if (lines.isNotEmpty && lines.last.last == prior) {
          lines.last.add(point);
        } else {
          lines.add([prior, point]);
        }
      }
      final anchor = stationary[point.sessionId] ?? prior;
      if (!continuous || anchor.distanceTo(point) > 35) {
        _addStop(anchor, prior);
        stationary[point.sessionId] = point;
      }
    }
    for (final entry in stationary.entries) {
      _addStop(entry.value, previous[entry.key]!);
    }
    stops.sort((a, b) => a.first.time.compareTo(b.first.time));
    distance = confirmedDistance ?? metres;
    movingSeconds = confirmedMovingSeconds ?? seconds.toInt();
  }

  late final List<JourneyPoint> points;
  final lines = <List<JourneyPoint>>[];
  final stops = <JourneyStop>[];
  late final double distance;
  late final int movingSeconds;

  void _addStop(JourneyPoint from, JourneyPoint to) {
    if (to.time.difference(from.time) >= const Duration(minutes: 3)) {
      stops.add(JourneyStop(from, to));
    }
  }
}

String journeyDistance(double metres) =>
    '${(metres / 1000).toStringAsFixed(1)} km';
