import 'dart:async';
import 'dart:typed_data';

import 'package:attendence_poc/config/supabase_config.dart';
import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/attendance.dart';
import 'package:attendence_poc/models/attendance_history.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/services/attendance_device.dart';
import 'package:attendence_poc/services/attendance_service.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'fixtures/workspace_fixture.dart';

class _SessionAuth extends AuthService {
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'user_fixture', firstName: 'Arjun');
}

class _Device extends AttendanceDevice {
  double lon = 72;
  double accuracy = 9;
  bool denied = false;
  bool disabled = false;
  int selfies = 0;
  Uint8List? capture = Uint8List.fromList([1, 2, 3]);

  @override
  Future<AttendanceFix> locate({required bool requestPermission}) async {
    if (disabled) throw LocationProblem.disabled;
    if (denied) throw LocationProblem.permission;
    return AttendanceFix(
      latitude: 23,
      longitude: lon,
      accuracy: accuracy,
      capturedAt: DateTime.now(),
    );
  }

  @override
  Future<Uint8List?> captureSelfie(BuildContext context) async {
    selfies++;
    return capture;
  }
}

class _Attendance extends AttendanceService {
  _Attendance({bool selfieRequired = true})
    : site = AttendanceWorksite(
        id: 'office',
        name: 'Head Office',
        latitude: 23,
        longitude: 72,
        radius: 100,
        maxAccuracy: 25,
        maxFixAge: const Duration(minutes: 2),
        selfieRequired: selfieRequired,
      );
  final AttendanceWorksite site;
  AttendanceSession? session;
  Completer<void>? firstLoad;
  Completer<void>? submitGate;
  bool loseResponse = false;
  bool pending = false;
  final requests = <String>[];
  int remoteRequests = 0;

  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async {
    await firstLoad?.future;
    final now = DateTime.now();
    return AttendanceDashboard(
      serverNow: now,
      worksite: site,
      session: session,
      remotePending: pending,
      plan: [AttendancePlanItem(title: 'Visit fixture', startsAt: now)],
    );
  }

  @override
  Future<AttendanceSession> checkIn(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    String? note,
    Uint8List? selfie,
  }) async {
    requests.add(requestId);
    await submitGate?.future;
    final result = session ??= AttendanceSession(
      id: 'persisted-session',
      checkedInAt: DateTime.now(),
      worksiteName: site.name,
    );
    if (loseResponse) {
      loseResponse = false;
      throw TimeoutException('Response lost after commit');
    }
    return result;
  }

  bool routeOffline = false;
  @override
  Future<Map<String, dynamic>> officeRoute(
    WorkspaceMembership member,
    AttendanceFix origin,
  ) async {
    if (routeOffline) throw TimeoutException('offline');
    return {
      'metres': 900,
      'seconds': 180,
      'coordinates': [
        [origin.longitude, origin.latitude],
        [site.longitude, site.latitude],
      ],
    };
  }

  @override
  Future<void> requestRemote(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    required String reason,
  }) async {
    remoteRequests++;
    pending = true;
  }
}

class _Workday extends _Attendance {
  _Workday() : super(selfieRequired: false);

  final date = DateTime(2026, 12, 9);
  String? holiday;
  String? leave;
  bool missed = false;
  bool checkedOut = false;
  bool breakTaken = false;
  bool pendingCorrection = false;
  AttendanceBreak? activeBreak;
  final mutations = <AttendanceAction>[];

  Map<String, dynamic> get day => {
    'date': attendanceDate(date),
    'status': holiday != null
        ? 'holiday'
        : leave != null
        ? 'leave'
        : session == null
        ? 'scheduled'
        : 'present',
    'holiday': holiday,
    'leave': leave,
    'local_in': session == null ? null : '09:00',
    'local_out': checkedOut ? '18:00' : null,
    'work_seconds': checkedOut ? 28800 : 0,
    'break_seconds': breakTaken ? 3600 : 0,
    'open': session != null && !checkedOut,
    'missed_checkout': missed,
    'active_break': activeBreak == null
        ? null
        : {
            'id': activeBreak!.id,
            'kind': activeBreak!.kind.name,
            'started_at': activeBreak!.startedAt.toIso8601String(),
          },
    'sessions': [
      if (session case final value?)
        {
          'id': value.id,
          'site': value.worksiteName,
          'local_in': '09:00',
          'local_out': checkedOut ? '18:00' : null,
        },
    ],
    'timeline': [
      if (session != null) {'label': 'Checked in', 'local_time': '09:00'},
      if (breakTaken) ...[
        {'label': 'Lunch break started', 'local_time': '12:00'},
        {'label': 'Lunch break ended', 'local_time': '13:00'},
      ],
      if (checkedOut) {'label': 'Checked out', 'local_time': '18:00'},
    ],
    if (pendingCorrection)
      'correction': {'id': 'fixture-request', 'status': 'pending'},
  };

  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async {
    final current = AttendanceDay.fromJson(day);
    return AttendanceDashboard(
      serverNow: DateTime.now(),
      worksite: site,
      session: checkedOut ? null : session,
      day: current,
      activeDay: current.open ? current : null,
    );
  }

