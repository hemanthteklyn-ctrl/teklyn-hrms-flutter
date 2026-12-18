import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:flutter/material.dart';

import '../config/clerk_config.dart';
import '../models/auth_user.dart';
import 'clerk_gateway.dart';

class AuthLoginResult {
  const AuthLoginResult({
    this.user,
    this.oauthRedirectInitiated = false,
    this.needsSecondFactor = false,
    this.secondFactorStrategies = const [],
  });

  final AuthUser? user;
  final bool oauthRedirectInitiated;
  final bool needsSecondFactor;
  final List<clerk.Strategy> secondFactorStrategies;
}

class AuthAppException implements Exception {
  const AuthAppException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Handles Clerk authentication workflows (Password sign-in, Email OTP sign-in,
/// Google OAuth, optional Second Factor OTP, and Sign Out).
class AuthService {
  AuthService({ClerkAuthState? authState}) : _overrideAuthState = authState;

  final ClerkAuthState? _overrideAuthState;

  ClerkAuthState? get _stateOrNull =>
      _overrideAuthState ?? ClerkConfig.authStateOrNull;

  ClerkAuthState get _state => _overrideAuthState ?? ClerkConfig.authState;

  bool get isBackendReady =>
      _overrideAuthState != null || ClerkConfig.isInitialized;

  String? get configurationError => ClerkConfig.initializationError;

  bool get isSignedIn => _stateOrNull?.isSignedIn ?? false;

  AuthUser? get currentUser {
    final state = _stateOrNull;
    final user = state?.user;
    if (state?.isSignedIn != true || user == null) return null;
    return AuthUser.fromClerkUser(user);
  }

  Listenable? get authListenable => _stateOrNull;

  AuthLoginResult? get pendingSecondFactor {
    final state = _stateOrNull;
    if (state == null ||
        state.isSignedIn ||
        (state.signIn?.needsSecondFactor != true &&
            state.signIn?.needsClientTrust != true)) {
      return null;
    }
    return _evaluateSignInState(state);
  }

  bool get isPasswordSignInSupported {
    final state = _stateOrNull;
    if (state == null || state.isNotAvailable) return true;
    return state.env.config.firstFactors.contains(clerk.Strategy.password);
  }

  bool get isEmailOtpSignInSupported {
    final state = _stateOrNull;
    if (state == null || state.isNotAvailable) return true;
    return state.env.config.firstFactors.contains(clerk.Strategy.emailCode);
  }

  bool get isGoogleSignInSupported =>
      _hasConnection(clerk.Strategy.oauthGoogle);
  bool get isAppleSignInSupported => _hasConnection(clerk.Strategy.oauthApple);

  bool _hasConnection(clerk.Strategy strategy) {
    final state = _stateOrNull;
    if (state == null || state.isNotAvailable) return false;
    return state.env.socialConnections.any((c) => c.strategy == strategy);
  }

  Future<void> setSessionRetention(bool retain) =>
      ClerkConfig.setSessionRetention(retain);

  /// Signs in using Email or Username + Password via Clerk `Strategy.password`.
  Future<AuthLoginResult> signInWithPassword({
    required String identifier,
    required String password,
  }) async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.resetClient(),
      overrideState: _overrideAuthState,
    );

    await ClerkGateway.runOperation(
      () => state.attemptSignIn(
        strategy: clerk.Strategy.password,
        identifier: identifier.trim(),
        password: password,
      ),
      overrideState: _overrideAuthState,
    );

    return _evaluateSignInState(state);
  }

  /// Sends a 6-digit Email OTP challenge via Clerk `Strategy.emailCode`.
  Future<void> sendEmailOtpForSignIn({required String email}) async {
    final state = await _ensureReady();
    if (!state.env.config.firstFactors.contains(clerk.Strategy.emailCode)) {
      throw const AuthAppException(
        'Email OTP sign-in is not enabled in your Clerk Dashboard.',
      );
    }

    await ClerkGateway.runOperation(
      () => state.resetClient(),
      overrideState: _overrideAuthState,
    );

    await ClerkGateway.runOperation(
      () => state.attemptSignIn(
        strategy: clerk.Strategy.emailCode,
        identifier: email.trim().toLowerCase(),
      ),
      overrideState: _overrideAuthState,
    );

    final verifying =
        state.signIn?.isVerifying(
          clerk.Stage.first,
          clerk.Strategy.emailCode,
        ) ??
        false;
    if (!verifying && state.user == null) {
      throw const AuthAppException(
        'Could not prepare Email OTP verification. Verify the email address and Clerk settings.',
      );
    }
  }

