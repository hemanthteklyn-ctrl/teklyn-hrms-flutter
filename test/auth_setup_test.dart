import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/screens/attendance_home_page.dart';
import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:attendence_poc/services/clerk_session_persistor.dart';
import 'package:attendence_poc/services/device_permission_service.dart';
import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/clerk_error_fixture.dart';
import 'fixtures/workspace_fixture.dart';

class _ClerkFixture extends AuthService {
  _ClerkFixture({this.user, this.appleEnabled = false});

  static const employee = AuthUser(id: 'user_first_setup', firstName: 'Aarav');
  AuthUser? user;
  final bool appleEnabled;

  @override
  bool get isAppleSignInSupported => appleEnabled;
  Object? passwordError;
  Object? otpError;
  bool? retained;
  int resends = 0;
  int signOuts = 0;

  @override
  AuthUser? get currentUser => user;
  @override
  bool get isSignedIn => user != null;

  @override
  Future<void> setSessionRetention(bool retain) async {
    retained = retain;
  }

  @override
  Future<AuthLoginResult> signInWithPassword({
    required String identifier,
    required String password,
  }) async {
    if (passwordError case final error?) throw error;
    user = employee;
    return const AuthLoginResult(user: employee);
  }

  @override
  Future<void> sendEmailOtpForSignIn({required String email}) async {}

  @override
  Future<AuthLoginResult> verifyEmailOtpForSignIn({
    required String code,
  }) async {
    if (otpError case final error?) throw error;
    user = employee;
    return const AuthLoginResult(user: employee);
  }

  @override
  Future<void> resendEmailOtpForSignIn() async {
    resends++;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    user = null;
  }
}

class _DeviceFixture extends DevicePermissionService {
  final statuses = {
    SetupPermission.location: SetupPermissionStatus.request,
    SetupPermission.preciseLocation: SetupPermissionStatus.request,
    SetupPermission.camera: SetupPermissionStatus.allowed,
    SetupPermission.notifications: SetupPermissionStatus.allowed,
    SetupPermission.battery: SetupPermissionStatus.settings,
  };
  int prompts = 0;
  int settingsOpens = 0;

  @override
  bool get supportsSetup => true;

  @override
  bool get isAndroid => true;

  @override
  Future<Map<SetupPermission, SetupPermissionStatus>> readStatuses() async =>
      Map.of(statuses);

  @override
  Future<void> request(SetupPermission permission) async {
    prompts++;
    statuses[permission] = SetupPermissionStatus.settings;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpens++;
    return true;
  }

  @override
  Future<bool> openBatterySettings() async => true;
}

class _MemoryDisk implements clerk.Persistor {
  final values = <String, Object?>{};

  @override
  Future<void> initialize() async {}
  @override
  void terminate() {}
  @override
  T? read<T>(String key) => values[key] as T?;
  @override
  void write<T>(String key, T value) => values[key] = value;
  @override
  void delete(String key) => values.remove(key);
}

