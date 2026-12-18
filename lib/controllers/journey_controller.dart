import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/attendance.dart';
import '../models/attendance_history.dart';
import '../models/journey.dart';
import '../models/workspace.dart';
import '../services/attendance_service.dart';
import '../services/journey_device.dart';
import '../services/journey_store.dart';

enum JourneyStatus {
  loading,
  unavailable,
  ready,
  recording,
  weakGps,
  breakPaused,
  outsideWorkday,
  disabledByWorkspace,
  locationOff,
  permissionDenied,
  foregroundOnly,
  storageUnavailable,
}

class JourneyController extends ChangeNotifier with WidgetsBindingObserver {
  JourneyController(this.service, this.store, this.device) {
    WidgetsBinding.instance.addObserver(this);
  }

  final AttendanceService service;
  final JourneyStore store;
  final JourneyDevice device;
  final _uuid = const Uuid();
  final _queued = <QueuedJourneyPoint>[];
  final _uploaded = <QueuedJourneyPoint>[];
  final _days = <DateTime, JourneyDay>{};
  final _dayErrors = <DateTime>{};
  final _dayErrorMessages = <DateTime, String>{};
  final _loadingDays = <DateTime>{};
  final _requestedDays = <DateTime>{};
  final _visitRefreshes = <DateTime>{};
  JourneyContext? context;
  JourneyStatus status = JourneyStatus.loading;
  JourneyLocation _location = JourneyLocation.unavailable;
  WorkspaceMembership? _member;
  StreamSubscription<bool>? _locationChanges;
  StreamSubscription<AttendanceFix>? _positions;
  Timer? _poll;
  Future<void>? _refreshing;
  Duration _timeOffset = Duration.zero;
  String? _segment;
  DateTime? _lastRecorded;
  bool _foreground = true;
  bool _backgroundStream = false;
  bool _storageReady = false;
  bool _cacheRead = false;
  bool _verifiedMember = false;
  bool _disposed = false;
  bool _needsRefresh = false;
  bool offline = false;
  String? contextError;
  bool incompleteSync = false;
  int _generation = 0;
  int _attendanceRevision = 0;

  DateTime? get currentDate => context?.currentDate;
  DateTime? get today => context?.today;
  int get pendingCount => _queued.length;
  DateTime? get lastRecorded => _lastRecorded;
  bool get backgroundAllowed => _location == JourneyLocation.always;
  JourneyDay? day(DateTime date) => _days[date];
  bool dayFailed(DateTime date) => _dayErrors.contains(date);
  String? dayError(DateTime date) => _dayErrorMessages[date];
  bool dayLoading(DateTime date) => _loadingDays.contains(date);

  JourneyRoute route(DateTime date) {
    if (context == null) return JourneyRoute(const [], const []);
    final data = _days[date];
    final points = [
      ..._uploaded,
      ..._queued,
    ].where((entry) => entry.date == date).map((entry) => entry.point);
    return data?.route(points) ?? JourneyRoute(points, const []);
  }

