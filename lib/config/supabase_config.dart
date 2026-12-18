import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'clerk_config.dart';
import 'env_config.dart';

/// Raised when Supabase failed initialization or configuration validation.
class SupabaseConfigException implements Exception {
  const SupabaseConfigException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Configures Supabase as the data backend using Clerk as Supabase's
/// third-party authentication provider via the `accessToken` callback.
///
/// Only client-safe `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` values
/// are permitted. Built-in `supabase.auth` stays disabled because `accessToken`
/// is supplied dynamically by Clerk.
abstract final class SupabaseConfig {
  static bool _isInitialized = false;
  static String? _initializationError;
  static Future<void>? _initFuture;

  static bool get isInitialized => _isInitialized;
  static String? get initializationError => _initializationError;

  static SupabaseClient? get clientOrNull =>
      _isInitialized ? Supabase.instance.client : null;

  /// Initializes [Supabase] with Clerk's dynamic session JWT provider.
  static Future<void> initialize({
    Future<String?> Function()? accessTokenProvider,
  }) {
    if (_isInitialized) return Future<void>.value();
    return _initFuture ??= _performInitialize(
      accessTokenProvider: accessTokenProvider,
    );
  }

  /// Waits for any in-flight or post-frame [SupabaseClerkInitializer] setup
  /// to complete when Supabase environment variables are configured.
  static Future<void> ensureInitialized() async {
    if (_isInitialized) return;
    if (_initFuture != null) {
      await _initFuture;
      return;
    }
    if (!EnvConfig.isSupabaseConfigured) {
      return;
    }

    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    await completer.future;

    if (_initFuture != null) {
      await _initFuture;
    }
  }

  static Future<void> _performInitialize({
    Future<String?> Function()? accessTokenProvider,
  }) async {
    final url = EnvConfig.supabaseUrl.trim();
    final key = EnvConfig.supabasePublishableKey.trim();
    final validationError = EnvConfig.validateSupabaseConfig(url, key);
    if (validationError != null) {
      _initializationError = validationError;
      debugPrint('[SupabaseConfig] $_initializationError');
      _initFuture = null;
      return;
    }

    try {
      await Supabase.initialize(
        url: url,
        publishableKey: key,
        accessToken:
            accessTokenProvider ?? () => ClerkConfig.getSupabaseAccessToken(),
      );
      _isInitialized = true;
      _initializationError = null;
      debugPrint(
        '[SupabaseConfig] Supabase initialized with Clerk third-party accessToken.',
      );
    } catch (error) {
      _isInitialized = false;
      _initializationError = 'Failed to initialize Supabase: $error';
      debugPrint('[SupabaseConfig] $_initializationError');
    } finally {
      _initFuture = null;
    }
  }

  static Future<void> dispose() async {
    _initFuture = null;
    if (_isInitialized) {
      await Supabase.instance.dispose();
      _isInitialized = false;
    }
  }
}
