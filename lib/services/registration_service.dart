import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:clerk_flutter/clerk_flutter.dart';

import '../config/clerk_config.dart';
import '../models/auth_user.dart';
import '../utils/app_validators.dart';
import 'auth_service.dart';
import 'clerk_gateway.dart';

/// Dynamic sign-up field and verification requirements derived from Clerk [clerk.Environment].
class ClerkSignUpRequirements {
  const ClerkSignUpRequirements({
    this.firstNameEnabled = true,
    this.firstNameRequired = false,
    this.lastNameEnabled = true,
    this.lastNameRequired = false,
    this.usernameEnabled = false,
    this.usernameRequired = false,
    this.passwordEnabled = true,
    this.passwordRequired = true,
    this.legalConsentEnabled = false,
    this.supportsEmailCode = true,
    this.passwordPolicy = const ClerkPasswordPolicy(),
  });

  final bool firstNameEnabled;
  final bool firstNameRequired;
  final bool lastNameEnabled;
  final bool lastNameRequired;
  final bool usernameEnabled;
  final bool usernameRequired;
  final bool passwordEnabled;
  final bool passwordRequired;
  final bool legalConsentEnabled;
  final bool supportsEmailCode;
  final ClerkPasswordPolicy passwordPolicy;

  factory ClerkSignUpRequirements.fromEnvironment(clerk.Environment env) {
    final attrs = env.user.attributes;
    final firstName = attrs[clerk.UserAttribute.firstName];
    final lastName = attrs[clerk.UserAttribute.lastName];
    final username = attrs[clerk.UserAttribute.username];
    final password = attrs[clerk.UserAttribute.password];

    return ClerkSignUpRequirements(
      firstNameEnabled: firstName?.isEnabled ?? false,
      firstNameRequired:
          (firstName?.isEnabled ?? false) && (firstName?.isRequired ?? false),
      lastNameEnabled: lastName?.isEnabled ?? false,
      lastNameRequired:
          (lastName?.isEnabled ?? false) && (lastName?.isRequired ?? false),
      usernameEnabled: username?.isEnabled ?? false,
      usernameRequired:
          (username?.isEnabled ?? false) && (username?.isRequired ?? false),
      passwordEnabled: password?.isEnabled ?? true,
      passwordRequired:
          (password?.isEnabled ?? true) && (password?.isRequired ?? true),
      legalConsentEnabled: env.user.signUp.legalConsentEnabled,
      supportsEmailCode: env.supportsEmailCode,
      passwordPolicy: ClerkGateway.passwordPolicyFromSettings(
        env.user.passwordSettings,
      ),
    );
  }
}

class SignUpStepResult {
  const SignUpStepResult({
    this.isComplete = false,
    this.needsEmailOtp = false,
    this.user,
  });

  final bool isComplete;
  final bool needsEmailOtp;
  final AuthUser? user;
}

/// Orchestrates Clerk Sign Up and 6-digit Email OTP verification.
class RegistrationService {
  RegistrationService({ClerkAuthState? authState})
    : _overrideAuthState = authState;

  final ClerkAuthState? _overrideAuthState;

  ClerkAuthState? get _stateOrNull =>
      _overrideAuthState ?? ClerkConfig.authStateOrNull;

  bool get isBackendReady =>
      _overrideAuthState != null || ClerkConfig.isInitialized;

  ClerkSignUpRequirements getSignUpRequirements() {
    final state = _stateOrNull;
    if (state == null || state.isNotAvailable) {
      return const ClerkSignUpRequirements();
    }
    return ClerkSignUpRequirements.fromEnvironment(state.env);
  }