  @override
  Future<AttendanceDay> mutate(
    WorkspaceMembership member,
    String sessionId,
    String requestId,
    AttendanceAction action, {
    BreakKind? kind,
    String? breakId,
    String? note,
  }) async {
    mutations.add(action);
    switch (action) {
      case AttendanceAction.breakStart:
        activeBreak = AttendanceBreak.fromJson({
          'id': 'persistent-break',
          'kind': kind!.name,
          'started_at': DateTime.now().toIso8601String(),
        });
      case AttendanceAction.resume:
        expect(breakId, activeBreak!.id);
        activeBreak = null;
        breakTaken = true;
      case AttendanceAction.checkout:
        checkedOut = true;
    }
    return AttendanceDay.fromJson(day);
  }

  @override
  Future<AttendanceMonth> month(
    WorkspaceMembership member, {
    DateTime? month,
  }) async {
    final start = DateTime(date.year, date.month);
    return AttendanceMonth.fromJson({
      'month': attendanceDate(start),
      'today': attendanceDate(date),
      'time_zone': 'Asia/Kolkata',
      'days': [
        for (var index = 1; index <= 31; index++)
          index == date.day
              ? day
              : {
                  'date': attendanceDate(
                    DateTime(date.year, date.month, index),
                  ),
                  'status': 'off',
                  'open': false,
                  'missed_checkout': false,
                  'work_seconds': 0,
                  'break_seconds': 0,
                },
      ],
    });
  }

  @override
  Future<void> submitCorrection(
    WorkspaceMembership member, {
    required String requestId,
    required DateTime date,
    required String? sessionId,
    required CorrectionKind kind,
    required String localIn,
    required String localOut,
    required bool nextDay,
    required String reason,
    AttendanceProof? proof,
  }) async {
    expect(sessionId, session!.id);
    expect(reason, 'Please review the recorded punches.');
    pendingCorrection = true;
  }
}

