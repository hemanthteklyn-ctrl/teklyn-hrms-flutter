import 'dart:async';
import 'dart:typed_data';

import 'package:attendence_poc/controllers/attendance_controller.dart';
import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/attendance.dart';
import 'package:attendence_poc/models/attendance_history.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/journey.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/attendance/check_in_page.dart';
import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/screens/journey/journey_page.dart';
import 'package:attendence_poc/services/attendance_device.dart';
import 'package:attendence_poc/services/attendance_service.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:attendence_poc/services/journey_device.dart';
import 'package:attendence_poc/services/journey_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, StorageException;

import 'fixtures/workspace_fixture.dart';

class _RegressionAuth extends AuthService {
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'user_fixture', firstName: 'Arjun');
}

class _RegressionDevice extends AttendanceDevice {
  Uint8List? nextSelfie = Uint8List.fromList([1, 2, 3]);
  int captureCalls = 0;

  @override
  Future<AttendanceFix> locate({required bool requestPermission}) async =>
      AttendanceFix(
        latitude: 23,
        longitude: 72,
        accuracy: 8,
        capturedAt: DateTime.now(),
      );

  @override
  Future<Uint8List?> captureSelfie(BuildContext context) async {
    captureCalls++;
    return nextSelfie;
  }
}

class _MemoryJourneyStore implements JourneyStore {
  final _contexts = <String, JourneyContext>{};
  final _routes = <String, JourneyDay>{};
  final _points = <String, Map<String, QueuedJourneyPoint>>{};

  String _key(WorkspaceMembership m) => '${m.workspaceId}/${m.clerkUserId}';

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

class _RegressionJourneyDevice extends JourneyDevice {
  final _fixes = StreamController<AttendanceFix>.broadcast();
  final _changes = StreamController<bool>.broadcast();
  JourneyLocation currentLocation = JourneyLocation.always;

  @override
  Future<JourneyLocation> status({bool prompt = false}) async =>
      currentLocation;

  @override
  Stream<bool> get serviceChanges => _changes.stream;

  @override
  Stream<AttendanceFix> positions({required bool background}) => _fixes.stream;

  Future<void> dispose() async {
    await _fixes.close();
    await _changes.close();
  }
}

class _RegressionAttendanceService extends AttendanceService {
  _RegressionAttendanceService({this.selfieRequired = true});

  bool selfieRequired;
  final date = DateUtils.dateOnly(DateTime.now());
  AttendanceSession? session;
  AttendanceBreak? activeBreak;
  Completer<void>? mutateGate;
  Completer<void>? staleLoadGate;
  Object? nextCheckInError;
  Object? nextMutateError;
  Object? nextJourneyError;
  bool failLoadOnce = false;
  final checkInRequestIds = <String>[];
  final capturedSelfies = <Uint8List?>[];
  final mutateActions = <AttendanceAction>[];

  AttendanceWorksite get worksite => AttendanceWorksite(
    id: 'mahuva-site',
    name: 'Teklyn Solutions - Mahuva',
    latitude: 23,
    longitude: 72,
    radius: 100,
    maxAccuracy: 25,
    maxFixAge: const Duration(minutes: 2),
    selfieRequired: selfieRequired,
  );

