import 'dart:async';
import 'dart:typed_data';

import 'package:attendence_poc/config/office_geofence_config.dart';
import 'package:attendence_poc/controllers/attendance_controller.dart';
import 'package:attendence_poc/controllers/login_controller.dart';
import 'package:attendence_poc/models/attendance.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/attendance/check_in_page.dart';
import 'package:attendence_poc/screens/attendance/office_map.dart';
import 'package:attendence_poc/services/attendance_device.dart';
import 'package:attendence_poc/services/attendance_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _FakeLoginController extends LoginController {
  _FakeLoginController(this._user);

  final AuthUser? _user;

  @override
  AuthUser? get authenticatedUser => _user;
}

class _StreamingDevice extends AttendanceDevice {
  @override
  Future<Uint8List?> captureSelfie(BuildContext context) async =>
      Uint8List.fromList([1, 2, 3]);

  final locationController = StreamController<AttendanceFix>.broadcast();
  final serviceController = StreamController<bool>.broadcast();

  AttendanceFix nextFix = AttendanceFix(
    latitude: 23,
    longitude: 72,
    accuracy: 8,
    capturedAt: DateTime.now(),
  );
  LocationProblem? problem;
  int locateCalls = 0;
  final settingsOpenedFor = <LocationProblem>[];
  bool settingsOpenedResult = true;

  @override
  Future<AttendanceFix> locate({required bool requestPermission}) async {
    locateCalls++;
    if (problem != null) throw problem!;
    return AttendanceFix(
      latitude: nextFix.latitude,
      longitude: nextFix.longitude,
      accuracy: nextFix.accuracy,
      capturedAt: nextFix.capturedAt,
    );
  }

  @override
  Stream<AttendanceFix>? watchLocation({int distanceFilterMeters = 10}) =>
      locationController.stream;

  @override
  Stream<bool>? watchLocationService() => serviceController.stream;

  @override
  Future<bool> openLocationSettings(LocationProblem problem) async {
    settingsOpenedFor.add(problem);
    return settingsOpenedResult;
  }

  Future<void> dispose() async {
    await locationController.close();
    await serviceController.close();
  }
}

class _FakeAttendanceService extends AttendanceService {
  final routeOrigins = <AttendanceFix>[];
  final submittedNotes = <String?>[];
  final remoteNotes = <String>[];

  Object? routeError;
  int? routeSeconds = 240;
  String? currentRemoteStatus;
  DateTime? currentRemoteRequestedAt;
  Object? remoteSubmitError;
  Object? checkInError;
  AttendanceSession? activeSession;

  @override
  Future<Map<String, dynamic>> officeRoute(
    WorkspaceMembership member,
    AttendanceFix origin,
  ) async {
    routeOrigins.add(origin);
    final error = routeError;
    if (error != null) throw error;
    return {
      'metres': 1250,
      'seconds': routeSeconds,
      'coordinates': [
        [origin.longitude, origin.latitude],
        [72.000, 23.000],
      ],
    };
  }

  @override
  Future<String?> remoteStatus(WorkspaceMembership member) async =>
      currentRemoteStatus;

  @override
  Future<RemoteWorkStatusInfo?> remoteRequestDetail(
    WorkspaceMembership member,
  ) async {
    if (currentRemoteStatus == null) return null;
    return RemoteWorkStatusInfo(
      status: currentRemoteStatus,
      requestedAt: currentRemoteRequestedAt,
    );
  }

  @override
  Future<void> requestRemote(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    required String reason,
  }) async {
    final error = remoteSubmitError;
    if (error != null) throw error;
    remoteNotes.add(reason);
    currentRemoteStatus = 'pending';
    currentRemoteRequestedAt = DateTime.now();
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
    final error = checkInError;
    if (error != null) throw error;
    submittedNotes.add(note);
    return activeSession = AttendanceSession(
      id: 'session-1',
      checkedInAt: DateTime.now(),
      worksiteName: site.name,
      distanceFromOffice: site.distanceFrom(fix),
      gpsAccuracy: fix.accuracy,
    );
  }

  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async =>
      AttendanceDashboard(
        serverNow: DateTime.now(),
        worksite: _defaultSite(),
        session: activeSession,
        remotePending: currentRemoteStatus == 'pending',
      );
}

AttendanceWorksite _defaultSite({double radius = 100}) => AttendanceWorksite(
  id: 'site-1',
  name: 'Teklyn Head Office',
  address: 'Mahuva, Gujarat',
  latitude: 23.0,
  longitude: 72.0,
  radius: radius,
  maxAccuracy: 25,
  maxFixAge: const Duration(minutes: 2),
  selfieRequired: false,
);

