import 'dart:async';
import 'dart:typed_data';

import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/controllers/journey_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/attendance.dart';
import 'package:attendence_poc/models/attendance_history.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/journey.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/services/attendance_device.dart';
import 'package:attendence_poc/services/attendance_service.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:attendence_poc/services/journey_device.dart';
import 'package:attendence_poc/services/journey_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/workspace_fixture.dart';

const _member = WorkspaceMembership(
  workspaceId: 'ad3a7920-88cf-4519-a100-4eed681dc94f',
  clerkUserId: 'user_fixture',
);

class _Store implements JourneyStore {
  final _contexts = <String, JourneyContext>{};
  final _routes = <String, JourneyDay>{};
  final _points = <String, Map<String, QueuedJourneyPoint>>{};

  String _key(WorkspaceMembership member) =>
      '${member.workspaceId}/${member.clerkUserId}';

  @override
  Future<JourneyContext?> readContext(WorkspaceMembership member) async =>
      _contexts[_key(member)];
  @override
  Future<void> saveContext(
    WorkspaceMembership member,
    JourneyContext context,
  ) async => _contexts[_key(member)] = context;
  @override
  Future<JourneyDay?> readActiveDay(WorkspaceMembership member) async =>
      _routes[_key(member)];
  @override
  Future<void> saveActiveDay(
    WorkspaceMembership member,
    JourneyDay day,
  ) async => _routes[_key(member)] = day;
  @override
  Future<List<QueuedJourneyPoint>> pending(WorkspaceMembership member) async =>
      _points[_key(member)]?.values.toList() ?? [];
  @override
  Future<void> add(WorkspaceMembership member, QueuedJourneyPoint event) async {
    _points.putIfAbsent(_key(member), () => {})[event.point.id] = event;
  }

  @override
  Future<void> remove(WorkspaceMembership member, Iterable<String> ids) async {
    for (final id in ids) {
      _points[_key(member)]?.remove(id);
    }
  }
}

class _Device extends JourneyDevice {
  final fixes = StreamController<AttendanceFix>.broadcast();
  final changes = StreamController<bool>.broadcast();
  JourneyLocation location = JourneyLocation.always;
  bool? background;

  @override
  Future<JourneyLocation> status({bool prompt = false}) async => location;
  @override
  Stream<bool> get serviceChanges => changes.stream;
  @override
  Stream<AttendanceFix> positions({required bool background}) {
    this.background = background;
    return fixes.stream;
  }

  @override
  Future<void> resolve(JourneyLocation location) async {
    this.location = JourneyLocation.always;
  }

  void emit(DateTime at, double longitude) => fixes.add(
    AttendanceFix(
      capturedAt: at,
      latitude: 23,
      longitude: longitude,
      accuracy: 5,
    ),
  );

  void dispose() {
    unawaited(fixes.close());
    unawaited(changes.close());
  }
}

class _Auth extends AuthService {
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'user_fixture', firstName: 'Arjun');
}

class _CheckInDevice extends AttendanceDevice {
  @override
  Future<Uint8List?> captureSelfie(BuildContext context) async =>
      Uint8List.fromList([1, 2, 3]);

  @override
  Future<AttendanceFix> locate({required bool requestPermission}) async =>
      AttendanceFix(
        latitude: 23,
        longitude: 72,
        accuracy: 5,
        capturedAt: DateTime.now(),
      );
}

class _Service extends AttendanceService {
  final date = DateUtils.dateOnly(DateTime.now());
  final started = DateTime.now().subtract(const Duration(hours: 1));
  final sent = <List<String>>[];
  final recorded = <String, JourneyPoint>{};
  bool active = false;
  bool connected = true;
  bool loseReceipt = false;
  bool onBreak = false;

  static const site = {
    'id': 'office',
    'name': 'Head Office',
    'latitude': 23,
    'longitude': 72,
    'radius_m': 100,
    'max_accuracy_m': 50,
    'max_fix_age_seconds': 120,
    'selfie_required': false,
  };

  Map<String, dynamic> get _context => {
    'server_now': DateTime.now().toUtc().toIso8601String(),
    'today': attendanceDate(date),
    'time_zone': 'UTC',
    'worksite': site,
    'active': active
        ? {
            'id': 'test-session',
            'date': attendanceDate(date),
            'check_in': started.toUtc().toIso8601String(),
            'ends_at': DateTime.now()
                .add(const Duration(hours: 2))
                .toUtc()
                .toIso8601String(),
            'enabled': true,
            'on_break': onBreak,
            'track_breaks': false,
            'max_accuracy_m': 50,
          }
        : null,
  };

