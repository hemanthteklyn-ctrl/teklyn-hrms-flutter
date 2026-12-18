import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:clerk_flutter/clerk_flutter.dart';

import '../config/clerk_config.dart';
import '../models/auth_user.dart';
import '../utils/app_validators.dart';
import 'auth_service.dart';
import 'clerk_gateway.dart';

class ResetPasswordResult {
  const ResetPasswordResult({
    this.signedInUser,
    this.needsSecondFactor = false,
  });

  final AuthUser? signedInUser;
  final bool needsSecondFactor;
}

/// Handles Clerk Forgot Password & Reset Password via 6-digit email recovery OTP.
class ForgotPasswordService {
  ForgotPasswordService({ClerkAuthState? authState})
    : _overrideAuthState = authState;

  final ClerkAuthState? _overrideAuthState;

  ClerkAuthState? get _stateOrNull =>
      _overrideAuthState ?? ClerkConfig.authStateOrNull;

  bool get isBackendReady =>
      _overrideAuthState != null || ClerkConfig.isInitialized;

  /// Returns Clerk's configured password requirements from the live [Environment].
  ClerkPasswordPolicy getPasswordPolicy() =>
      ClerkGateway.passwordPolicyFor(_stateOrNull);

  /// Dispatches a 6-digit password reset email code via Clerk
  /// `initiatePasswordReset(strategy: Strategy.resetPasswordEmailCode)`.
  Future<void> sendRecoveryOtp({required String email}) async {
    final state = await _ensureReady();
    if (!state.env.config.firstFactors.contains(
      clerk.Strategy.resetPasswordEmailCode,
    )) {
      throw const AuthAppException(
        'Email password reset is not enabled in your Clerk Dashboard.',
      );
    }

    await ClerkGateway.runOperation(
      () => state.resetClient(),
      overrideState: _overrideAuthState,
    );

    await ClerkGateway.runOperation(
      () => state.initiatePasswordReset(
        identifier: email.trim().toLowerCase(),
        strategy: clerk.Strategy.resetPasswordEmailCode,
      ),
      overrideState: _overrideAuthState,
    );

    if (state.signIn?.status != clerk.Status.needsFirstFactor) {
      throw const AuthAppException(
        'Unable to initiate password reset for that email address.',
      );
    }
  }

  /// Resends the 6-digit password reset code via `resendCode`.
  Future<void> resendRecoveryOtp() async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.resendCode(clerk.Strategy.resetPasswordEmailCode),
      overrideState: _overrideAuthState,
    );
  }

  /// Verifies the 6-digit reset OTP and updates the user's password in Clerk
  /// via `attemptSignIn(strategy: Strategy.resetPasswordEmailCode, code, password)`.
  Future<ResetPasswordResult> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.attemptSignIn(
        strategy: clerk.Strategy.resetPasswordEmailCode,
        identifier: email.trim().toLowerCase(),
        code: code.trim(),
        password: newPassword,
      ),
      overrideState: _overrideAuthState,
    );

    final user = state.user;
    if (state.isSignedIn && user != null) {
      return ResetPasswordResult(signedInUser: AuthUser.fromClerkUser(user));
    }

    final signIn = state.signIn;
    if (signIn != null &&
        (signIn.needsSecondFactor || signIn.needsClientTrust)) {
      return const ResetPasswordResult(needsSecondFactor: true);
    }

    throw const AuthAppException(
      'Unable to reset password. Verify the 6-digit code and try again.',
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