  Map<String, dynamic> _dayJson() {
    final open = session != null;
    final brk = activeBreak;
    return {
      'date': attendanceDate(date),
      'status': open ? 'present' : 'scheduled',
      if (open) 'local_in': '09:00',
      'open': open,
      'missed_checkout': false,
      'work_seconds': 0,
      'break_seconds': 0,
      'active_break': brk == null
          ? null
          : {
              'id': brk.id,
              'kind': brk.kind.name,
              'started_at': brk.startedAt.toIso8601String(),
            },
      'sessions': [
        if (session case final s?)
          {'id': s.id, 'site': s.worksiteName, 'local_in': '09:00'},
      ],
      'timeline': [
        if (open) {'label': 'Checked in', 'local_time': '09:00'},
        if (brk != null)
          {'label': '${brk.kind.label} started', 'local_time': '11:00'},
      ],
    };
  }

  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async {
    await staleLoadGate?.future;
    if (failLoadOnce) {
      failLoadOnce = false;
      throw TimeoutException('Delayed reload failure');
    }
    final day = AttendanceDay.fromJson(_dayJson());
    return AttendanceDashboard(
      serverNow: DateTime.now(),
      worksite: worksite,
      session: session,
      day: day,
      activeDay: session == null ? null : day,
    );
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
        for (var d = 1; d <= 31; d++)
          d == date.day
              ? _dayJson()
              : {
                  'date': attendanceDate(DateTime(date.year, date.month, d)),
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
  Future<AttendanceSession> checkIn(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    String? note,
    Uint8List? selfie,
  }) async {
    checkInRequestIds.add(requestId);
    capturedSelfies.add(selfie);
    if (nextCheckInError case final err?) {
      nextCheckInError = null;
      throw err;
    }
    if ((site.selfieRequired || selfieRequired) &&
        (selfie == null || selfie.isEmpty)) {
      throw const PostgrestException(message: 'selfie_required', code: 'P0001');
    }
    return session = AttendanceSession(
      id: 'session-reg-1',
      checkedInAt: DateTime.now(),
      worksiteName: site.name,
      distanceFromOffice: 0,
      gpsAccuracy: fix.accuracy,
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
    mutateActions.add(action);
    await mutateGate?.future;
    if (nextMutateError case final err?) {
      nextMutateError = null;
      throw err;
    }
    switch (action) {
      case AttendanceAction.breakStart:
        activeBreak = AttendanceBreak.fromJson({
          'id': 'brk-1',
          'kind': (kind ?? BreakKind.lunch).name,
          'started_at': DateTime.now().toIso8601String(),
        });
      case AttendanceAction.resume:
        activeBreak = null;
      case AttendanceAction.checkout:
        session = null;
        activeBreak = null;
    }
    return AttendanceDay.fromJson(_dayJson());
  }

  Map<String, dynamic> _contextJson() => {
    'server_now': DateTime.now().toUtc().toIso8601String(),
    'today': attendanceDate(date),
    'time_zone': 'UTC',
    'worksite': {
      'id': worksite.id,
      'name': worksite.name,
      'latitude': worksite.latitude,
      'longitude': worksite.longitude,
      'radius_m': worksite.radius,
      'max_accuracy_m': worksite.maxAccuracy,
      'max_fix_age_seconds': worksite.maxFixAge.inSeconds,
      'selfie_required': selfieRequired,
    },
    'active': session == null
        ? null
        : {
            'id': session!.id,
            'date': attendanceDate(date),
            'check_in': session!.checkedInAt.toUtc().toIso8601String(),
            'ends_at': DateTime.now()
                .add(const Duration(hours: 12))
                .toUtc()
                .toIso8601String(),
            'enabled': true,
            'on_break': activeBreak != null,
            'track_breaks': false,
            'max_accuracy_m': 25,
          },
  };

  @override
  Future<JourneyContext> journeyContext(WorkspaceMembership member) async =>
      JourneyContext.fromJson(_contextJson());

  @override
  Future<JourneyDay> journey(WorkspaceMembership member, DateTime date) async {
    if (nextJourneyError case final err?) {
      nextJourneyError = null;
      throw err;
    }
    return JourneyDay.fromJson({
      ..._contextJson(),
      'date': attendanceDate(date),
      'points': const [],
      'breaks': const [],
      'distance_m': 0,
      'moving_seconds': 0,
      'visits': const [],
      'day': _dayJson(),
    });
  }
}

Future<void> _launchApp(
  WidgetTester tester,
  _RegressionAttendanceService service,
  _RegressionDevice device,
  _RegressionJourneyDevice journeyDevice,
  _MemoryJourneyStore journeyStore,
) async {
  await tester.pumpWidget(
    AttendancePocApp(
      authService: _RegressionAuth(),
      workspaceService: const MemberWorkspaceFixture(),
      devicePermissionService: const GrantedDevicePermissionsFixture(),
      attendanceService: service,
      attendanceDevice: device,
      journeyDevice: journeyDevice,
      journeyStore: journeyStore,
    ),
  );
  await tester.pump(FirstRunController.splashDuration);
  await tester.pumpAndSettle();
  await confirmAndroidSetup(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(completedFirstRun));

  group('Issue 1 — Required selfie check-in regressions', () {
    testWidgets(
      'cancelling required selfie leaves employee unchecked in and valid photo retry succeeds once',
      (tester) async {
        final service = _RegressionAttendanceService(selfieRequired: true);
        final device = _RegressionDevice()..nextSelfie = null;
        final journeyDevice = _RegressionJourneyDevice();
        addTearDown(journeyDevice.dispose);

        await _launchApp(
          tester,
          service,
          device,
          journeyDevice,
          _MemoryJourneyStore(),
        );

        await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
        await tester.pumpAndSettle();

        expect(find.text('Take a selfie'), findsOneWidget);
        final confirmBtn = find.widgetWithText(
          FilledButton,
          'Confirm check-in',
        );
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(device.captureCalls, 1);
        expect(find.textContaining('Selfie cancelled'), findsOneWidget);
        expect(service.session, isNull);
        expect(service.checkInRequestIds, isEmpty);

        // Storage upload failure after capture preserves photo & leaves unchecked in.
        device.nextSelfie = Uint8List.fromList([7, 8, 9]);
        service.nextCheckInError = const StorageException('upload failed');
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(device.captureCalls, 2);
        expect(service.checkInRequestIds, hasLength(1));
        expect(find.textContaining('upload your check-in selfie'), findsOne);
        expect(service.session, isNull);

        final retry = find.text('Retry');
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();

        expect(device.captureCalls, 2);
        expect(find.text('You’re checked in!'), findsOneWidget);
        expect(service.checkInRequestIds.toSet(), hasLength(1));
        expect(service.capturedSelfies.last, isNotEmpty);
        expect(service.session, isNotNull);
      },
    );

    test(
      'Production service rejects empty selfies even on a legacy optional site',
      () async {
        const member = WorkspaceMembership(
          workspaceId: 'ws-1',
          clerkUserId: 'user-1',
        );
        final service = _RegressionAttendanceService(selfieRequired: false);
        await expectLater(
          const AttendanceService().checkIn(
            member,
            service.worksite,
            AttendanceFix(
              latitude: 23,
              longitude: 72,
              accuracy: 8,
              capturedAt: DateTime.now(),
            ),
            requestId: 'req-1',
            selfie: Uint8List(0),
          ),
          throwsA(
            isA<PostgrestException>().having(
              (e) => e.message,
              'message',
              'selfie_required',
            ),
          ),
        );
      },
    );

    testWidgets(
      'legacy optional site requires a new capture after server rejection',
      (tester) async {
        final service = _RegressionAttendanceService(selfieRequired: false)
          ..nextCheckInError = const PostgrestException(
            message: 'selfie_required',
            code: 'P0001',
          );
        final device = _RegressionDevice()
          ..nextSelfie = Uint8List.fromList([4, 5, 6]);

        await tester.pumpWidget(
          MaterialApp(
            home: CheckInPage(
              member: const WorkspaceMembership(
                workspaceId: 'ws-1',
                clerkUserId: 'user-1',
              ),
              site: service.worksite,
              service: service,
              device: device,
              planCount: 0,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final confirmBtn = find.widgetWithText(
          FilledButton,
          'Confirm check-in',
        );
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(find.text('Take a selfie'), findsOneWidget);
        expect(find.textContaining('requires a selfie'), findsOneWidget);

        expect(device.captureCalls, 1);
        device.nextSelfie = Uint8List.fromList([9, 8, 7]);
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(device.captureCalls, 2);
        expect(service.checkInRequestIds.toSet(), hasLength(2));
        expect(service.capturedSelfies.last, [9, 8, 7]);
        expect(find.text('You’re checked in!'), findsOneWidget);
      },
    );
  });

  group('Issue 2 — Visits before/after check-in, zero GPS points & Retry', () {
    testWidgets(
      'shows pre-check-in prompt, immediately loads active zero-point waiting state after check-in, and retries failed journey load',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final service = _RegressionAttendanceService(selfieRequired: false);
        final device = _RegressionDevice();
        final journeyDevice = _RegressionJourneyDevice();
        addTearDown(journeyDevice.dispose);

        await _launchApp(
          tester,
          service,
          device,
          journeyDevice,
          _MemoryJourneyStore(),
        );

        // 1. Before check-in -> Visits shows check-in prompt.
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.visits)));
        await tester.pumpAndSettle();
        expect(find.text('Your journey starts at check-in'), findsOneWidget);

        // 2. Check in from Home and immediately switch to Visits with 0 GPS points.
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.home)));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm check-in'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Go to home'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey(EmployeeTab.visits)));
        await tester.pumpAndSettle();