class _MissingSiteAttendance extends _Attendance {
  _MissingSiteAttendance() : super(selfieRequired: false);

  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async =>
      AttendanceDashboard(serverNow: DateTime.now(), worksite: null);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(completedFirstRun));

  Future<void> launch(
    WidgetTester tester,
    _Attendance service,
    _Device device,
  ) async {
    await tester.pumpWidget(
      AttendancePocApp(
        authService: _SessionAuth(),
        workspaceService: const MemberWorkspaceFixture(),
        devicePermissionService: const GrantedDevicePermissionsFixture(),
        attendanceService: service,
        attendanceDevice: device,
      ),
    );
    await tester.pump(FirstRunController.splashDuration);
    await tester.pumpAndSettle();
    await confirmAndroidSetup(tester);
  }

  Future<void> openCheckIn(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
    await tester.pumpAndSettle();
  }

  for (final holiday in [true, false]) {
    testWidgets(
      holiday ? 'Holiday removes check-in' : 'Approved leave replaces check-in',
      (tester) async {
        final service = _Workday();
        if (holiday) {
          service.holiday = 'Company holiday';
        } else {
          service.leave = 'Casual leave';
        }
        await launch(tester, service, _Device());
        expect(
          find.text(holiday ? 'Company holiday' : 'Casual leave'),
          findsOneWidget,
        );
        expect(find.widgetWithText(FilledButton, 'Check in'), findsNothing);
      },
    );
  }

  testWidgets(
    'Missed checkout opens recovery and attendance report sheet is scrollable',
    (tester) async {
      final service = _Workday()
        ..missed = true
        ..session = AttendanceSession(
          id: 'open',
          checkedInAt: DateTime(2026, 12, 9, 9),
          worksiteName: 'Office',
        );
      await launch(tester, service, _Device());
      expect(find.text('Missed check-out'), findsOneWidget);
      await tester.tap(find.text('Check out now'));
      await tester.pumpAndSettle();
      expect(find.text('Resolve missed check-out'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attendance'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Download report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excel (.xlsx)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Download'));
      expect(find.text('Download').hitTestable(), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Shifts & holidays'));
      await tester.pumpAndSettle();
      expect(find.text('Shifts & holidays'), findsOneWidget);
    },
  );

  Finder confirm() => find.widgetWithText(FilledButton, 'Confirm check-in');
  Finder refresh() => find.widgetWithText(TextButton, 'Refresh location');

  testWidgets(
    'skeleton, selfie cancellation, one check-in on repeated taps, and on-duty restart',
    (tester) async {
      final service = _Attendance()..firstLoad = Completer<void>();
      final device = _Device()..capture = null;
      await launch(tester, service, device);
      expect(find.bySemanticsLabel('Loading attendance'), findsOneWidget);
      service.firstLoad!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Visit fixture'), findsOneWidget);
      await openCheckIn(tester);
      expect(find.text('GPS accuracy: ±9 m'), findsOneWidget);
      expect(find.text('Distance from office: 0 m'), findsOneWidget);
      await tester.tap(confirm());
      await tester.pumpAndSettle();
      expect(find.textContaining('Selfie cancelled'), findsOneWidget);
      expect(service.requests, isEmpty);

      device.capture = Uint8List.fromList([1, 2, 3]);
      service.submitGate = Completer<void>();
      await tester.ensureVisible(confirm());
      await tester.tap(confirm());
      await tester.tap(confirm());
      await tester.pump();
      expect(service.requests, hasLength(1));
      expect(device.selfies, 2);
      service.submitGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('You’re checked in!'), findsOneWidget);
      await tester.tap(find.text('Go to home'));
      await tester.pumpAndSettle();
      expect(find.text('On duty'), findsOneWidget);

      final started = service.session!.checkedInAt;
      await tester.pumpWidget(const SizedBox.shrink());
      await launch(tester, service, device);
      expect(find.text('On duty'), findsOneWidget);
      expect(service.session!.checkedInAt, started);
      expect(service.requests, hasLength(1));
    },
  );

  testWidgets(
    'permission denial, weak GPS and separate outside-geofence remote request',
    (tester) async {
      final service = _Attendance(selfieRequired: false);
      final device = _Device()..denied = true;
      await launch(tester, service, device);
      await openCheckIn(tester);
      expect(find.textContaining('Allow location access'), findsOneWidget);
      device.denied = false;
      device.accuracy = 48;
      await tester.tap(find.text('Allow location'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Weak GPS signal'), findsOneWidget);
      expect(find.text('GPS accuracy: ±48 m'), findsOneWidget);
      expect(confirm(), findsNothing);

      device.accuracy = 12;
      device.lon = 72.005;
      await tester.tap(refresh());
      await tester.pumpAndSettle();
      expect(find.text('GPS accuracy: ±12 m'), findsOneWidget);
      expect(
        find.textContaining('outside the worksite geofence'),
        findsOneWidget,
      );
      expect(confirm(), findsNothing);
      await tester.ensureVisible(find.text('Request Remote Work Permission'));
      await tester.tap(find.text('Request Remote Work Permission'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('remote_reason_field')),
        'Customer visit',
      );
      await tester.ensureVisible(find.text('Submit request'));
      await tester.tap(find.text('Submit request'));
      await tester.pumpAndSettle();
      expect(find.text('Request submitted'), findsOneWidget);
      expect(service.remoteRequests, 1);
      expect(service.session, isNull);
    },
  );

  testWidgets(
    'GPS disabled, offline directions, route retry and arrival at office',
    (tester) async {
      final device = _Device()..disabled = true;
      final service = _Attendance(selfieRequired: false)..routeOffline = true;
      await launch(tester, service, device);
      await openCheckIn(tester);
      expect(find.textContaining('Turn on location services'), findsOneWidget);
      device.disabled = false;
      device.lon = 72.005;
      await tester.tap(refresh());
      await tester.pumpAndSettle();
      final go = find.text('Go to Office');
      await tester.ensureVisible(go);
      await tester.tap(go);
      await tester.pumpAndSettle();
      expect(find.textContaining('Directions unavailable'), findsOneWidget);
      service.routeOffline = false;
      await tester.ensureVisible(go);
      await tester.tap(go);
      await tester.pumpAndSettle();
      expect(find.textContaining('900 m by road'), findsOneWidget);
      device.lon = 72;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Office location verified'), findsOneWidget);
      expect(go, findsNothing);
      expect(service.requests, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('each new session at an optional site requires a fresh selfie', (
    tester,
  ) async {
    final service = _Attendance(selfieRequired: false);
    final device = _Device();
    await launch(tester, service, device);
    await openCheckIn(tester);
    await tester.tap(confirm());
    await tester.pumpAndSettle();
    expect(service.session, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    service.session = null;
    device.capture = null;
    await launch(tester, service, device);
    await openCheckIn(tester);
    await tester.tap(confirm());
    await tester.pumpAndSettle();
    expect(device.selfies, 2);
    expect(service.requests, hasLength(1));
    expect(service.session, isNull);
    device.capture = Uint8List.fromList([4, 5, 6]);
    await tester.ensureVisible(confirm());
    await tester.tap(confirm());
    await tester.pumpAndSettle();
    expect(service.requests.toSet(), hasLength(2));
  });

  testWidgets('retry after a lost response reuses the same check-in request', (
    tester,
  ) async {
    final service = _Attendance(selfieRequired: false)..loseResponse = true;
    await launch(tester, service, _Device());
    await openCheckIn(tester);
    await tester.tap(confirm());
    await tester.pumpAndSettle();
    expect(find.textContaining('Couldn’t submit check-in'), findsOneWidget);
    final id = service.session!.id;
    await tester.tap(confirm());
    await tester.pumpAndSettle();
    expect(find.text('You’re checked in!'), findsOneWidget);
    expect(service.requests, hasLength(2));
    expect(service.requests.toSet(), hasLength(1));
    expect(service.session!.id, id);
  });

  testWidgets(
    'full workday restores a break, checks out, and keeps pending corrections out of totals',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _Workday();
      final device = _Device();
      await launch(tester, service, device);
      await openCheckIn(tester);
      await tester.tap(confirm());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go to home'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take break'));
      await tester.pumpAndSettle();
      expect(find.text('Lunch break'), findsOneWidget);
      final start = find.widgetWithText(FilledButton, 'Start break');
      await tester.ensureVisible(start);
      final startPoint = tester.getCenter(start);
      await tester.tapAt(startPoint);
      await tester.tapAt(startPoint);
      await tester.pumpAndSettle();
      expect(find.text('On break · Lunch break'), findsOneWidget);
      expect(service.mutations, [AttendanceAction.breakStart]);
      await tester.pumpWidget(const SizedBox.shrink());
      await launch(tester, service, device);
      expect(find.text('On break · Lunch break'), findsOneWidget);
      await tester.tap(find.text('End break'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check out'));
      await tester.pumpAndSettle();
      expect(find.text('Check out for today?'), findsOneWidget);
      final checkout = find.widgetWithText(FilledButton, 'Check out').last;
      await tester.ensureVisible(checkout);
      final checkoutPoint = tester.getCenter(checkout);
      await tester.tapAt(checkoutPoint);
      await tester.tapAt(checkoutPoint);
      await tester.pumpAndSettle();
      expect(find.text('Great work today, Arjun!'), findsOneWidget);
      expect(find.text('8 h 0 min'), findsOneWidget);
      expect(find.text('1 h 0 min'), findsOneWidget);
      expect(service.mutations, [
        AttendanceAction.breakStart,
        AttendanceAction.resume,
        AttendanceAction.checkout,
      ]);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Day complete'), findsOneWidget);
      await tester.tap(find.text('Attendance'));
      await tester.pumpAndSettle();
      final date = find.byKey(const ValueKey('2026-12-09'));
      await tester.ensureVisible(date);
      await tester.tap(date);
      await tester.pumpAndSettle();
      expect(find.text('8 h 0 min'), findsOneWidget);
      expect(find.text('1 h 0 min'), findsOneWidget);
      expect(find.text('Lunch break ended'), findsOneWidget);
      await tester.tap(find.text('Request regularisation'));
      await tester.pumpAndSettle();
      expect(find.text('Regularise attendance'), findsOneWidget);
      final reason = find.widgetWithText(TextFormField, 'Reason');
      await tester.ensureVisible(reason);
      await tester.enterText(reason, 'Please review the recorded punches.');
      await tester.tap(find.text('Submit request'));
      await tester.pumpAndSettle();
      expect(find.text('Regularisation pending review'), findsOneWidget);
      expect(find.text('8 h 0 min'), findsOneWidget);
    },
  );

  testWidgets(
    'surfaces clear missing-worksite notice and formats Supabase migration errors',
    (tester) async {
      expect(
        AttendanceService.loadError(
          const PostgrestException(message: 'missing rpc', code: 'PGRST202'),
          'attendance',
        ),
        contains('attendance migrations (PGRST202)'),
      );
      expect(
        AttendanceService.loadError(
          const PostgrestException(message: 'missing table', code: 'PGRST205'),
          'attendance',
        ),
        contains('attendance migrations (PGRST205)'),
      );
      expect(
        AttendanceService.loadError(
          const PostgrestException(message: 'denied', code: '42501'),
          'attendance',
        ),
        contains('could not be verified'),
      );
      expect(
        AttendanceService.loadError(
          const SupabaseConfigException('Supabase unavailable'),
          'attendance',
        ),
        'Supabase unavailable',
      );
      expect(
        AttendanceService.loadError(TimeoutException('slow'), 'attendance'),
        contains('Request timed out'),
      );

      await launch(tester, _MissingSiteAttendance(), _Device());
      expect(
        find.textContaining('No active worksite is configured'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Check in'))
            .onPressed,
        isNull,
      );
    },
  );
}