  @override
  Future<JourneyContext> journeyContext(WorkspaceMembership member) async {
    if (!connected) throw TimeoutException('Offline fixture');
    return JourneyContext.fromJson(_context);
  }

  @override
  Future<JourneyDay> journey(WorkspaceMembership member, DateTime date) async {
    if (!connected) throw TimeoutException('Offline fixture');
    final current = date == this.date;
    final points = current
        ? recorded.values.toList()
        : [
            for (var index = 0; index < 2; index++)
              JourneyPoint(
                id: 'history-$index',
                sessionId: 'old-session',
                segmentId: 'old-segment',
                time: date.add(Duration(hours: 8, seconds: index * 20)),
                latitude: 23,
                longitude: 72 + index * .001,
                accuracy: 5,
              ),
          ];
    final route = JourneyRoute(points, const []);
    return JourneyDay.fromJson({
      ..._context,
      'date': attendanceDate(date),
      'points': points.map((point) => point.toJson()).toList(),
      'breaks': [],
      'distance_m': route.distance,
      'moving_seconds': route.movingSeconds,
      'visits': [
        {
          'title': current ? 'Scheduled warehouse visit' : 'Historical visit',
          'starts_at': date.toUtc().toIso8601String(),
          'local_time': '10:00',
        },
      ],
      'day': {
        'date': attendanceDate(date),
        'status': current && !active ? 'scheduled' : 'present',
        if (!current || active) 'local_in': '08:00',
        'open': current && active,
        'missed_checkout': false,
        'work_seconds': 0,
        'break_seconds': 0,
        'timeline': [
          if (!current || active)
            {'label': 'Checked in', 'local_time': '08:00'},
        ],
      },
    });
  }

  @override
  Future<Set<String>> uploadJourney(
    WorkspaceMembership member,
    String sessionId,
    List<JourneyPoint> points,
  ) async {
    if (!connected) throw TimeoutException('Offline fixture');
    sent.add(points.map((point) => point.id).toList());
    for (final point in points) {
      recorded.putIfAbsent(point.id, () => point);
    }
    if (loseReceipt) {
      loseReceipt = false;
      throw TimeoutException('Receipt lost after commit');
    }
    return points.map((point) => point.id).toSet();
  }

  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async =>
      AttendanceDashboard(
        serverNow: DateTime.now(),
        worksite: AttendanceWorksite.fromJson(site),
      );

  @override
  Future<AttendanceSession> checkIn(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    String? note,
    Uint8List? selfie,
  }) async {
    active = true;
    return AttendanceSession(
      id: 'test-session',
      checkedInAt: started,
      worksiteName: site.name,
    );
  }
}