  /// Creates the Clerk SignUp and sends an Email Verification OTP if required.
  Future<SignUpStepResult> startSignUp({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? username,
    String? employeeId,
    bool legalAccepted = false,
  }) async {
    final state = await _ensureReady();
    final requirements = ClerkSignUpRequirements.fromEnvironment(state.env);

    await ClerkGateway.runOperation(
      () => state.resetClient(),
      overrideState: _overrideAuthState,
    );

    final trimmedEmployeeId = employeeId?.trim();
    final metadata = (trimmedEmployeeId != null && trimmedEmployeeId.isNotEmpty)
        ? <String, dynamic>{'employee_id': trimmedEmployeeId}
        : null;

    await ClerkGateway.runOperation(
      () => state.attemptSignUp(
        strategy: clerk.Strategy.password,
        emailAddress: email.trim().toLowerCase(),
        password: requirements.passwordEnabled ? password : null,
        passwordConfirmation: requirements.passwordEnabled ? password : null,
        firstName:
            requirements.firstNameEnabled &&
                firstName != null &&
                firstName.trim().isNotEmpty
            ? firstName.trim()
            : null,
        lastName:
            requirements.lastNameEnabled &&
                lastName != null &&
                lastName.trim().isNotEmpty
            ? lastName.trim()
            : null,
        username:
            requirements.usernameEnabled &&
                username != null &&
                username.trim().isNotEmpty
            ? username.trim()
            : null,
        legalAccepted: requirements.legalConsentEnabled ? legalAccepted : null,
        metadata: metadata,
      ),
      overrideState: _overrideAuthState,
    );

    return _evaluateAndPrepareVerification(state);
  }

  /// Resends the Email Verification OTP for the current Clerk SignUp.
  Future<void> resendEmailOtp() async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.resendCode(clerk.Strategy.emailCode),
      overrideState: _overrideAuthState,
    );
  }

  /// Verifies the 6-digit Email OTP for the current Clerk SignUp.
  Future<SignUpStepResult> verifyEmailOtp({required String otp}) async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.attemptSignUp(
        strategy: clerk.Strategy.emailCode,
        code: otp.trim(),
      ),
      overrideState: _overrideAuthState,
    );

    return _evaluateAndPrepareVerification(state);
  }

  Future<void> signOut() async {
    if (!isBackendReady) return;
    final state = _overrideAuthState ?? ClerkConfig.authState;
    await ClerkGateway.runOperation(
      () => state.signOut(),
      overrideState: _overrideAuthState,
    );
  }

  Future<SignUpStepResult> _evaluateAndPrepareVerification(
    ClerkAuthState state,
  ) async {
    final user = state.user;
    if (user != null) {
      return SignUpStepResult(
        isComplete: true,
        user: AuthUser.fromClerkUser(user),
      );
    }

    final signUp = state.signUp;
    if (signUp == null) {
      throw const AuthAppException(
        'Sign-up session was not created. Please try again.',
      );
    }

    if (signUp.unverified(clerk.Field.emailAddress)) {
      if (!state.env.supportsEmailCode) {
        throw const AuthAppException(
          'Email verification code (OTP) is not enabled in your Clerk Dashboard. Enable Email verification code under User & Authentication.',
        );
      }

      if (!signUp.isVerifying(clerk.Strategy.emailCode)) {
        await ClerkGateway.runOperation(
          () => state.attemptSignUp(strategy: clerk.Strategy.emailCode),
          overrideState: _overrideAuthState,
        );
      }

      return const SignUpStepResult(needsEmailOtp: true);
    }

    if (signUp.missingFields.isNotEmpty) {
      final missing = signUp.missingFields.map((f) => f.name).join(', ');
      throw AuthAppException(
        'Additional required fields are missing for sign-up: $missing.',
      );
    }

    throw const AuthAppException(
      'Unable to complete registration. Check your Clerk instance sign-up settings.',
    );
  }

  Future<ClerkAuthState> _ensureReady() {
    if (!isBackendReady) {
      throw StateError(
        ClerkConfig.initializationError ??
            'Clerk is not initialized. Provide CLERK_PUBLISHABLE_KEY via '
                '--dart-define=CLERK_PUBLISHABLE_KEY=pk_test_... or '
                '--dart-define-from-file=.env.json.',
      );
    }
    return ClerkGateway.ensureEnvironmentReady(
      overrideState: _overrideAuthState,
    );
  }
}