  /// Resends the 6-digit Email OTP challenge for the active Clerk SignIn.
  Future<void> resendEmailOtpForSignIn() async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.resendCode(clerk.Strategy.emailCode),
      overrideState: _overrideAuthState,
    );
  }

  /// Verifies the 6-digit Email OTP code via Clerk `Strategy.emailCode`.
  Future<AuthLoginResult> verifyEmailOtpForSignIn({
    required String code,
  }) async {
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.attemptSignIn(
        strategy: clerk.Strategy.emailCode,
        code: code.trim(),
      ),
      overrideState: _overrideAuthState,
    );

    return _evaluateSignInState(state);
  }

  /// Prepares a second-factor / device-trust verification challenge when required.
  Future<void> prepareSecondFactor({required clerk.Strategy strategy}) async {
    if (strategy == clerk.Strategy.phoneCode) {
      throw const AuthAppException(
        'SMS verification is disabled. Use Email Code or Authenticator App instead.',
      );
    }
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.attemptSignIn(strategy: strategy),
      overrideState: _overrideAuthState,
    );
  }

  /// Verifies a second-factor / device-trust code when required by Clerk.
  Future<AuthLoginResult> verifySecondFactor({
    required clerk.Strategy strategy,
    required String code,
  }) async {
    if (strategy == clerk.Strategy.phoneCode) {
      throw const AuthAppException(
        'SMS verification is disabled. Use Email Code or Authenticator App instead.',
      );
    }
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.attemptSignIn(strategy: strategy, code: code.trim()),
      overrideState: _overrideAuthState,
    );
    return _evaluateSignInState(state);
  }

  Future<void> resendSecondFactor({required clerk.Strategy strategy}) async {
    if (strategy == clerk.Strategy.phoneCode) {
      throw const AuthAppException(
        'SMS verification is disabled. Use Email Code or Authenticator App instead.',
      );
    }
    final state = await _ensureReady();
    await ClerkGateway.runOperation(
      () => state.resendCode(strategy),
      overrideState: _overrideAuthState,
    );
  }

  /// Signs in with Google using Clerk's `ssoSignIn` flow (external browser +
  /// Android deep link redirect when configured, or in-app WebView fallback).
  Future<AuthLoginResult> signInWithGoogle(BuildContext context) =>
      _signInWithProvider(context, clerk.Strategy.oauthGoogle, 'Google');

  Future<AuthLoginResult> signInWithApple(BuildContext context) =>
      _signInWithProvider(context, clerk.Strategy.oauthApple, 'Apple');

  Future<AuthLoginResult> _signInWithProvider(
    BuildContext context,
    clerk.Strategy strategy,
    String provider,
  ) async {
    final state = await _ensureReady();
    if (!_hasConnection(strategy)) {
      throw AuthAppException(
        '$provider sign-in is not enabled for this Clerk instance.',
      );
    }

    await ClerkGateway.runOperation(
      () => state.resetClient(),
      overrideState: _overrideAuthState,
    );

    if (!context.mounted) {
      return const AuthLoginResult();
    }

    await ClerkGateway.runOperation(
      () => state.ssoSignIn(context, strategy),
      overrideState: _overrideAuthState,
    );

    final user = await completePendingOAuthTransferIfNeeded();
    if (user != null) {
      return AuthLoginResult(user: user);
    }
    if (state.signIn?.needsSecondFactor == true ||
        state.signIn?.needsClientTrust == true) {
      return _evaluateSignInState(state);
    }

    return const AuthLoginResult(oauthRedirectInitiated: true);
  }

  /// Completes transferable OAuth sign-ins/sign-ups returned via deep link.
  Future<AuthUser?> completePendingOAuthTransferIfNeeded() async {
    final state = _stateOrNull;
    if (state == null) return null;

    if (!state.isSignedIn &&
        (state.signIn?.isTransferable == true ||
            state.signUp?.isTransferable == true)) {
      await ClerkGateway.runOperation(
        () => state.transfer(),
        overrideState: _overrideAuthState,
      );
    }

    return currentUser;
  }

  Future<void> signOut() async {
    if (!isBackendReady) return;
    await ClerkGateway.runOperation(
      () => _state.signOut(),
      overrideState: _overrideAuthState,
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

  AuthLoginResult _evaluateSignInState(ClerkAuthState state) {
    final user = currentUser;
    if (user != null) {
      return AuthLoginResult(user: user);
    }

    final signIn = state.signIn;
    if (signIn != null &&
        (signIn.needsSecondFactor || signIn.needsClientTrust)) {
      final supportedSecondFactors = signIn
          .factorsFor(clerk.Stage.second)
          .map((f) => f.strategy)
          .where((s) => s != clerk.Strategy.phoneCode)
          .toList(growable: false);
      if (supportedSecondFactors.isEmpty) {
        throw const AuthAppException(
          'SMS two-step verification is disabled. Enable Email Code or Authenticator App in your Clerk Dashboard.',
        );
      }
      return AuthLoginResult(
        needsSecondFactor: true,
        secondFactorStrategies: supportedSecondFactors,
      );
    }

    throw const AuthAppException(
      'Sign-in did not complete. Please verify your credentials and try again.',
    );
  }
}
