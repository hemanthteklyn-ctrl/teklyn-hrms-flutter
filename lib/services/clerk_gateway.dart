import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:clerk_flutter/clerk_flutter.dart';

import '../config/clerk_config.dart';
import '../utils/app_validators.dart';
import 'auth_service.dart';

/// Shared Clerk operation runner and readiness verifier.
abstract final class ClerkGateway {
  static bool get isReady => ClerkConfig.isInitialized;

  static ClerkAuthState? get authStateOrNull => ClerkConfig.authStateOrNull;

  /// Converts Clerk's [clerk.PasswordSettings] into a [ClerkPasswordPolicy].
  static ClerkPasswordPolicy passwordPolicyFromSettings(
    clerk.PasswordSettings pwdSettings,
  ) {
    return ClerkPasswordPolicy(
      minLength: pwdSettings.minLength > 0 ? pwdSettings.minLength : 8,
      maxLength: pwdSettings.maxLength,
      requireUppercase: pwdSettings.requireUppercase,
      requireLowercase: pwdSettings.requireLowercase,
      requireNumbers: pwdSettings.requireNumbers,
      requireSpecialChar: pwdSettings.requireSpecialChar,
      allowedSpecialCharacters: pwdSettings.allowedSpecialCharacters.isNotEmpty
          ? pwdSettings.allowedSpecialCharacters
          : const ClerkPasswordPolicy().allowedSpecialCharacters,
    );
  }

  /// Reads the active [ClerkPasswordPolicy] from [state] if initialized.
  static ClerkPasswordPolicy passwordPolicyFor(ClerkAuthState? state) {
    if (state == null || state.isNotAvailable) {
      return const ClerkPasswordPolicy();
    }
    return passwordPolicyFromSettings(state.env.user.passwordSettings);
  }

  static Future<ClerkAuthState> ensureEnvironmentReady({
    ClerkAuthState? overrideState,
  }) async {
    final state = overrideState ?? ClerkConfig.authState;
    if (state.isNotAvailable) {
      try {
        await state.refreshEnvironment();
        await state.refreshClient();
      } catch (_) {
        // Handled below if environment remains unavailable.
      }
    }
    if (state.isNotAvailable) {
      throw const AuthAppException(
        'Unable to reach Clerk authentication servers. Check your internet connection and retry.',
      );
    }
    return state;
  }

  /// Runs a Clerk SDK operation while capturing any [clerk.ClerkError] emitted
  /// on [ClerkAuthState.errorStream] or thrown synchronously/asynchronously.
  static Future<T> runOperation<T>(
    Future<T> Function() action, {
    ClerkAuthState? overrideState,
  }) async {
    clerk.ClerkError? capturedError;
    StreamSubscription<clerk.ClerkError>? localSub;

    if (overrideState != null) {
      localSub = overrideState.errorStream.listen((err) {
        capturedError ??= err;
      });
    } else {
      ClerkConfig.setActiveErrorSink((err) {
        capturedError ??= err;
      });
    }

    try {
      final result = await action();
      await Future<void>.microtask(() {});
      if (capturedError != null) {
        throw capturedError!;
      }
      return result;
    } finally {
      await localSub?.cancel();
      if (overrideState == null) {
        ClerkConfig.setActiveErrorSink(null);
      }
    }
  }
}