void main() {
  testWidgets(
    'recording restores from durable queue and retries the same IDs after a lost receipt',
    (tester) async {
      final service = _Service();
      final store = _Store();
      final device = _Device();
      addTearDown(device.dispose);
      var tracker = JourneyController(service, store, device);
      addTearDown(() => tracker.dispose());
      tracker.bind(_member, verified: true);
      await tracker.refresh();
      expect(tracker.status, JourneyStatus.ready);
      expect(device.fixes.hasListener, isFalse);

      service.active = true;
      tracker.attendanceChanged();
      await tracker.refresh();
      final now = DateTime.now();
      device.emit(now.subtract(const Duration(seconds: 47)), 72);
      device.emit(now.subtract(const Duration(seconds: 28)), 72.001);
      await tester.pump();
      expect(tracker.status, JourneyStatus.recording);
      expect(device.background, isTrue);
      expect(tracker.route(service.date).distance, greaterThan(100));
      expect(await store.pending(_member), hasLength(2));

      service.loseReceipt = true;
      await tracker.refresh();
      final ids = service.sent.single;
      expect(tracker.offline, isTrue);
      expect(await store.pending(_member), hasLength(2));
      // Logout detaches the recorder and clears memory, preserving durable writes.
      tracker.bind(null, verified: false);
      await tester.pump();
      expect(device.fixes.hasListener, isFalse);
      expect(tracker.pendingCount, 0);
      expect(tracker.context, isNull);
      expect(await store.pending(_member), hasLength(2));
      tracker.dispose();

      service.connected = false;
      tracker = JourneyController(service, store, device);
      tracker.bind(_member, verified: false);
      await tracker.refresh();
      expect(tracker.offline, isTrue);
      expect(tracker.pendingCount, 2);
      expect(device.fixes.hasListener, isTrue);

      service.connected = true;
      await tracker.refresh();
      expect(service.sent.last, ids);
      expect(service.recorded, hasLength(2));
      expect(await store.pending(_member), isEmpty);
      expect(tracker.route(service.date).distance, closeTo(102.35, 1));

      service.onBreak = true;
      tracker.attendanceChanged(AttendanceAction.breakStart);
      await tracker.refresh();
      expect(tracker.status, JourneyStatus.breakPaused);
      expect(device.fixes.hasListener, isFalse);
      service.onBreak = false;
      tracker.attendanceChanged(AttendanceAction.resume);
      await tracker.refresh();
      device.location = JourneyLocation.off;
      device.changes.add(false);
      await tester.pump();
      await tracker.refresh();
      expect(tracker.status, JourneyStatus.locationOff);
      expect(device.fixes.hasListener, isFalse);
      await tracker.resolveLocation();
      expect(device.fixes.hasListener, isTrue);

      device.location = JourneyLocation.denied;
      tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tracker.refresh();
      expect(tracker.status, JourneyStatus.permissionDenied);
      expect(device.fixes.hasListener, isFalse);
      service.active = false;
      tracker.attendanceChanged(AttendanceAction.checkout);
      await tracker.refresh();
      expect(tracker.status, JourneyStatus.ready);
      expect(tracker.context?.session, isNull);
      tracker.bind(null, verified: false);
    },
  );

  testWidgets(
    'Visits opens Journey before check-in, shows a paused warning, and replays history',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues(completedFirstRun);
      final service = _Service();
      final device = _Device();
      addTearDown(device.dispose);
      await tester.pumpWidget(
        AttendancePocApp(
          authService: _Auth(),
          workspaceService: const MemberWorkspaceFixture(),
          devicePermissionService: const GrantedDevicePermissionsFixture(),
          attendanceService: service,
          attendanceDevice: _CheckInDevice(),
          journeyDevice: device,
          journeyStore: _Store(),
        ),
      );
      await tester.pump(FirstRunController.splashDuration);
      await tester.pumpAndSettle();
      await confirmAndroidSetup(tester);
      await tester.tap(find.byKey(const ValueKey(EmployeeTab.visits)));
      await tester.pumpAndSettle();
      expect(find.text('Your journey starts at check-in'), findsOneWidget);
      await tester.tap(find.text('Check in now'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm check-in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go to home'));
      await tester.pumpAndSettle();
      final now = DateTime.now();
      device.emit(now.subtract(const Duration(seconds: 42)), 72);
      device.emit(now.subtract(const Duration(seconds: 22)), 72.001);
      await tester.pumpAndSettle();
      expect(find.textContaining('Live'), findsOneWidget);
      expect(find.text('0.1 km'), findsOneWidget);
      await tester.tap(find.text('Visits (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Scheduled warehouse visit'), findsOneWidget);
      await tester.tap(find.text('Stops (0)'));
      await tester.pumpAndSettle();
      expect(
        find.text('No stops of at least three minutes recorded.'),
        findsOneWidget,
      );
      device.location = JourneyLocation.off;
      device.changes.add(false);
      await tester.pumpAndSettle();
      expect(find.text('Tracking paused'), findsOneWidget);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(find.text('Tracking paused'), findsNothing);

      await tester.tap(find.textContaining('Today,'));
      await tester.pumpAndSettle();
      final yesterday = DateTime(
        service.date.year,
        service.date.month,
        service.date.day - 1,
      );
      tester
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(yesterday);
      await tester.tap(find.text('Show journey'));
      await tester.pumpAndSettle();
      expect(find.text('Play route'), findsOneWidget);
      await tester.tap(find.text('Play route'));
      await tester.pump();
      expect(find.text('Pause playback'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Play route'), findsOneWidget);
      await tester.tap(find.text('Visits (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Historical visit'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