        // Immediately shows active zero-point waiting state without restarting.
        expect(find.text('Your journey starts at check-in'), findsNothing);
        expect(find.text('Waiting for location'), findsOneWidget);
        expect(find.text('Checked in'), findsOneWidget);

        // A short screen may need to scroll to the timeline first.
        final timeline = find.descendant(
          of: find.byType(JourneyPage),
          matching: find.byType(ListView),
        );
        await tester.drag(timeline, const Offset(0, 500));
        await tester.pumpAndSettle();
        // Prime next journey() failure and pull to refresh -> actionable Retry.
        service.nextJourneyError = const PostgrestException(
          message: 'missing rpc',
          code: 'PGRST202',
        );
        await tester.fling(
          find.descendant(
            of: find.byType(JourneyPage),
            matching: find.byType(ListView),
          ),
          const Offset(0, 300),
          1000,
        );
        await tester.pumpAndSettle();

        expect(find.text('Waiting for location'), findsOneWidget);
        expect(find.textContaining('migrations (PGRST202)'), findsOneWidget);
        expect(find.text('Retry'), findsWidgets);

        await tester.tap(find.text('Retry').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('migrations (PGRST202)'), findsNothing);
        expect(find.text('Waiting for location'), findsOneWidget);
        expect(find.text('Checked in'), findsOneWidget);
      },
    );
  });

  group('Issue 3 — Break status across tabs, concurrency, reload & failures', () {
    test('AttendanceController prevents duplicate break starts, guards stale loads, and keeps confirmed state on errors', () async {
      const member = WorkspaceMembership(
        workspaceId: 'ws-1',
        clerkUserId: 'user-1',
      );
      final service = _RegressionAttendanceService(selfieRequired: false);
      service.session = AttendanceSession(
        id: 'session-reg-1',
        checkedInAt: DateTime.now(),
        worksiteName: service.worksite.name,
      );
      final controller = AttendanceController(service, member);
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.data?.activeDay?.activeBreak, isNull);

      // Start stale load BEFORE break start mutation and hold it open.
      service.staleLoadGate = Completer<void>();
      final staleLoad = controller.load();
      await Future<void>.delayed(Duration.zero);

      service.mutateGate = Completer<void>();
      final firstStart = controller.mutate(
        controller.data!.session!,
        'req-break-1',
        AttendanceAction.breakStart,
        kind: BreakKind.tea,
      );
      await Future<void>.delayed(Duration.zero);

      // Concurrent second break start while pending is rejected.
      await expectLater(
        controller.mutate(
          controller.data!.session!,
          'req-break-2',
          AttendanceAction.breakStart,
          kind: BreakKind.lunch,
        ),
        throwsStateError,
      );

      service.mutateGate!.complete();
      service.staleLoadGate!.complete();
      await Future.wait([firstStart, staleLoad]);

      expect(controller.data?.activeDay?.activeBreak?.kind, BreakKind.tea);

      // Even if post-mutation reload fails transiently, confirmed On break remains.
      service.failLoadOnce = true;
      final brk = controller.data!.activeDay!.activeBreak!;
      await controller.mutate(
        controller.data!.session!,
        'req-end-1',
        AttendanceAction.resume,
        breakId: brk.id,
      );
      expect(controller.data?.activeDay?.activeBreak, isNull);

      // Start again cleanly, then verify failed start keeps last confirmed status.
      service.nextMutateError = TimeoutException('offline');
      await expectLater(
        controller.mutate(
          controller.data!.session!,
          'req-break-fail',
          AttendanceAction.breakStart,
          kind: BreakKind.personal,
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(controller.data?.activeDay?.activeBreak, isNull);
    });

    testWidgets(
      'break status shows across Home, Attendance, Visits, survives background/reopen, and handles failure retry',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final service = _RegressionAttendanceService(selfieRequired: false)
          ..session = AttendanceSession(
            id: 'session-reg-1',
            checkedInAt: DateTime.now(),
            worksiteName: 'Teklyn Solutions - Mahuva',
          );
        final device = _RegressionDevice();
        final journeyDevice = _RegressionJourneyDevice();
        final journeyStore = _MemoryJourneyStore();
        addTearDown(journeyDevice.dispose);

        await _launchApp(tester, service, device, journeyDevice, journeyStore);
        expect(find.text('On duty'), findsOneWidget);

        // Start Lunch break on Home.
        await tester.tap(find.text('Take break'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Start break'));
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsOneWidget);
        expect(find.text('End break'), findsOneWidget);

        // Switch to Attendance tab -> shows On break · Lunch break + End break.
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.attendance)));
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsOneWidget);
        expect(find.text('End break'), findsOneWidget);

        // Switch to Visits tab -> shows On break · Lunch break + End break + paused tracking.
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.visits)));
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsWidgets);
        expect(find.text('End break'), findsOneWidget);

        // Background & resume preserves On break.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsWidgets);

        // Reopen entire app from persisted backend break -> On break survives.
        await tester.pumpWidget(const SizedBox.shrink());
        await _launchApp(tester, service, device, journeyDevice, journeyStore);
        expect(find.text('On break · Lunch break'), findsOneWidget);
        expect(find.text('End break'), findsOneWidget);

        // End break failure keeps On break and surfaces retry message.
        service.nextMutateError = TimeoutException('offline');
        await tester.tap(find.text('End break'));
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsOneWidget);
        expect(find.textContaining('Couldn’t end the break'), findsOneWidget);

        // End break succeeds from Attendance tab -> restores On duty everywhere.
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.attendance)));
        await tester.pumpAndSettle();
        await tester.tap(find.text('End break'));
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsNothing);
        expect(find.text('On duty'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey(EmployeeTab.home)));
        await tester.pumpAndSettle();
        expect(find.text('On duty'), findsOneWidget);
        expect(find.text('On break · Lunch break'), findsNothing);

        await tester.tap(find.byKey(const ValueKey(EmployeeTab.visits)));
        await tester.pumpAndSettle();
        expect(find.text('On break · Lunch break'), findsNothing);
        expect(find.text('Waiting for location'), findsOneWidget);
      },
    );
  });
}
