import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/screens/attendance_home_page.dart';

import 'dart:async';
import 'dart:convert';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

import 'package:attendence_poc/config/clerk_config.dart';
import 'package:attendence_poc/config/env_config.dart';
import 'package:attendence_poc/config/supabase_config.dart';
import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/controllers/login_controller.dart';
import 'package:attendence_poc/widgets/supabase_clerk_initializer.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:attendence_poc/services/forgot_password_service.dart';
import 'package:attendence_poc/services/profile_sync_service.dart';
import 'package:attendence_poc/services/registration_service.dart';
import 'package:attendence_poc/utils/app_validators.dart';
import 'package:attendence_poc/utils/auth_error_mapper.dart';

import 'fixtures/clerk_error_fixture.dart';
import 'fixtures/workspace_fixture.dart';

class _TestProfileSyncService extends ProfileSyncService {
  _TestProfileSyncService({
    this.failError,
    this.configuredOnStart = true,
    this.ensureReadyDelay = Duration.zero,
  });

  Object? failError;
  bool configuredOnStart;
  Duration ensureReadyDelay;
  int ensureReadyCalls = 0;
  int syncCalls = 0;
  final Map<String, UserProfileRecord> recordsByClerkId = {};

  @override
  bool get isConfigured => configuredOnStart;

  @override
  String? get configurationError => null;

  @override
  Future<void> ensureReady() async {
    ensureReadyCalls++;
    if (ensureReadyDelay > Duration.zero) {
      await Future<void>.delayed(ensureReadyDelay);
    }
    configuredOnStart = true;
  }

  @override
  Future<UserProfileRecord?> syncProfileOnLogin(
    AuthUser user, {
    String? department,
  }) async {
    await ensureReady();
    syncCalls++;
    if (failError != null) {
      throw failError!;
    }

    final existing = recordsByClerkId[user.id];
    final incomingDept = (department ?? user.department)?.trim();
    final validIncomingDept = (incomingDept != null && incomingDept.isNotEmpty)
        ? incomingDept
        : null;
    final preservedDept = validIncomingDept ?? existing?.department;
    final now = DateTime.now().toUtc();
    final record = UserProfileRecord(
      clerkUserId: user.id,
      fullName: user.displayName,
      email: user.email?.trim().toLowerCase(),
      department: preservedDept,
      createdAt: existing?.createdAt ?? user.createdAt ?? now,
      lastLoginAt: now,
    );
    recordsByClerkId[user.id] = record;
    return record;
  }
}

class _TestAuthService extends AuthService {
  _TestAuthService({
    this.shouldFail = false,
    this.googleShouldSucceed = false,
    this.requireSecondFactor = false,
    this.secondFactorStrategies = const [clerk.Strategy.emailCode],
    this.configError,
    this.delay = const Duration(milliseconds: 50),
  });

  bool shouldFail;
  bool googleShouldSucceed;
  bool requireSecondFactor;
  List<clerk.Strategy> secondFactorStrategies;
  String? configError;
  Duration delay;

  int passwordLoginCalls = 0;
  int sendOtpCalls = 0;
  int verifyOtpCalls = 0;
  int resendOtpCalls = 0;
  int googleCalls = 0;
  int signOutCalls = 0;
  int secondFactorVerifyCalls = 0;
  String? lastIdentifier;
  String? lastPassword;
  AuthUser? _fakeUser;

  @override
  bool get isBackendReady => configError == null;

  @override
  bool get isGoogleSignInSupported => true;

  @override
  String? get configurationError => configError;

  @override
  AuthUser? get currentUser => _fakeUser;

  @override
  bool get isSignedIn => _fakeUser != null;

  @override
  Future<AuthLoginResult> signInWithPassword({
    required String identifier,
    required String password,
  }) async {
    passwordLoginCalls++;
    lastIdentifier = identifier;
    lastPassword = password;
    await Future<void>.delayed(delay);

    if (shouldFail) {
      throw const AuthAppException('Invalid email or password.');
    }

    if (requireSecondFactor) {
      return AuthLoginResult(
        needsSecondFactor: true,
        secondFactorStrategies: secondFactorStrategies,
      );
    }

    _fakeUser = const AuthUser(
      id: 'user_1042',
      firstName: 'Aarav',
      lastName: 'Mehta',
      email: 'aarav@teklyn.in',
      employeeId: 'EMP-1042',
    );
    return AuthLoginResult(user: _fakeUser);
  }

  @override
  Future<void> sendEmailOtpForSignIn({required String email}) async {
    sendOtpCalls++;
    await Future<void>.delayed(delay);
    if (shouldFail) {
      throw const AuthAppException("Couldn't find your account.");
    }
  }

  @override
  Future<void> resendEmailOtpForSignIn() async {
    resendOtpCalls++;
    await Future<void>.delayed(delay);
  }

