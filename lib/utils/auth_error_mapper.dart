import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/clerk_config.dart';
import '../config/supabase_config.dart';
import '../services/auth_service.dart';

/// Maps Clerk SDK, configuration, and network exceptions into user-friendly messages.
abstract final class AuthErrorMapper {
  static bool isCodeExpired(Object error) =>
      _hasCode(error, 'verification_expired');

  static bool isIncorrectCode(Object error) =>
      _hasCode(error, 'form_code_incorrect') ||
      _hasCode(error, 'verification_failed');

  static bool isIncorrectPassword(Object error) =>
      _hasCode(error, 'form_password_incorrect') ||
      _hasCode(error, 'account_lockout_warning');

  static ({Duration? retryAfter, String? message})? accountLockout(
    Object error,
  ) {
    if (error is! clerk.ClerkError) return null;
    final detail = error.errors?.errors
        ?.where((error) => error.code == 'user_locked')
        .firstOrNull;
    if (detail == null) return null;
    final raw = detail.meta?['lockout_expires_in_seconds'];
    final seconds = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    return (
      retryAfter: seconds != null && seconds > 0
          ? Duration(seconds: seconds)
          : null,
      message: detail.longMessage,
    );
  }

  static bool _hasCode(Object error, String code) {
    return error is clerk.ClerkError &&
        (error.errors?.errors?.any((detail) => detail.code == code) ?? false);
  }

  static String map(Object error) {
    if (error is AuthAppException) {
      return error.message;
    }

    if (error is clerk.ClerkError) {
      final collectionMsg = error.errors?.errorMessage.trim();
      final firstCode =
          error.errors?.errors?.firstOrNull?.code?.toLowerCase() ?? '';

      if (error.code == clerk.ClerkErrorCode.tooManyRetries ||
          firstCode == 'too_many_requests' ||
          firstCode == 'rate_limit_exceeded') {
        return 'Too many attempts in a short window. Please wait a moment and try again.';
      }
      if (error.code == clerk.ClerkErrorCode.passwordMatchError) {
        return 'Passwords do not match.';
      }
      if (error.code == clerk.ClerkErrorCode.legalAcceptanceRequired) {
        return 'Please accept the Terms of Service and Privacy Policy to continue.';
      }
      if (error.code == clerk.ClerkErrorCode.noSuchFirstFactorStrategy) {
        return 'This sign-in method is not enabled in your Clerk Dashboard settings.';
      }
      if (error.code == clerk.ClerkErrorCode.noSuchSecondFactorStrategy) {
        return 'The requested verification factor is not enabled for this account.';
      }
      if (error.code == clerk.ClerkErrorCode.passwordResetStrategyError) {
        return 'Password reset via email code is not supported for this Clerk instance.';
      }
      if (error.code == clerk.ClerkErrorCode.noSessionTokenRetrieved) {
        return 'Session expired. Please sign in again.';
      }

      final messageText = collectionMsg ?? error.toString();
      if (messageText.isNotEmpty) {
        final lowerMsg = messageText.toLowerCase();
        if (firstCode == 'form_code_incorrect' ||
            lowerMsg.contains('incorrect code')) {
          return 'Invalid or expired 6-digit verification code. Please check the code or request a new one.';
        }
        if (firstCode == 'verification_expired' ||
            lowerMsg.contains('expired')) {
          return 'Verification code has expired. Please request a new code.';
        }
        if (firstCode == 'captcha_invalid' ||
            firstCode == 'captcha_missing_token' ||
            lowerMsg.contains('captcha')) {
          return 'Clerk sign-up CAPTCHA is enabled in your Clerk Dashboard, which is unsupported in clerk_flutter beta. Disable bot protection for native clients or adjust Clerk Dashboard settings.';
        }
        if (collectionMsg != null && collectionMsg.isNotEmpty) {
          return collectionMsg;
        }
      }

      if (error.code == clerk.ClerkErrorCode.externalError &&
          error.argument != null) {
        final arg = error.argument!;
        if (arg.contains('SocketException') ||
            arg.contains('ClientException') ||
            arg.contains('Failed host lookup')) {
          return 'Network error. Please verify your internet connection.';
        }
        if (arg.contains('TimeoutException')) {
          return 'Request timed out. Check your internet connection and try again.';
        }
        return arg;
      }

      return error.toString();
    }

    if (error is ClerkJwtException) {
      return error.message;
    }

    if (error is SupabaseConfigException) {
      return error.message;
    }

    if (error is PostgrestException) {
      return _mapPostgrestError(error);
    }

    if (error is TimeoutException) {
      return 'Request timed out. Check your internet connection and try again.';
    }

    if (error is FormatException) {
      return error.message;
    }

    if (error is ArgumentError) {
      return error.message?.toString() ?? error.toString();
    }

    if (error is StateError) {
      return error.message;
    }

    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('ClientException') ||
        text.contains('HandshakeException') ||
        text.contains('Connection refused') ||
        text.contains('Connection reset') ||
        text.contains('Failed host lookup')) {
      return 'Network error. Please verify your internet connection.';
    }

    return text.replaceFirst('Exception: ', '');
  }

  static String _mapPostgrestError(PostgrestException error) {
    final code = error.code ?? '';
    final message = error.message;
    final details = error.details?.toString() ?? '';
    final hint = error.hint ?? '';
    final combinedLower = '$message $details $hint'.toLowerCase();

    if (code == 'PGRST205' ||
        code == '42P01' ||
        combinedLower.contains('does not exist')) {
      return 'Supabase table public.profiles was not found or is not exposed in your API schema.';
    }

    if (code == 'PGRST204') {
      return 'Supabase public.profiles schema mismatch ($message). Verify expected columns match the database table.';
    }

    if (code == '23505' || combinedLower.contains('duplicate key')) {
      if (combinedLower.contains('email')) {
        return 'An employee profile with this email already exists in public.profiles under another Clerk account.';
      }
      return 'An employee profile already exists for this Clerk account.';
    }

    if (code == 'PGRST301' ||
        combinedLower.contains('jwt') ||
        combinedLower.contains('jws') ||
        combinedLower.contains('no suitable key') ||
        combinedLower.contains('signature') ||
        combinedLower.contains('issuer') ||
        combinedLower.contains('token is expired')) {
      return 'Invalid or rejected Clerk JWT. Verify Clerk Third-Party Auth is configured in Supabase Dashboard -> Authentication -> Providers -> Clerk.';
    }

    if (code == '42501' ||
        combinedLower.contains('permission denied') ||
        combinedLower.contains('row-level security') ||
        combinedLower.contains('violates row-level')) {
      if (ClerkConfig.lastTokenHasAuthenticatedRole == false) {
        return 'Clerk session JWT is missing the "authenticated" role claim. Enable the Supabase integration in your Clerk Dashboard.';
      }
      if (ClerkConfig.lastTokenHasAuthenticatedRole == null) {
        return 'Clerk session JWT was not attached to the Supabase request (sent as anon). Please sign in again and retry.';
      }
      if (combinedLower.contains('row-level security') ||
          combinedLower.contains('violates row-level')) {
        return 'Supabase Row Level Security (RLS) policy rejected access to public.profiles. Verify the Clerk JWT "sub" claim matches clerk_user_id.';
      }
      return 'Missing PostgreSQL permissions on public.profiles. Verify SELECT, INSERT, and UPDATE grants for the authenticated role.';
    }

    return message.isNotEmpty
        ? message
        : 'Unable to sync profile with Supabase.';
  }
}