const _member = WorkspaceMembership(
  workspaceId: 'ws-1',
  clerkUserId: 'user_clerk_99',
);

Widget _wrapCheckIn({
  required AttendanceService service,
  required AttendanceDevice device,
  AttendanceWorksite? site,
  AuthUser? user = const AuthUser(
    id: 'user_clerk_99',
    firstName: 'Arjun',
    lastName: 'Mehta',
    employeeId: 'EMP-204',
  ),
  OfficeGeofenceConfig? geofenceConfig,
  Future<bool> Function(AttendanceWorksite site, AttendanceFix? fix)?
  navigationLauncher,
  bool initialRemotePending = false,
}) {
  final login = _FakeLoginController(user);
  return ChangeNotifierProvider<LoginController>.value(
    value: login,
    child: MaterialApp(
      home: CheckInPage(
        member: _member,
        site: site ?? _defaultSite(),
        service: service,
        device: device,
        planCount: 2,
        initialRemotePending: initialRemotePending,
        geofenceConfig: geofenceConfig ?? const OfficeGeofenceConfig(),
        navigationLauncher: navigationLauncher,
      ),
    ),
  );
}

void main() {
  group('OfficeGeofenceConfig & coordinates', () {
    test('preserves server site when no overrides are configured', () {
      final config = OfficeGeofenceConfig.fromEnvironment(
        rawLatitude: '',
        rawLongitude: '',
        rawRadius: '',
      );
      final site = _defaultSite(radius: 100);
      final resolved = config.applyTo(site)!;
      expect(resolved.latitude, 23.0);
      expect(resolved.longitude, 72.0);
      expect(resolved.radius, 100.0);
      expect(config.applyTo(null), isNull);
    });

    test('applies configurable coordinates and custom radius', () {
      final config = OfficeGeofenceConfig.fromEnvironment(
        rawLatitude: '21.0894',
        rawLongitude: '71.7623',
        rawRadius: '150',
        rawName: 'Mahuva HQ',
      );
      final resolved = config.applyTo(_defaultSite())!;
      expect(config.hasInvalidConfiguration, isFalse);
      expect(resolved.latitude, closeTo(21.0894, 0.0001));
      expect(resolved.longitude, closeTo(71.7623, 0.0001));
      expect(resolved.radius, 150.0);
      expect(resolved.name, 'Mahuva HQ');
    });

    test('detects partial or invalid coordinates safely', () {
      final partial = OfficeGeofenceConfig.fromEnvironment(
        rawLatitude: '21.0894',
        rawLongitude: '',
      );
      expect(partial.hasInvalidConfiguration, isTrue);

      final outOfBounds = OfficeGeofenceConfig.fromEnvironment(
        rawLatitude: '120',
        rawLongitude: '72',
      );
      expect(outOfBounds.hasInvalidConfiguration, isTrue);

      final negativeRadius = OfficeGeofenceConfig.fromEnvironment(
        rawRadius: '-10',
      );
      expect(negativeRadius.hasInvalidConfiguration, isTrue);
    });

    test('AttendanceController applies config to loaded dashboard', () async {
      final service = _FakeAttendanceService();
      final controller = AttendanceController(service, _member);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.data?.worksite?.radius, 100.0);
      expect(controller.data?.worksite?.hasValidCoordinates, isTrue);
    });
  });

  group('OfficeRoute & Google Maps helpers', () {
    test('parses route geometry with nullable duration cleanly', () {
      final withDuration = OfficeRoute.fromJson({
        'metres': 950,
        'seconds': 185,
        'coordinates': [
          [72.001, 23.001],
          [72.0, 23.0],
        ],
      });
      expect(withDuration.metres, 950);
      expect(withDuration.seconds, 185);
      expect(formatTravelDuration(withDuration.seconds), '4 min');
      expect(formatTravelDuration(3660), '1h 1m');

      final withoutDuration = OfficeRoute.fromJson({
        'metres': 950,
        'seconds': null,
        'coordinates': [
          [72.001, 23.001],
          [72.0, 23.0],
        ],
      });
      expect(withoutDuration.seconds, isNull);
      expect(formatTravelDuration(withoutDuration.seconds), isNull);
    });

    test('builds Google Maps navigation URIs with and without origin fix', () {
      final site = _defaultSite();
      final fix = AttendanceFix(
        latitude: 23.004,
        longitude: 72.006,
        accuracy: 10,
        capturedAt: DateTime.now(),
      );
      final withOrigin = buildOfficeNavigationUri(site: site, fix: fix);
      expect(withOrigin.host, 'www.google.com');
      expect(withOrigin.path, '/maps/dir/');
      expect(withOrigin.queryParameters['origin'], '23.004,72.006');
      expect(withOrigin.queryParameters['destination'], '23.0,72.0');
      expect(withOrigin.queryParameters['dir_action'], 'navigate');

      final withoutOrigin = buildOfficeNavigationUri(site: site);
      expect(withoutOrigin.queryParameters.containsKey('origin'), isFalse);

      expect(
        movedForRoute(
          fix,
          AttendanceFix(
            latitude: 23.005,
            longitude: 72.006,
            accuracy: 10,
            capturedAt: DateTime.now(),
          ),
        ),
        isTrue,
      );
    });

    testWidgets('OfficeMap renders clear non-crashing fallbacks', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfficeMap(
              site: _defaultSite(),
              fix: AttendanceFix(
                latitude: 23.005,
                longitude: 72.005,
                accuracy: 10,
                capturedAt: DateTime.now(),
              ),
              route: const OfficeRoute(900, 180, [
                LatLng(23.005, 72.005),
                LatLng(23.0, 72.0),
              ]),
              mapsConfiguredOverride: false,
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('office_map_unconfigured')), findsOne);
      expect(
        find.text('Google Maps key required for map tiles'),
        findsOneWidget,
      );

      final invalidSite = _defaultSite().copyWith(latitude: 140.0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfficeMap(site: invalidSite, fix: null, route: null),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('office_map_invalid_site')), findsOne);
      expect(find.text('Invalid office coordinates'), findsOneWidget);
    });
  });

  group('CheckInPage live streams, routing, navigation & errors', () {
    testWidgets(
      'outside -> Go to Office auto-updates route -> navigation launch -> enters office',
      (tester) async {
        final device = _StreamingDevice()
          ..nextFix = AttendanceFix(
            latitude: 23.0,
            longitude: 72.006,
            accuracy: 9,
            capturedAt: DateTime.now(),
          );
        addTearDown(device.dispose);
        final service = _FakeAttendanceService()..routeSeconds = null;
        final launchedUris = <String>[];
        var failLaunch = false;

        await tester.pumpWidget(
          _wrapCheckIn(
            service: service,
            device: device,
            navigationLauncher: (site, fix) async {
              launchedUris.add(
                buildOfficeNavigationUri(site: site, fix: fix).toString(),
              );
              return !failLaunch;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Outside'), findsOneWidget);
        expect(find.text('Go to Office'), findsOneWidget);
        expect(find.text('Request Remote Work Permission'), findsOneWidget);

        await tester.tap(find.text('Go to Office'));
        await tester.pumpAndSettle();

        // Seconds is null -> shows distance cleanly without faking duration.
        expect(find.text('1.3 km by road'), findsOneWidget);
        expect(service.routeOrigins, hasLength(1));

        // Open Google Maps navigation works cleanly and reports errors safely.
        await tester.tap(find.text('Open Google Maps navigation'));
        await tester.pumpAndSettle();
        expect(launchedUris, hasLength(1));
        expect(launchedUris.single, contains('destination=23.0%2C72.0'));

        failLaunch = true;
        await tester.tap(find.text('Open Google Maps navigation'));
        await tester.pumpAndSettle();
        expect(find.text('Could not open Google Maps.'), findsOneWidget);

        // Moving >= 50 m outside office re-routes automatically via stream.
        device.locationController.add(
          AttendanceFix(
            latitude: 23.0,
            longitude: 72.008,
            accuracy: 9,
            capturedAt: DateTime.now(),
          ),
        );
        await tester.pumpAndSettle();
        expect(service.routeOrigins, hasLength(2));

        // Entering geofence updates UI automatically & clears route/error.
        device.locationController.add(
          AttendanceFix(
            latitude: 23.0,
            longitude: 72.0,
            accuracy: 8,
            capturedAt: DateTime.now(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Office location verified'), findsOneWidget);
        expect(find.text('Go to Office'), findsNothing);
        expect(find.text('Could not open Google Maps.'), findsNothing);
      },
    );

    testWidgets(
      'handles permanent permission denial, GPS disabled service stream, and route 503 error',
      (tester) async {
        final device = _StreamingDevice()..problem = LocationProblem.settings;
        addTearDown(device.dispose);
        final service = _FakeAttendanceService()
          ..routeError = const OfficeRouteException(
            'Google Routes API is not configured on the server. Use Open Google Maps navigation below.',
            statusCode: 503,
          );

        await tester.pumpWidget(_wrapCheckIn(service: service, device: device));
        await tester.pumpAndSettle();

        expect(find.textContaining('Allow it in device settings'), findsOne);
        await tester.tap(find.text('Open settings'));
        await tester.pumpAndSettle();
        expect(device.settingsOpenedFor, [LocationProblem.settings]);

        // GPS service disabled -> turns back on -> recovers outside -> route 503 fallback.
        device.problem = null;
        device.nextFix = AttendanceFix(
          latitude: 23.0,
          longitude: 72.005,
          accuracy: 8,
          capturedAt: DateTime.now(),
        );
        device.serviceController.add(false);
        await tester.pumpAndSettle();
        expect(find.textContaining('Turn on location services'), findsOne);

        device.serviceController.add(true);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Go to Office'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Google Routes API is not configured'),
          findsOneWidget,
        );
        expect(find.text('Open Google Maps navigation'), findsOneWidget);
      },
    );

    testWidgets(
      'handles invalid office configuration safely without crashing',
      (tester) async {
        final device = _StreamingDevice();
        addTearDown(device.dispose);
        final service = _FakeAttendanceService();
        const badConfig = OfficeGeofenceConfig(
          invalidConfigurationReason:
              'Configured office coordinates (95, 72) are invalid.',
        );

        await tester.pumpWidget(
          _wrapCheckIn(
            service: service,
            device: device,
            geofenceConfig: badConfig,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Configured office coordinates (95, 72)'),
          findsOneWidget,
        );
        expect(find.text('Invalid office location'), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, 'Confirm check-in'),
          findsNothing,
        );
      },
    );
  });

  group('Remote Work Permission form & status workflows', () {
    testWidgets(
      'displays auth profile, validates fields, saves remarks, prevents duplicates, never marks present',
      (tester) async {
        final device = _StreamingDevice()
          ..nextFix = AttendanceFix(
            latitude: 23.0,
            longitude: 72.007,
            accuracy: 10,
            capturedAt: DateTime.now(),
          );
        addTearDown(device.dispose);
        final service = _FakeAttendanceService();

        await tester.pumpWidget(_wrapCheckIn(service: service, device: device));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Request Remote Work Permission'));
        await tester.tap(find.text('Request Remote Work Permission'));
        await tester.pumpAndSettle();

        expect(find.text('Arjun Mehta'), findsOneWidget);
        expect(find.text('Employee ID: EMP-204'), findsOneWidget);

        // Rejects empty/too-short reason.
        await tester.enterText(
          find.byKey(const ValueKey('remote_reason_field')),
          'No',
        );
        await tester.ensureVisible(find.text('Submit request'));
        await tester.tap(find.text('Submit request'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Enter a reason for your remote check-in'),
          findsOneWidget,
        );
        expect(service.remoteNotes, isEmpty);

        // Valid reason + optional remarks submits cleanly.
        await tester.enterText(
          find.byKey(const ValueKey('remote_reason_field')),
          'Client onboarding onsite',
        );
        await tester.enterText(
          find.byKey(const ValueKey('remote_remarks_field')),
          'With sales team until 4 PM',
        );
        await tester.ensureVisible(find.text('Submit request'));
        await tester.tap(find.text('Submit request'));
        await tester.pumpAndSettle();

        expect(find.text('Request submitted'), findsOneWidget);
        expect(find.text('Pending Approval'), findsOneWidget);
        expect(service.remoteNotes, [
          'Client onboarding onsite | Remarks: With sales team until 4 PM',
        ]);
        expect(service.activeSession, isNull);
      },
    );

    testWidgets(
      'prevents duplicate submissions on pending status and renders Approved / Rejected states',
      (tester) async {
        final device = _StreamingDevice()
          ..nextFix = AttendanceFix(
            latitude: 23.0,
            longitude: 72.007,
            accuracy: 10,
            capturedAt: DateTime.now(),
          );
        addTearDown(device.dispose);
        final service = _FakeAttendanceService()
          ..currentRemoteStatus = 'pending';

        await tester.pumpWidget(_wrapCheckIn(service: service, device: device));
        await tester.pumpAndSettle();

        expect(find.text('Remote request: Pending Approval'), findsOneWidget);
        final btnFinder = find.widgetWithText(
          FilledButton,
          'Remote Request Pending Approval',
        );
        expect(tester.widget<FilledButton>(btnFinder).onPressed, isNull);

        service.currentRemoteStatus = 'approved';
        await tester.tap(find.byTooltip('Refresh request status'));
        await tester.pumpAndSettle();
        expect(find.text('Remote request: Approved'), findsOneWidget);

        service.currentRemoteStatus = 'rejected';
        await tester.tap(find.byTooltip('Refresh request status'));
        await tester.pumpAndSettle();
        expect(find.text('Remote request: Rejected'), findsOneWidget);
      },
    );

    testWidgets('pending employee can return to the office and check in', (
      tester,
    ) async {
      final device = _StreamingDevice()
        ..nextFix = AttendanceFix(
          latitude: 23,
          longitude: 72.007,
          accuracy: 8,
          capturedAt: DateTime.now(),
        );
      addTearDown(device.dispose);
      final service = _FakeAttendanceService()..currentRemoteStatus = 'pending';
      await tester.pumpWidget(
        _wrapCheckIn(
          service: service,
          device: device,
          initialRemotePending: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Remote Request Pending Approval'), findsOneWidget);
      device.nextFix = AttendanceFix(
        latitude: 23,
        longitude: 72,
        accuracy: 8,
        capturedAt: DateTime.now(),
      );
      device.locationController.add(device.nextFix);
      await tester.pumpAndSettle();
      expect(find.text('Office location verified'), findsOneWidget);
      final button = find.widgetWithText(FilledButton, 'Confirm check-in');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(service.submittedNotes, hasLength(1));
      expect(service.remoteNotes, isEmpty);
    });

    testWidgets('handles Postgrest duplicate pending remote submission error', (
      tester,
    ) async {
      final device = _StreamingDevice()
        ..nextFix = AttendanceFix(
          latitude: 23.0,
          longitude: 72.007,
          accuracy: 10,
          capturedAt: DateTime.now(),
        );
      addTearDown(device.dispose);
      final service = _FakeAttendanceService()
        ..remoteSubmitError = const PostgrestException(
          message: 'remote_request_pending',
          code: 'P0001',
        );

      await tester.pumpWidget(_wrapCheckIn(service: service, device: device));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Request Remote Work Permission'));
      await tester.tap(find.text('Request Remote Work Permission'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('remote_reason_field')),
        'Travel delay due to rain',
      );
      await tester.ensureVisible(find.text('Submit request'));
      await tester.tap(find.text('Submit request'));
      await tester.pumpAndSettle();

      expect(
        find.text('A remote work request is already Pending Approval.'),
        findsOneWidget,
      );
      expect(find.text('Remote request: Pending Approval'), findsOneWidget);
    });
  });

  group('Inside-office check-in recovery & duplicate guard', () {
    testWidgets(
      'auto-refreshes stale fix on Confirm check-in and handles duplicate session / offline errors',
      (tester) async {
        final device = _StreamingDevice()
          ..nextFix = AttendanceFix(
            latitude: 23.0,
            longitude: 72.0,
            accuracy: 9,
            capturedAt: DateTime.now(),
          );
        addTearDown(device.dispose);
        final service = _FakeAttendanceService()
          ..checkInError = const PostgrestException(
            message: 'employee_already_on_duty',
            code: 'P0001',
          );

        await tester.pumpWidget(_wrapCheckIn(service: service, device: device));
        await tester.pumpAndSettle();

        // Advance time conceptually with a stale location before tapping Confirm:
        device.locationController.add(
          AttendanceFix(
            latitude: 23.0,
            longitude: 72.0,
            accuracy: 9,
            capturedAt: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
        );
        await tester.pump();
        final callsBeforeConfirm = device.locateCalls;

        // Device will return a fresh fix when _submit refreshes the stale reading.
        device.nextFix = AttendanceFix(
          latitude: 23.0,
          longitude: 72.0,
          accuracy: 8,
          capturedAt: DateTime.now(),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm check-in'));
        await tester.pumpAndSettle();

        expect(device.locateCalls, greaterThan(callsBeforeConfirm));
        expect(
          find.textContaining('active attendance session'),
          findsOneWidget,
        );

        // Network timeout error surfaces cleanly.
        service.checkInError = TimeoutException('offline');
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm check-in'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Check your connection'), findsOneWidget);
      },
    );
  });
}