  @override
  Future<AuthLoginResult> verifyEmailOtpForSignIn({
    required String code,
  }) async {
    verifyOtpCalls++;
    await Future<void>.delayed(delay);
    if (code != '654321') {
      throw const AuthAppException(
        'Invalid or expired 6-digit verification code.',
      );
    }
    _fakeUser = const AuthUser(
      id: 'user_otp_1',
      firstName: 'Aarav',
      lastName: 'Mehta',
      email: 'aarav@teklyn.in',
    );
    return AuthLoginResult(user: _fakeUser);
  }

  @override
  Future<void> prepareSecondFactor({required clerk.Strategy strategy}) async {
    await Future<void>.delayed(delay);
  }

  @override
  Future<AuthLoginResult> verifySecondFactor({
    required clerk.Strategy strategy,
    required String code,
  }) async {
    secondFactorVerifyCalls++;
    await Future<void>.delayed(delay);
    if (code != '112233') {
      throw const AuthAppException(
        'Invalid or expired 6-digit verification code.',
      );
    }
    _fakeUser = const AuthUser(
      id: 'user_2fa_1',
      firstName: 'Aarav',
      lastName: 'Mehta',
      email: 'aarav@teklyn.in',
    );
    return AuthLoginResult(user: _fakeUser);
  }

  @override
  Future<AuthLoginResult> signInWithGoogle(BuildContext context) async {
    googleCalls++;
    await Future<void>.delayed(delay);
    if (!googleShouldSucceed) {
      throw const AuthAppException(
        'Continue with Google is not enabled in your Clerk Dashboard Social Connections.',
      );
    }

    _fakeUser = const AuthUser(
      id: 'user_google_1',
      firstName: 'Google',
      lastName: 'User',
      email: 'google.user@teklyn.in',
    );
    return AuthLoginResult(user: _fakeUser);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    await Future<void>.delayed(delay);
    _fakeUser = null;
  }
}

class _TestRegistrationService extends RegistrationService {
  _TestRegistrationService({
    this.customRequirements = const ClerkSignUpRequirements(
      firstNameEnabled: true,
      firstNameRequired: true,
      lastNameEnabled: true,
      lastNameRequired: true,
    ),
  });

  final ClerkSignUpRequirements customRequirements;

  int startSignUpCalls = 0;
  int verifyEmailOtpCalls = 0;
  int resendEmailOtpCalls = 0;
  String? lastEmail;
  String? lastEmployeeId;

  @override
  bool get isBackendReady => true;

  @override
  ClerkSignUpRequirements getSignUpRequirements() => customRequirements;

  @override
  Future<SignUpStepResult> startSignUp({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? username,
    String? employeeId,
    bool legalAccepted = false,
  }) async {
    startSignUpCalls++;
    lastEmail = email;
    lastEmployeeId = employeeId;
    return const SignUpStepResult(needsEmailOtp: true);
  }

  @override
  Future<void> resendEmailOtp() async {
    resendEmailOtpCalls++;
  }

  @override
  Future<SignUpStepResult> verifyEmailOtp({required String otp}) async {
    verifyEmailOtpCalls++;
    if (otp != '654321') {
      throw const AuthAppException(
        'Invalid or expired 6-digit verification code. Please check the code or request a new one.',
      );
    }
    return SignUpStepResult(
      isComplete: true,
      user: AuthUser(
        id: 'user_signup_2050',
        firstName: 'Riya',
        lastName: 'Sharma',
        email: lastEmail ?? 'riya@teklyn.in',
        employeeId: lastEmployeeId,
      ),
    );
  }
}

class _TestForgotPasswordService extends ForgotPasswordService {
  _TestForgotPasswordService({
    this.failSamePassword = false,
    this.onReset,
    this.policy = const ClerkPasswordPolicy(
      minLength: 8,
      requireUppercase: true,
      requireLowercase: true,
      requireNumbers: true,
      requireSpecialChar: true,
    ),
  });

  final bool failSamePassword;
  final ValueChanged<AuthUser>? onReset;
  final ClerkPasswordPolicy policy;
  int sendOtpCalls = 0;
  int resendOtpCalls = 0;
  int resetPasswordCalls = 0;
  String? lastUpdatedPassword;

  @override
  bool get isBackendReady => true;

  @override
  ClerkPasswordPolicy getPasswordPolicy() => policy;

  @override
  Future<void> sendRecoveryOtp({required String email}) async {
    sendOtpCalls++;
  }

  @override
  Future<void> resendRecoveryOtp() async {
    resendOtpCalls++;
  }