const _testPreferences = {
  'first_run_language': 'en',
  'first_run_onboarding_complete': true,
  'first_run_workspace_id': 'ad3a7920-88cf-4519-a100-4eed681dc94f',
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(_testPreferences));

  Future<void> launch(
    WidgetTester tester,
    _ClerkFixture auth, {
    _DeviceFixture? device,
  }) async {
    await tester.pumpWidget(
      AttendancePocApp(
        authService: auth,
        workspaceService: const MemberWorkspaceFixture(),
        devicePermissionService: device ?? _DeviceFixture(),
      ),
    );
    await tester.pump(FirstRunController.splashDuration);
    await tester.pumpAndSettle();
  }

  Future<void> enterPassword(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const ValueKey('login_identifier_input')),
      'aarav@teklyn.co.in',
    );
    await tester.enterText(
      find.byKey(const ValueKey('login_password_input')),
      'password1',
    );
    await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'shows Clerk password and lockout errors and allows workspace change',
    (tester) async {
      final auth = _ClerkFixture()
        ..passwordError = clerkResponseError(
          'form_password_incorrect',
          'Password is incorrect.',
        );
      await launch(tester, auth);
      expect(find.text(testWorkspace.name), findsOneWidget);
      await enterPassword(tester);
      expect(find.text('Password is incorrect.'), findsOneWidget);
      expect(find.text('Account temporarily locked'), findsNothing);

      auth.passwordError = clerkResponseError(
        'user_locked',
        'Account locked',
        meta: {'lockout_expires_in_seconds': 333},
      );
      await enterPassword(tester);
      expect(find.text('Account temporarily locked'), findsOneWidget);
      expect(find.textContaining('Try again in'), findsOneWidget);
      await tester.tap(find.byTooltip('Back to sign in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(find.text('Join your workspace'), findsOneWidget);
    },
  );

  testWidgets(
    'expires a login code on the Clerk response, resends and opens setup',
    (tester) async {
      final auth = _ClerkFixture()
        ..otpError = clerkResponseError('verification_expired', 'Expired');
      await launch(tester, auth);
      await tester.ensureVisible(find.text('Use an email code'));
      await tester.tap(find.text('Use an email code'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('login_identifier_input')),
        'aarav@teklyn.in',
      );
      await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Resend code in'), findsOneWidget);
      final code = find.byKey(const ValueKey('login_otp_input'));
      await tester.enterText(code, '123456');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('verify_login_otp_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('This code has expired'), findsOneWidget);
      await tester.pump(const Duration(seconds: 65));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resend code'));
      await tester.pumpAndSettle();
      expect(auth.resends, 1);
      auth.otpError = null;
      await tester.enterText(code, '654321');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('verify_login_otp_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Set up field tracking'), findsOneWidget);
    },
  );

  testWidgets(
    'requires permissions and rechecks them when restoring completed setup',
    (tester) async {
      tester.view.physicalSize = const Size(420, 870);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _ClerkFixture();
      final device = _DeviceFixture();
      await launch(tester, auth, device: device);
      await tester.tap(find.text('Keep me signed in'));
      await enterPassword(tester);
      expect(auth.retained, isFalse);
      expect(find.byType(AttendanceHomePage), findsNothing);
      expect(device.prompts, 1);
      expect(
        find.textContaining('Some permissions are still off'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Open settings'));
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(device.settingsOpens, 1);
      device.statuses[SetupPermission.location] = SetupPermissionStatus.allowed;
      device.statuses[SetupPermission.preciseLocation] =
          SetupPermissionStatus.allowed;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Some permissions are still off'),
        findsNothing,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Keep tracking reliable'), findsOneWidget);
      expect(find.text('Continue without changing settings'), findsNothing);
      device.statuses[SetupPermission.battery] = SetupPermissionStatus.allowed;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('You’re all set!'), findsOneWidget);
      await tester.tap(find.text('Go to home'));
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceHomePage), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await launch(
        tester,
        _ClerkFixture(user: _ClerkFixture.employee),
        device: device,
      );
      expect(find.text('Set up field tracking'), findsNothing);
      expect(find.byType(AttendanceHomePage), findsOneWidget);
      device.statuses[SetupPermission.camera] = SetupPermissionStatus.request;
      await tester.pumpWidget(const SizedBox());
      await launch(
        tester,
        _ClerkFixture(user: _ClerkFixture.employee),
        device: device,
      );
      expect(find.text('Set up field tracking'), findsOneWidget);
      expect(find.byType(AttendanceHomePage), findsNothing);
      device.statuses[SetupPermission.camera] = SetupPermissionStatus.allowed;
      final restored = _ClerkFixture(user: _ClerkFixture.employee);
      await tester.pumpWidget(const SizedBox());
      await launch(tester, restored, device: device);
      expect(find.text('Set up field tracking'), findsNothing);
      expect(find.byType(AttendanceHomePage), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey(EmployeeTab.profile)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('home_sign_out_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home_sign_out_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Log out of Teklyn HR?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(restored.signOuts, 0);
      await tester.tap(find.byKey(const ValueKey('home_sign_out_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm_logout')));
      await tester.pumpAndSettle();
      expect(restored.signOuts, 1);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.byType(AttendanceHomePage), findsNothing);
    },
  );

  testWidgets(
    'shows Settings guidance immediately when Android background location needs Settings',
    (tester) async {
      final auth = _ClerkFixture(user: _ClerkFixture.employee);
      final device = _DeviceFixture()
        ..statuses[SetupPermission.location] = SetupPermissionStatus.settings
        ..statuses[SetupPermission.preciseLocation] =
            SetupPermissionStatus.allowed
        ..statuses[SetupPermission.camera] = SetupPermissionStatus.allowed
        ..statuses[SetupPermission.notifications] =
            SetupPermissionStatus.allowed
        ..statuses[SetupPermission.battery] = SetupPermissionStatus.allowed;
      await launch(tester, auth, device: device);
      expect(find.text('Set up field tracking'), findsOneWidget);
      expect(
        find.textContaining('Some permissions are still off'),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsOneWidget);
    },
  );

  testWidgets('shows Apple on iOS only when the provider is enabled', (
    tester,
  ) async {
    await launch(tester, _ClerkFixture());
    expect(find.text('Sign in with Apple'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await launch(tester, _ClerkFixture(appleEnabled: true));
    expect(find.text('Sign in with Apple'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  test(
    'Clerk retains a session only when the device choice allows it',
    () async {
      const key = 'test_clerk_publishable_key';
      final disk = _MemoryDisk();
      final clientKey = '_clerkClient_Token_${key.hashCode}';
      final first = ClerkSessionPersistor(disk, key, true);
      await first.initialize();
      await first.write(r'$client', 'session fixture');
      await first.write(clientKey, 'token fixture');
      final restored = ClerkSessionPersistor(disk, key, true);
      await restored.initialize();
      expect(await restored.read<String>(clientKey), 'token fixture');

      await restored.setRetention(false);
      expect(await restored.read<String>(clientKey), 'token fixture');
      await restored.write(clientKey, 'new runtime token');
      final nextRun = ClerkSessionPersistor(disk, key, false);
      await nextRun.initialize();
      expect(await nextRun.read<String>(clientKey), isNull);
      expect(await nextRun.read<String>(r'$client'), isNull);
    },
  );
}
