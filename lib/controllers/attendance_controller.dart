import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config/office_geofence_config.dart';
import '../models/attendance.dart';
import '../models/attendance_history.dart';
import '../models/workspace.dart';
import '../services/attendance_service.dart';

class AttendanceController extends ChangeNotifier {
  AttendanceController(this.service, this.member, {this.onMutation});

  final AttendanceService service;
  final WorkspaceMembership member;
  final ValueChanged<AttendanceAction>? onMutation;
  final _sinceLoad = Stopwatch();
  AttendanceDashboard? data;
  String? error;
  bool loading = false;
  bool updating = false;
  bool _disposed = false;
  int _loadGeneration = 0;
  Future<void>? _loadingFuture;
  bool _needsReload = false;

  DateTime get now => data?.serverNow.add(_sinceLoad.elapsed) ?? DateTime.now();
  int get elapsedSeconds => _sinceLoad.elapsed.inSeconds;

  AttendanceDashboard _withConfiguredSite(AttendanceDashboard result) =>
      AttendanceDashboard(
        serverNow: result.serverNow,
        worksite: OfficeGeofenceConfig.current.applyTo(result.worksite),
        session: result.session,
        remotePending: result.remotePending,
        plan: result.plan,
        day: result.day,
        activeDay: result.activeDay,
      );

  Future<void> load() {
    if (_disposed) return Future.value();
    if (_loadingFuture case final running?) {
      _needsReload = true;
      return running;
    }
    final running = _runLoad();
    _loadingFuture = running.whenComplete(() => _loadingFuture = null);
    return _loadingFuture!;
  }

  Future<void> _runLoad() async {
    loading = true;
    error = null;
    if (!_disposed) notifyListeners();
    try {
      do {
        _needsReload = false;
        final generation = ++_loadGeneration;
        try {
          final result = await service.load(member);
          if (_disposed) return;
          if (generation != _loadGeneration) continue;
          data = _withConfiguredSite(result);
          error = null;
          _sinceLoad
            ..reset()
            ..start();
        } catch (cause) {
          if (_disposed) return;
          if (generation == _loadGeneration) {
            error = AttendanceService.loadError(cause, 'attendance');
          }
        }
      } while (_needsReload && !_disposed);
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<AttendanceDay> mutate(
    AttendanceSession session,
    String requestId,
    AttendanceAction action, {
    BreakKind? kind,
    String? breakId,
    String? note,
  }) async {
    if (data?.session?.id != session.id || updating || _disposed) {
      throw StateError('The active workday changed');
    }
    if (action == AttendanceAction.breakStart &&
        data?.activeDay?.activeBreak != null) {
      throw StateError('A break is already active');
    }
    updating = true;
    error = null;
    _loadGeneration++;
    notifyListeners();
    try {
      final day = await service.mutate(
        member,
        session.id,
        requestId,
        action,
        kind: kind,
        breakId: breakId,
        note: note,
      );
      if (_disposed) return day;
      _loadGeneration++;
      final current = data;
      if (current != null) {
        data = AttendanceDashboard(
          serverNow: current.serverNow.add(_sinceLoad.elapsed),
          worksite: current.worksite,
          session: action == AttendanceAction.checkout ? null : current.session,
          remotePending: current.remotePending,
          plan: current.plan,
          day: current.day?.date == day.date ? day : current.day,
          activeDay: action == AttendanceAction.checkout ? null : day,
        );
        _sinceLoad
          ..reset()
          ..start();
        notifyListeners();
      }
      onMutation?.call(action);
      await load();
      return day;
    } finally {
      updating = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sinceLoad.stop();
    super.dispose();
  }
}