  @override
  Future<ResetPasswordResult> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    resetPasswordCalls++;
    if (code != '901234') {
      throw clerkResponseError('form_code_incorrect', 'Incorrect code');
    }
    if (failSamePassword) {
      throw const AuthAppException(
        'New password must be different from your current password.',
      );
    }
    lastUpdatedPassword = newPassword;
    final user = AuthUser(
      id: 'user_reset_1',
      firstName: 'Aarav',
      lastName: 'Mehta',
      email: email,
    );
    onReset?.call(user);
    return ResetPasswordResult(signedInUser: user);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(completedFirstRun);
  });

  group('EnvConfig, AppValidators, AuthErrorMapper & AuthUser', () {
    test(
      'EnvConfig validates Clerk publishable keys and rejects secret keys',
      () {
        expect(EnvConfig.isSecretKey('sk_test_123456'), isTrue);
        expect(EnvConfig.isSecretKey('sk_live_abcdef'), isTrue);
        expect(EnvConfig.isSecretKey('pk_test_123456'), isFalse);

        expect(
          EnvConfig.isPlaceholderValue('pk_test_YOUR_CLERK_PUBLISHABLE_KEY'),
          isTrue,
        );

        final encodedHost = base64Encode(
          utf8.encode('example-app.clerk.accounts.dev\$'),
        );
        final validKey = 'pk_test_$encodedHost';
        expect(EnvConfig.isValidClerkPublishableKey(validKey), isTrue);
        expect(EnvConfig.validateClerkPublishableKey(validKey), isNull);

        expect(EnvConfig.isValidClerkPublishableKey(''), isFalse);
        expect(
          EnvConfig.isValidClerkPublishableKey('sk_test_$encodedHost'),
          isFalse,
        );
        expect(
          EnvConfig.isValidClerkPublishableKey('pk_test_invalid!'),
          isFalse,
        );
        expect(
          EnvConfig.validateClerkPublishableKey('sk_test_secret'),
          contains('Clerk Secret Keys must never be used'),
        );
      },
    );

    test('EnvConfig validates Supabase URL/publishable key and rejects secret keys', () async {
      expect(
        EnvConfig.validateSupabaseUrl('https://example.supabase.co'),
        isNull,
      );
      expect(
        EnvConfig.validateSupabaseUrl('http://example.com'),
        contains('HTTPS'),
      );
      expect(
        EnvConfig.validateSupabasePublishableKey(
          'sb_publishable_1234567890abcdef',
        ),
        isNull,
      );
      expect(
        EnvConfig.validateSupabasePublishableKey('sb_secret_1234567890abcdef'),
        contains('Secret or service_role'),
      );

      final serviceRolePayload = base64Url
          .encode(utf8.encode('{"role":"service_role"}'))
          .replaceAll('=', '');
      final serviceRoleJwt = 'eyJhbGciOiJIUzI1NiJ9.$serviceRolePayload.sig';
      expect(EnvConfig.isSecretKey(serviceRoleJwt), isTrue);
      expect(
        EnvConfig.validateSupabasePublishableKey(serviceRoleJwt),
        contains('Secret or service_role'),
      );

      final anonPayload = base64Url
          .encode(utf8.encode('{"role":"anon"}'))
          .replaceAll('=', '');
      final anonJwt = 'eyJhbGciOiJIUzI1NiJ9.$anonPayload.sig';
      expect(EnvConfig.isSecretKey(anonJwt), isFalse);
      expect(EnvConfig.validateSupabasePublishableKey(anonJwt), isNull);

      // ClerkConfig.getSupabaseAccessToken must return null safely without
      // requiring ClerkAuth.of(context) when uninitialized or signed out.
      expect(await ClerkConfig.getSupabaseAccessToken(), isNull);
    });

    test('AppValidators validates login, registration, and OTP fields', () {
      expect(AppValidators.emailOrUsername(''), isNotNull);
      expect(AppValidators.emailOrUsername('ab'), isNotNull);
      expect(AppValidators.emailOrUsername('bad@email'), isNotNull);
      expect(AppValidators.emailOrUsername('aarav_mehta'), isNull);
      expect(AppValidators.emailOrUsername('aarav@teklyn.in'), isNull);

      expect(AppValidators.password(''), isNotNull);
      expect(AppValidators.password('12345'), isNotNull);
      expect(AppValidators.password('Secret@123'), isNull);

      expect(
        AppValidators.registrationPassword(
          'short',
          policy: const ClerkPasswordPolicy(minLength: 8),
        ),
        isNotNull,
      );
      expect(
        AppValidators.registrationPassword(
          'SecretPass1!',
          policy: const ClerkPasswordPolicy(
            minLength: 8,
            requireUppercase: true,
            requireNumbers: true,
            requireSpecialChar: true,
          ),
        ),
        isNull,
      );

      expect(AppValidators.strongPassword('WeakPass1'), isNotNull);
      expect(AppValidators.strongPassword('Strong@123'), isNull);
      expect(AppValidators.otpSixDigits('12345'), isNotNull);
      expect(AppValidators.otpSixDigits('123456'), isNull);
    });

    test(
      'LoginController excludes phoneCode SMS strategy from second-factor auth',
      () async {
        final smsOnlyAuth = _TestAuthService(
          requireSecondFactor: true,
          secondFactorStrategies: const [clerk.Strategy.phoneCode],
          delay: Duration.zero,
        );
        final smsOnlyController = LoginController(authService: smsOnlyAuth);
        final ok = await smsOnlyController.login(
          identifier: 'aarav@teklyn.in',
          password: 'Secret@123',
        );
        expect(ok, isFalse);
        expect(smsOnlyController.needsSecondFactor, isFalse);
        expect(
          smsOnlyController.errorMessage,
          contains('SMS verification is disabled'),
        );
        smsOnlyController.dispose();

        final fallbackAuth = _TestAuthService(
          requireSecondFactor: true,
          secondFactorStrategies: const [
            clerk.Strategy.phoneCode,
            clerk.Strategy.totp,
          ],
          delay: Duration.zero,
        );
        final fallbackController = LoginController(authService: fallbackAuth);
        final fallbackOk = await fallbackController.login(
          identifier: 'aarav@teklyn.in',
          password: 'Secret@123',
        );
        expect(fallbackOk, isFalse);
        expect(fallbackController.needsSecondFactor, isTrue);
        expect(fallbackController.secondFactorStrategy, clerk.Strategy.totp);
        fallbackController.dispose();
      },
    );

    test('AuthErrorMapper maps ClerkError, ClientAppError & timeouts', () {
      expect(
        AuthErrorMapper.map(
          const clerk.ClerkError(
            code: clerk.ClerkErrorCode.tooManyRetries,
            message: 'Too many retries',
          ),
        ),
        contains('Too many attempts'),
      );

      expect(
        AuthErrorMapper.map(
          const clerk.ClerkError(
            code: clerk.ClerkErrorCode.noSuchFirstFactorStrategy,
            message: 'Strategy unsupported',
          ),
        ),
        contains('not enabled in your Clerk Dashboard'),
      );

      expect(
        AuthErrorMapper.map(
          const clerk.ClerkError(
            code: clerk.ClerkErrorCode.serverErrorResponse,
            message: '{arg}',
            argument: 'Incorrect code',
          ),
        ),
        contains('Invalid or expired 6-digit verification code'),
      );

      expect(
        AuthErrorMapper.map(
          clerk.ClerkError.clientAppError(message: 'captcha_missing_token'),
        ),
        contains('CAPTCHA'),
      );

      expect(
        AuthErrorMapper.map(TimeoutException('timed out')),
        contains('timed out'),
      );

      expect(
        AuthErrorMapper.map(
          const PostgrestException(
            message: 'JWSError JWSInvalidSignature',
            code: 'PGRST301',
          ),
        ),
        contains('Supabase Dashboard'),
      );

      expect(
        AuthErrorMapper.map(
          const PostgrestException(
            message: 'permission denied for table profiles',
            code: '42501',
          ),
        ),
        contains('sent as anon'),
      );

      expect(
        AuthErrorMapper.map(
          const ClerkJwtException(
            ClerkJwtFailureReason.missingAuthenticatedRole,
            'Clerk session JWT is missing the "authenticated" role claim.',
          ),
        ),
        contains('authenticated'),
      );

      expect(
        AuthErrorMapper.map(
          const ClerkJwtException(
            ClerkJwtFailureReason.subjectMismatch,
            'Clerk session JWT subject does not match the signed-in employee.',
          ),
        ),
        contains('subject'),
      );

      expect(
        AuthErrorMapper.map(
          const SupabaseConfigException('SUPABASE_URL is not configured.'),
        ),
        contains('SUPABASE_URL'),
      );

      expect(
        AuthErrorMapper.map(
          const PostgrestException(
            message: 'duplicate key value violates unique constraint uq_email',
            code: '23505',
          ),
        ),
        contains('email already exists'),
      );

      expect(
        AuthErrorMapper.map(
          const PostgrestException(
            message: "Could not find the 'role' column of 'profiles'",
            code: 'PGRST204',
          ),
        ),
        contains('schema mismatch'),
      );

      expect(
        AuthErrorMapper.map(
          const PostgrestException(
            message: "Could not find the table 'public.profiles'",
            code: 'PGRST205',
          ),
        ),
        contains('public.profiles'),
      );
    });

    test('LoginController awaits Supabase initialization, recovers from errors, coalesces requests, and preserves department', () async {
      final delayedSync = _TestProfileSyncService(
        configuredOnStart: false,
        ensureReadyDelay: const Duration(milliseconds: 20),
        failError: const ClerkJwtException(
          ClerkJwtFailureReason.missingToken,
          'Missing JWT',
        ),
      );
      final fakeAuth = _TestAuthService(delay: Duration.zero);
      final controller = LoginController(
        authService: fakeAuth,
        profileSyncService: delayedSync,
      );

      await controller.initialize();
      final loginOk = await controller.login(
        identifier: 'aarav@teklyn.in',
        password: 'Secret@123',
      );
      expect(loginOk, isTrue);
      // ensureReady() ran before checking isConfigured
      expect(delayedSync.ensureReadyCalls, greaterThanOrEqualTo(1));
      expect(delayedSync.isConfigured, isTrue);
      // Failed sync must NOT mark user as synchronized
      expect(controller.syncedProfile, isNull);
      expect(controller.profileSyncError, contains('Missing JWT'));

      // Seed existing row with department to confirm non-empty department is preserved
      delayedSync.failError = null;
      delayedSync.recordsByClerkId['user_1042'] = UserProfileRecord(
        clerkUserId: 'user_1042',
        fullName: 'Old Name',
        email: 'aarav@teklyn.in',
        department: 'Engineering',
        createdAt: DateTime.utc(2026, 1, 1),
        lastLoginAt: DateTime.utc(2026, 1, 2),
      );

      // Parallel retries coalesce / succeed cleanly preserving department & createdAt
      final retryOk = await controller.syncProfileNow();
      expect(retryOk, isTrue);
      expect(controller.profileSyncError, isNull);
      expect(controller.syncedProfile?.department, 'Engineering');
      expect(controller.syncedProfile?.createdAt, DateTime.utc(2026, 1, 1));
      expect(controller.syncedProfile?.fullName, 'Aarav Mehta');
      controller.dispose();
    });

    test('AuthUser builds displayName and initials cleanly', () {
      const user = AuthUser(
        id: 'u_1',
        firstName: 'Riya',
        lastName: 'Sharma',
        email: 'riya@teklyn.in',
        employeeId: 'EMP-2050',
      );
      expect(user.displayName, 'Riya Sharma');
      expect(user.initials, 'RS');
    });
  });

  group('LoginPage, AttendanceHomePage & Sign Out Flows', () {
    testWidgets(
      'supports Password Sign-In, loading state, AttendanceHomePage navigation, and Sign Out',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeAuth = _TestAuthService(
          delay: const Duration(milliseconds: 120),
        );
        final fakeProfileSync = _TestProfileSyncService();

        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            profileSyncService: fakeProfileSync,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        expect(find.text('Sign in'), findsWidgets);
        expect(find.text('Sign in with Google'), findsOneWidget);
        expect(find.textContaining('Mobile'), findsNothing);
        expect(find.textContaining('SMS'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Email address is required'), findsOneWidget);
        expect(find.text('Password is required'), findsOneWidget);
        expect(fakeAuth.passwordLoginCalls, 0);

        await tester.enterText(
          find.byKey(const ValueKey('login_identifier_input')),
          'aarav@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login_password_input')),
          'Secret@123',
        );

        await tester.tap(find.byIcon(Icons.visibility_outlined));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('Signing in…'), findsOneWidget);
        await tester.pumpAndSettle();

        expect(fakeAuth.passwordLoginCalls, 1);
        expect(fakeAuth.lastIdentifier, 'aarav@teklyn.in');
        expect(fakeProfileSync.syncCalls, 1);
        expect(fakeProfileSync.recordsByClerkId.length, 1);
        expect(
          fakeProfileSync.recordsByClerkId['user_1042']?.email,
          'aarav@teklyn.in',
        );
        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
        expect(find.text('Aarav Mehta'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.profile)));
        await tester.pumpAndSettle();
        expect(find.text('Clerk Session Active'), findsOneWidget);
        expect(find.text('Supabase Profile Synced'), findsOneWidget);

        final firstRecord = fakeProfileSync.recordsByClerkId['user_1042']!;

        await tester.ensureVisible(
          find.byKey(const ValueKey('home_sign_out_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home_sign_out_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Log out of Teklyn HR?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('confirm_logout')));
        await tester.pumpAndSettle();

        expect(fakeAuth.signOutCalls, 1);
        expect(find.text('Sign in with Google'), findsOneWidget);

        // Logging in again updates last_login_at without duplicating rows or overwriting created_at.
        await tester.enterText(
          find.byKey(const ValueKey('login_identifier_input')),
          'aarav@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login_password_input')),
          'Secret@123',
        );
        await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
        await tester.pumpAndSettle();
        expect(fakeProfileSync.syncCalls, 2);
        expect(fakeProfileSync.recordsByClerkId.length, 1);
        expect(
          fakeProfileSync.recordsByClerkId['user_1042']?.createdAt,
          firstRecord.createdAt,
        );
      },
    );

    testWidgets(
      'supports Email OTP Sign-In, Google Sign-In, and error banner on mobile',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeAuth = _TestAuthService(
          shouldFail: true,
          configError: 'CLERK_PUBLISHABLE_KEY is not configured.',
        );
        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        expect(
          find.text('CLERK_PUBLISHABLE_KEY is not configured.'),
          findsOneWidget,
        );

        // Google failure banner
        await tester.ensureVisible(
          find.byKey(const ValueKey('google_sign_in_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('google_sign_in_btn')));
        await tester.pumpAndSettle();
        expect(fakeAuth.googleCalls, 1);
        expect(
          find.text(
            'Continue with Google is not enabled in your Clerk Dashboard Social Connections.',
          ),
          findsOneWidget,
        );

        // Switch to Email OTP mode and verify OTP flow
        fakeAuth.shouldFail = false;
        await tester.ensureVisible(find.text('Use an email code'));
        await tester.tap(find.text('Use an email code'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login_identifier_input')),
          'aarav@teklyn.in',
        );
        await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
        await tester.pumpAndSettle();
        expect(fakeAuth.sendOtpCalls, 1);

        await tester.enterText(
          find.byKey(const ValueKey('login_otp_input')),
          '654321',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('verify_login_otp_btn')));
        await tester.pumpAndSettle();
        expect(fakeAuth.verifyOtpCalls, 1);
        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
      },
    );

    testWidgets(
      'handles Google OAuth success navigating directly to Attendance Home and syncing profile',
      (WidgetTester tester) async {
        final fakeAuth = _TestAuthService(googleShouldSucceed: true);
        final fakeProfileSync = _TestProfileSyncService();
        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            profileSyncService: fakeProfileSync,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('google_sign_in_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('google_sign_in_btn')));
        await tester.pumpAndSettle();

        expect(fakeAuth.googleCalls, 1);
        expect(fakeProfileSync.syncCalls, 1);
        expect(
          fakeProfileSync.recordsByClerkId['user_google_1']?.email,
          'google.user@teklyn.in',
        );
        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
        expect(find.text('Google User'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.profile)));
        await tester.pumpAndSettle();
        expect(find.text('Supabase Profile Synced'), findsOneWidget);
      },
    );

    testWidgets(
      'handles two-step verification (second factor) before entering Attendance Home',
      (WidgetTester tester) async {
        final fakeAuth = _TestAuthService(requireSecondFactor: true);
        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login_identifier_input')),
          'aarav@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login_password_input')),
          'Secret@123',
        );
        await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Verify it’s you'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('second_factor_code_input')),
          '112233',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('verify_second_factor_btn')),
        );
        await tester.pumpAndSettle();

        expect(fakeAuth.secondFactorVerifyCalls, 1);
        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
      },
    );

    testWidgets(
      'surfaces Supabase RLS/JWT sync error on AttendanceHomePage and allows retry',
      (WidgetTester tester) async {
        final fakeAuth = _TestAuthService();
        final fakeProfileSync = _TestProfileSyncService(
          failError: const ClerkJwtException(
            ClerkJwtFailureReason.missingAuthenticatedRole,
            'Clerk session JWT is missing the "authenticated" role claim.',
          ),
        );

        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            profileSyncService: fakeProfileSync,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login_identifier_input')),
          'aarav@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login_password_input')),
          'Secret@123',
        );
        await tester.tap(find.byKey(const ValueKey('login_submit_btn')));
        await tester.pumpAndSettle();

        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.profile)));
        await tester.pumpAndSettle();
        expect(find.textContaining('authenticated'), findsWidgets);
        expect(
          find.byKey(const ValueKey('retry_profile_sync_btn')),
          findsOneWidget,
        );

        fakeProfileSync.failError = null;
        await tester.ensureVisible(
          find.byKey(const ValueKey('retry_profile_sync_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('retry_profile_sync_btn')));
        await tester.pumpAndSettle();

        expect(fakeProfileSync.syncCalls, 2);
        expect(fakeProfileSync.recordsByClerkId.length, 1);
        expect(find.text('Supabase Profile Synced'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('retry_profile_sync_btn')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'mounts SupabaseClerkInitializer safely without ClerkAuth crash when unconfigured',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const AttendancePocApp(workspaceService: MemberWorkspaceFixture()),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        expect(find.byType(SupabaseClerkInitializer), findsNothing);
        expect(SupabaseConfig.isInitialized, isFalse);
      },
    );
  });

  group('RegistrationPage (Sign Up + Email OTP)', () {
    testWidgets(
      'validates inputs, creates account, verifies 6-digit Email OTP, and enters Home',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeAuth = _TestAuthService();
        final fakeReg = _TestRegistrationService();
        final fakeProfileSync = _TestProfileSyncService();

        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            registrationService: fakeReg,
            profileSyncService: fakeProfileSync,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('create_account_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Create Account'), findsWidgets);
        expect(find.byKey(const ValueKey('signup_mobile_input')), findsNothing);
        expect(
          find.byKey(const ValueKey('signup_sms_otp_input')),
          findsNothing,
        );
        expect(find.textContaining('Mobile'), findsNothing);
        expect(find.textContaining('SMS'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const ValueKey('signup_submit_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('signup_submit_btn')));
        await tester.pumpAndSettle();
        expect(find.text('First Name is required'), findsOneWidget);
        expect(find.text('Last Name is required'), findsOneWidget);
        expect(find.text('Email address is required'), findsOneWidget);
        expect(fakeReg.startSignUpCalls, 0);

        await tester.enterText(
          find.byKey(const ValueKey('signup_first_name_input')),
          'Riya',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_last_name_input')),
          'Sharma',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_email_input')),
          'riya@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_employee_id_input')),
          'EMP-2050',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_password_input')),
          'Teklyn@2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_confirm_password_input')),
          'Teklyn@2026',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('signup_submit_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('signup_submit_btn')));
        await tester.pumpAndSettle();

        expect(fakeReg.startSignUpCalls, 1);
        expect(find.text('Verify Email & Continue'), findsOneWidget);

        // Wrong OTP -> error message
        await tester.enterText(
          find.byKey(const ValueKey('signup_email_otp_input')),
          '000000',
        );
        await tester.tap(
          find.byKey(const ValueKey('signup_verify_email_otp_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Invalid or expired 6-digit verification code'),
          findsOneWidget,
        );

        // Valid OTP -> navigates to Attendance Home
        await tester.enterText(
          find.byKey(const ValueKey('signup_email_otp_input')),
          '654321',
        );
        await tester.tap(
          find.byKey(const ValueKey('signup_verify_email_otp_btn')),
        );
        await tester.pumpAndSettle();
        expect(fakeReg.verifyEmailOtpCalls, 2);
        expect(fakeProfileSync.syncCalls, 1);
        expect(
          fakeProfileSync.recordsByClerkId['user_signup_2050']?.email,
          'riya@teklyn.in',
        );
        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
        expect(find.text('Riya Sharma'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.profile)));
        await tester.pumpAndSettle();
        expect(find.text('Supabase Profile Synced'), findsOneWidget);
        expect(find.textContaining('EMP-2050'), findsOneWidget);
        await tester.tap(find.text('Personal details'));
        await tester.pumpAndSettle();
        expect(find.text('Employee ID'), findsOneWidget);
        expect(find.text('EMP-2050'), findsOneWidget);
      },
    );

    testWidgets(
      'enforces legal consent and username when enabled by Clerk requirements',
      (WidgetTester tester) async {
        final fakeAuth = _TestAuthService();
        final fakeReg = _TestRegistrationService(
          customRequirements: const ClerkSignUpRequirements(
            firstNameEnabled: false,
            lastNameEnabled: false,
            usernameEnabled: true,
            usernameRequired: true,
            legalConsentEnabled: true,
          ),
        );

        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            registrationService: fakeReg,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('create_account_btn')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('create_account_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('signup_username_input')),
          'riya_sharma',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_email_input')),
          'riya@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_password_input')),
          'Teklyn@2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_confirm_password_input')),
          'Teklyn@2026',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('signup_submit_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('signup_submit_btn')));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Please accept the Terms of Service and Privacy Policy to continue.',
          ),
          findsOneWidget,
        );
        expect(fakeReg.startSignUpCalls, 0);
      },
    );

    testWidgets(
      'keeps user on RegistrationPage on profile sync failure and allows retry without re-registering',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeAuth = _TestAuthService();
        final fakeReg = _TestRegistrationService();
        final fakeProfileSync = _TestProfileSyncService(
          failError: 'Network error while contacting Supabase.',
        );

        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            registrationService: fakeReg,
            profileSyncService: fakeProfileSync,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('create_account_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('signup_first_name_input')),
          'Riya',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_last_name_input')),
          'Sharma',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_email_input')),
          'riya@teklyn.in',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_password_input')),
          'Teklyn@2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('signup_confirm_password_input')),
          'Teklyn@2026',
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('signup_submit_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('signup_submit_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('signup_email_otp_input')),
          '654321',
        );
        await tester.tap(
          find.byKey(const ValueKey('signup_verify_email_otp_btn')),
        );
        await tester.pumpAndSettle();

        // Clerk registration & OTP succeeded once, sync failed -> stay on RegistrationPage with Retry button
        expect(fakeReg.startSignUpCalls, 1);
        expect(fakeReg.verifyEmailOtpCalls, 1);
        expect(fakeProfileSync.syncCalls, 1);
        expect(find.byType(AttendanceHomePage), findsNothing);
        expect(find.text('Email Verified in Clerk'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('signup_retry_profile_sync_btn')),
          findsOneWidget,
        );

        // Retry sync without creating another Clerk account -> completes and navigates Home
        fakeProfileSync.failError = null;
        await tester.tap(
          find.byKey(const ValueKey('signup_retry_profile_sync_btn')),
        );
        await tester.pumpAndSettle();

        expect(fakeReg.startSignUpCalls, 1);
        expect(fakeReg.verifyEmailOtpCalls, 1);
        expect(fakeProfileSync.syncCalls, 2);
        expect(fakeProfileSync.recordsByClerkId.length, 1);
        await confirmAndroidSetup(tester);
        expect(find.byType(AttendanceHomePage), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey(EmployeeTab.profile)));
        await tester.pumpAndSettle();
        expect(find.text('Supabase Profile Synced'), findsOneWidget);
      },
    );
  });

  group('ForgotPasswordPage (Forgot Password + Reset Password)', () {
    testWidgets(
      'sends recovery OTP, validates OTP step & Clerk password policy, resets password and returns to sign in',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(768, 1024);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        final fakeAuth = _TestAuthService();
        final fakeRecovery = _TestForgotPasswordService(
          onReset: (user) => fakeAuth._fakeUser = user,
          policy: const ClerkPasswordPolicy(
            minLength: 10,
            requireUppercase: true,
            requireLowercase: true,
            requireNumbers: true,
            requireSpecialChar: true,
          ),
        );

        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: fakeAuth,
            forgotPasswordService: fakeRecovery,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('forgot_password_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Forgot password?'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('forgot_send_otp_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Email address is required'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('forgot_email_input')),
          'aarav@teklyn.in',
        );
        await tester.tap(find.byKey(const ValueKey('forgot_send_otp_btn')));
        await tester.pumpAndSettle();
        expect(fakeRecovery.sendOtpCalls, 1);

        // Step 2: Dedicated OTP Verification step + Resend cooldown
        expect(find.text('Check your email'), findsOneWidget);
        expect(find.text('Resend code in 1:00'), findsOneWidget);
        await tester.pump(const Duration(seconds: 61));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('forgot_resend_otp_btn')));
        await tester.pumpAndSettle();
        expect(fakeRecovery.resendOtpCalls, 1);

        await tester.enterText(
          find.byKey(const ValueKey('forgot_otp_input')),
          '901234',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('forgot_verify_otp_btn')));
        await tester.pumpAndSettle();

        // Step 3: Reset Password screen with Clerk configured password policy (min 10)
        expect(find.text('10+ chars'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('forgot_new_password_input')),
          'Short1!',
        );
        await tester.enterText(
          find.byKey(const ValueKey('forgot_confirm_password_input')),
          'Mismatch1!',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('forgot_reset_submit_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('forgot_reset_submit_btn')));
        await tester.pumpAndSettle();
        expect(
          find.text('Password must be at least 10 characters'),
          findsOneWidget,
        );
        expect(find.text('Passwords do not match'), findsOneWidget);
        expect(fakeRecovery.resetPasswordCalls, 0);

        // Strong matching password meeting Clerk policy -> resets password & enters Home
        await tester.enterText(
          find.byKey(const ValueKey('forgot_new_password_input')),
          'NewPass@2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('forgot_confirm_password_input')),
          'NewPass@2026',
        );
        await tester.pumpAndSettle();
        expect(find.text('Strong'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('forgot_reset_submit_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('forgot_reset_submit_btn')));
        await tester.pumpAndSettle();

        expect(fakeRecovery.resetPasswordCalls, 1);
        expect(fakeRecovery.lastUpdatedPassword, 'NewPass@2026');
        expect(find.text('Password updated'), findsOneWidget);
        expect(fakeAuth.signOutCalls, 1);
        await tester.tap(find.text('Sign in'));
        await tester.pumpAndSettle();
        expect(find.text('Welcome back'), findsOneWidget);
        expect(find.byType(AttendanceHomePage), findsNothing);
      },
    );

    testWidgets(
      'returns to OTP step on invalid OTP and locks after 5 attempts',
      (WidgetTester tester) async {
        final fakeRecovery = _TestForgotPasswordService();
        await tester.pumpWidget(
          AttendancePocApp(
            devicePermissionService: const GrantedDevicePermissionsFixture(),
            workspaceService: const MemberWorkspaceFixture(),
            authService: _TestAuthService(),
            forgotPasswordService: fakeRecovery,
          ),
        );
        await tester.pump(FirstRunController.splashDuration);
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('forgot_password_btn')),
        );
        await tester.tap(find.byKey(const ValueKey('forgot_password_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('forgot_email_input')),
          'aarav@teklyn.in',
        );
        await tester.tap(find.byKey(const ValueKey('forgot_send_otp_btn')));
        await tester.pumpAndSettle();

        for (var attempt = 0; attempt < 5; attempt++) {
          await tester.enterText(
            find.byKey(const ValueKey('forgot_otp_input')),
            '000000',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('forgot_verify_otp_btn')));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('forgot_new_password_input')),
            'NewPass@2026',
          );
          await tester.enterText(
            find.byKey(const ValueKey('forgot_confirm_password_input')),
            'NewPass@2026',
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('forgot_reset_submit_btn')),
          );
          await tester.tap(
            find.byKey(const ValueKey('forgot_reset_submit_btn')),
          );
          await tester.pumpAndSettle();
        }

        expect(fakeRecovery.resetPasswordCalls, 5);
        expect(
          find.text(
            'Maximum verification attempts reached. Please request a fresh OTP.',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Continue'),
              )
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets('displays same-password rejection error from Clerk', (
      WidgetTester tester,
    ) async {
      final fakeRecovery = _TestForgotPasswordService(failSamePassword: true);
      await tester.pumpWidget(
        AttendancePocApp(
          devicePermissionService: const GrantedDevicePermissionsFixture(),
          workspaceService: const MemberWorkspaceFixture(),
          authService: _TestAuthService(),
          forgotPasswordService: fakeRecovery,
        ),
      );
      await tester.pump(FirstRunController.splashDuration);
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('forgot_password_btn')),
      );
      await tester.tap(find.byKey(const ValueKey('forgot_password_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('forgot_email_input')),
        'aarav@teklyn.in',
      );
      await tester.tap(find.byKey(const ValueKey('forgot_send_otp_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('forgot_otp_input')),
        '901234',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('forgot_verify_otp_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('forgot_new_password_input')),
        'SamePass@2026',
      );
      await tester.enterText(
        find.byKey(const ValueKey('forgot_confirm_password_input')),
        'SamePass@2026',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('forgot_reset_submit_btn')),
      );
      await tester.tap(find.byKey(const ValueKey('forgot_reset_submit_btn')));
      await tester.pumpAndSettle();

      expect(
        find.text('New password must be different from your current password.'),
        findsOneWidget,
      );
    });
  });
}