  void bind(WorkspaceMembership? member, {required bool verified}) {
    if (_disposed) return;
    final same =
        member?.workspaceId == _member?.workspaceId &&
        member?.clerkUserId == _member?.clerkUserId;
    if (same && verified == _verifiedMember) return;
    _verifiedMember = verified;
    if (!same) {
      _generation++;
      _member = member;
      _stop();
      _poll?.cancel();
      unawaited(_locationChanges?.cancel());
      _locationChanges = null;
      _cacheRead = false;
      _storageReady = false;
      _queued.clear();
      _uploaded.clear();
      _days.clear();
      _dayErrors.clear();
      _dayErrorMessages.clear();
      contextError = null;
      _loadingDays.clear();
      _requestedDays.clear();
      _visitRefreshes.clear();
      context = null;
      status = JourneyStatus.loading;
      offline = false;
      incompleteSync = false;
      _timeOffset = Duration.zero;
      _lastRecorded = null;
      _poll = member == null
          ? null
          : Timer.periodic(
              const Duration(seconds: 30),
              (_) => unawaited(refresh()),
            );
      if (member != null) {
        final generation = _generation;
        _locationChanges = device.serviceChanges.listen((enabled) {
          if (!_current(generation)) return;
          if (!enabled) {
            _stop();
            status = JourneyStatus.locationOff;
            notifyListeners();
          }
          unawaited(refresh());
        }, onError: (Object _, StackTrace _) {});
      }
    }
    notifyListeners();
    if (member != null) unawaited(refresh());
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  Future<void> refresh() {
    if (_disposed || _member == null) return Future.value();
    if (_refreshing case final running?) {
      _needsRefresh = true;
      return running;
    }
    final running = _refreshLoop();
    _refreshing = running.whenComplete(() => _refreshing = null);
    return _refreshing!;
  }

  Future<void> _refreshLoop() async {
    do {
      _needsRefresh = false;
      final member = _member;
      if (_disposed || member == null) return;
      await _refresh(member, _generation);
    } while (_needsRefresh);
  }

  Future<void> _refresh(WorkspaceMembership member, int generation) async {
    if (!_cacheRead) {
      try {
        final pending = await store.pending(member);
        final cached = await store.readContext(member);
        final cachedDay = cached == null
            ? null
            : await store.readActiveDay(member);
        if (!_current(generation)) return;
        _queued.addAll(pending);
        context = cached;
        _cacheRead = true;
        _storageReady = true;
        if (cached != null) {
          if (cachedDay?.date == cached.currentDate &&
              cachedDay?.context.session?.id == cached.session?.id) {
            _days[cached.currentDate] = cachedDay!;
          }
          offline = true;
          await _checkLocation(generation);
        }
      } catch (_) {
        if (!_current(generation)) return;
        _storageReady = false;
      }
    }
    if (!_current(generation)) return;

    final revision = _attendanceRevision;
    try {
      // The RPC also verifies membership when the app restored a cached
      // identity offline. That path never grants access to employee routes.
      final next = await service.journeyContext(member);
      if (!_current(generation) || revision != _attendanceRevision) return;
      final previousId = context?.session?.id;
      if (previousId != next.session?.id) {
        _stop();
        _lastRecorded = null;
        _days.remove(next.currentDate);
        _dayErrors.remove(next.currentDate);
        _dayErrorMessages.remove(next.currentDate);
        if (next.session != null) {
          _requestedDays.add(next.currentDate);
        }
      }
      context = next;
      contextError = null;
      _timeOffset = next.serverNow.difference(DateTime.now());
      offline = false;
      await _saveContext(member, next, generation);
    } on PostgrestException catch (error) {
      if (!_current(generation)) return;
      contextError = AttendanceService.loadError(error, 'workspace journey');
      offline = true;
      if (error.code == '42501' || error.code == 'PGRST301') {
        _stop();
        final denied = context?.after(AttendanceAction.checkout);
        context = null;
        _days.clear();
        _dayErrors.clear();
        _dayErrorMessages.clear();
        _uploaded.clear();
        if (denied != null) await _saveContext(member, denied, generation);
      }
    } catch (error) {
      if (!_current(generation)) return;
      offline = true;
      contextError = AttendanceService.loadError(error, 'workspace journey');
    }
    if (!_current(generation)) return;
    await _checkLocation(generation);
    if (!_current(generation) || offline) return;

    await _sync(member, generation);
    if (!_current(generation) || offline) return;
    final date = currentDate;
    final reload = {
      if (date != null && _requestedDays.contains(date)) date,
      ..._uploaded.map((point) => point.date),
    };
    for (final day in reload) {
      if (!_current(generation)) return;
      await loadDay(day);
    }
  }

  Future<void> _saveContext(
    WorkspaceMembership member,
    JourneyContext value,
    int generation,
  ) async {
    try {
      await store.saveContext(member, value);
      if (_current(generation) && _cacheRead) _storageReady = true;
    } catch (_) {
      if (_current(generation)) _storageReady = false;
    }
  }

  /// Apply confirmed local attendance mutations immediately, then reconcile
  /// with the server. A response started before the mutation cannot undo it.
  void attendanceChanged([AttendanceAction? action]) {
    final member = _member;
    if (member == null) return;
    _attendanceRevision++;
    final current = context;
    if (action != null && current != null) {
      final updated = current.after(action);
      context = updated;
      if (updated.session == null || updated.session!.pausedForBreak) _stop();
      unawaited(_saveContext(member, updated, _generation));
      unawaited(_checkLocation(_generation));
    }
    unawaited(refresh());
  }

  /// Apply a newly confirmed check-in session immediately so Visits does not
  /// briefly render the pre-check-in prompt before the server context reloads.
  void checkedIn(AttendanceSession session, {AttendanceWorksite? worksite}) {
    final member = _member;
    if (member == null || _disposed) return;
    _attendanceRevision++;
    final current = context;
    final effectiveSite = worksite ?? current?.worksite;
    final offset = current?.utcOffset ?? Duration.zero;
    final localIn = session.checkedInAt.toUtc().add(offset);
    final today =
        current?.today ?? DateTime(localIn.year, localIn.month, localIn.day);
    final nextJson = <String, dynamic>{
      'server_now': (current?.serverNow ?? DateTime.now())
          .toUtc()
          .toIso8601String(),
      'today': attendanceDate(today),
      'time_zone': current?.timeZone ?? 'UTC',
      'utc_offset_seconds': offset.inSeconds,
      'worksite': effectiveSite != null
          ? {
              'id': effectiveSite.id,
              'name': effectiveSite.name,
              'address': effectiveSite.address,
              'latitude': effectiveSite.latitude,
              'longitude': effectiveSite.longitude,
              'radius_m': effectiveSite.radius,
              'max_accuracy_m': effectiveSite.maxAccuracy,
              'max_fix_age_seconds': effectiveSite.maxFixAge.inSeconds,
              'selfie_required': effectiveSite.selfieRequired,
            }
          : current?.json['worksite'],
      'active': {
        'id': session.id,
        'date': attendanceDate(today),
        'check_in': session.checkedInAt.toUtc().toIso8601String(),
        'ends_at': session.checkedInAt
            .toUtc()
            .add(const Duration(hours: 16))
            .toIso8601String(),
        'enabled': true,
        'on_break': false,
        'track_breaks': false,
        'max_accuracy_m': effectiveSite?.maxAccuracy ?? 50,
      },
    };
    final updated = JourneyContext.fromJson(nextJson);
    if (current?.session?.id != session.id) {
      _stop();
      _lastRecorded = null;
      _days.remove(today);
      _dayErrors.remove(today);
      _dayErrorMessages.remove(today);
    }
    context = updated;
    contextError = null;
    _requestedDays.add(today);
    notifyListeners();
    unawaited(_saveContext(member, updated, _generation));
    unawaited(_checkLocation(_generation));
    unawaited(refresh());
  }

  DateTime get _now => DateTime.now().add(_timeOffset);

  JourneyStatus? _sessionStatus() {
    if (context == null) return JourneyStatus.unavailable;
    final session = context?.session;
    if (session == null) return JourneyStatus.ready;
    if (!session.enabled) return JourneyStatus.disabledByWorkspace;
    if (session.endsAt == null || !_now.isBefore(session.endsAt!)) {
      return JourneyStatus.outsideWorkday;
    }
    if (session.pausedForBreak) return JourneyStatus.breakPaused;
    if (!_storageReady) return JourneyStatus.storageUnavailable;
    return null;
  }

  Future<void> _checkLocation(int generation) async {
    var next = _sessionStatus();
    if (next == null) {
      try {
        _location = await device.status();
      } catch (_) {
        _location = JourneyLocation.unavailable;
      }
      if (!_current(generation)) return;
      next =
          _sessionStatus() ??
          switch (_location) {
            JourneyLocation.off => JourneyStatus.locationOff,
            JourneyLocation.denied ||
            JourneyLocation.settings ||
            JourneyLocation.unavailable => JourneyStatus.permissionDenied,
            JourneyLocation.whileInUse when !_foreground =>
              JourneyStatus.foregroundOnly,
            JourneyLocation.always when !_foreground && _positions == null =>
              JourneyStatus.foregroundOnly,
            _ => null,
          };
    }
    if (next != null) {
      _stop();
      status = next;
    } else {
      final background = backgroundAllowed;
      if (_positions == null || background != _backgroundStream) {
        _stop();
        _segment = _uuid.v4();
        _backgroundStream = background;
        final segment = _segment!;
        status = JourneyStatus.weakGps;
        try {
          _positions = device
              .positions(background: background)
              .listen(
                (fix) => unawaited(_record(fix, segment, generation)),
                onError: (Object _, StackTrace _) =>
                    _streamEnded(segment, generation),
                onDone: () => _streamEnded(segment, generation),
              );
        } catch (_) {
          _streamEnded(segment, generation);
        }
      } else if (_lastRecorded != null &&
          _now.difference(_lastRecorded!) > const Duration(minutes: 1)) {
        status = JourneyStatus.weakGps;
      }
    }
    if (_current(generation)) notifyListeners();
  }

  void _streamEnded(String segment, int generation) {
    if (!_current(generation) || _segment != segment) return;
    _stop();
    status = JourneyStatus.weakGps;
    notifyListeners();
    // Recheck permissions now. A transient stream failure retries on the poll.
    unawaited(_checkInterrupted(generation));
  }

  Future<void> _checkInterrupted(int generation) async {
    try {
      final location = await device.status();
      if (!_current(generation) || _positions != null) return;
      _location = location;
      if (location == JourneyLocation.off) {
        status = JourneyStatus.locationOff;
      } else if (location == JourneyLocation.denied ||
          location == JourneyLocation.settings) {
        status = JourneyStatus.permissionDenied;
      }
      notifyListeners();
    } catch (_) {
      // Leave the interrupted state visible and try again on resume or poll.
    }
  }

  void _stop() {
    _segment = null;
    unawaited(_positions?.cancel());
    _positions = null;
  }

  Future<void> _record(
    AttendanceFix fix,
    String segment,
    int generation,
  ) async {
    final session = context?.session;
    final member = _member;
    if (!_current(generation) ||
        _segment != segment ||
        member == null ||
        session == null) {
      return;
    }
    if (_sessionStatus() case final pause?) {
      _stop();
      status = pause;
      notifyListeners();
      return;
    }
    final at = fix.capturedAt.toUtc().add(_timeOffset);
    if (at.isBefore(session.checkIn) ||
        !at.isBefore(session.endsAt!) ||
        _now.difference(at) > const Duration(seconds: 60) ||
        at.isAfter(_now.add(const Duration(seconds: 5)))) {
      return;
    }
    if (!fix.accuracy.isFinite ||
        fix.accuracy < 0 ||
        fix.accuracy > session.maxAccuracy ||
        !fix.latitude.isFinite ||
        fix.latitude.abs() > 90 ||
        !fix.longitude.isFinite ||
        fix.longitude.abs() > 180) {
      status = JourneyStatus.weakGps;
      notifyListeners();
      return;
    }
    final last = _lastRecorded;
    if (last != null && at.difference(last) < const Duration(seconds: 15)) {
      return;
    }
    _lastRecorded = at;
    final event = QueuedJourneyPoint(
      session.date,
      JourneyPoint(
        id: _uuid.v4(),
        sessionId: session.id,
        segmentId: segment,
        time: at,
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracy: fix.accuracy,
      ),
    );
    try {
      await store.add(member, event);
      if (!_current(generation)) return;
      _queued.add(event);
      if (_segment == segment) status = JourneyStatus.recording;
    } catch (_) {
      if (!_current(generation)) return;
      _storageReady = false;
      _stop();
      status = JourneyStatus.storageUnavailable;
    }
    notifyListeners();
  }

  Future<void> _sync(WorkspaceMembership member, int generation) async {
    for (var batch = 0; _queued.isNotEmpty && batch < 5; batch++) {
      final session = _queued.first.point.sessionId;
      final events = _queued
          .where((event) => event.point.sessionId == session)
          .take(150)
          .toList();
      final ids = events.map((event) => event.point.id).toSet();
      Set<String> accepted;
      try {
        accepted = await service.uploadJourney(
          member,
          session,
          events.map((event) => event.point).toList(),
        );
      } on PostgrestException catch (error) {
        if (error.message != 'attendance_session_unavailable') {
          if (_current(generation)) offline = true;
          break;
        }
        accepted = const {};
      } catch (_) {
        if (_current(generation)) offline = true;
        break;
      }
      if (!_current(generation)) return;
      try {
        await store.remove(member, ids);
      } catch (_) {
        if (_current(generation)) incompleteSync = true;
        break;
      }
      if (!_current(generation)) return;
      _queued.removeWhere((event) => ids.contains(event.point.id));
      _uploaded.addAll(
        events.where((event) => accepted.contains(event.point.id)),
      );
      incompleteSync = incompleteSync || accepted.length != ids.length;
    }
    if (_current(generation)) notifyListeners();
  }

  void refreshVisits(DateTime date) {
    if (_loadingDays.contains(date)) {
      _visitRefreshes.add(date);
    } else {
      unawaited(loadDay(date));
    }
  }

  Future<void> loadDay(DateTime date) async {
    final member = _member;
    if (member == null || (!_verifiedMember && (offline || context == null))) {
      return;
    }
    _requestedDays.add(date);
    if (!_loadingDays.add(date)) return;
    final generation = _generation;
    _dayErrors.remove(date);
    _dayErrorMessages.remove(date);
    notifyListeners();
    try {
      final data = await service.journey(member, date);
      if (!_current(generation)) return;
      _days.remove(date);
      _days[date] = data;
      _dayErrors.remove(date);
      _dayErrorMessages.remove(date);
      if (_days.length > 12) _days.remove(_days.keys.first);
      final active = context?.session;
      if (active != null &&
          data.date == active.date &&
          data.context.session?.id == active.id) {
        try {
          await store.saveActiveDay(member, data);
        } catch (_) {
          // Upload durability is handled separately from the playback cache.
        }
      }
      if (!_current(generation)) return;
      _uploaded.removeWhere(
        (event) =>
            event.date == date &&
            data.points.any((point) => point.id == event.point.id),
      );
    } catch (error) {
      if (_current(generation)) {
        _dayErrors.add(date);
        _dayErrorMessages[date] = AttendanceService.loadError(error, 'journey');
      }
    } finally {
      if (_current(generation)) {
        _loadingDays.remove(date);
        notifyListeners();
        if (_visitRefreshes.remove(date)) unawaited(loadDay(date));
      }
    }
  }

  Future<void> resolveLocation() async {
    try {
      await device.resolve(_location);
    } catch (_) {
      // The platform may require opening its settings manually.
    }
    await refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_checkLocation(_generation));
      unawaited(refresh());
    } else if (!backgroundAllowed && _positions != null) {
      _stop();
      status = JourneyStatus.foregroundOnly;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    unawaited(_locationChanges?.cancel());
    _stop();
    super.dispose();
  }
}
