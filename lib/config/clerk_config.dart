import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'env_config.dart';
import '../services/clerk_session_persistor.dart';
import '../services/clerk_web_storage.dart';
import '../services/local_prefs_service.dart';

enum ClerkJwtFailureReason {
  notInitialized,
  signedOut,
  missingToken,
  invalidJwt,
  expiredToken,
  subjectMismatch,
  missingAuthenticatedRole,
  refreshFailed,
}

/// Typed failure raised when a Clerk session JWT cannot be safely validated
/// for authenticated Supabase requests.
class ClerkJwtException implements Exception {
  const ClerkJwtException(this.reason, this.message);

  final ClerkJwtFailureReason reason;
  final String message;

  @override
  String toString() => message;
}

// Clerk can fall back to a cached client and environment when startup is
// offline. Require a fresh environment before exposing that client to routing.
class _StartupHttpService extends clerk.DefaultHttpService {
  bool starting = true;
  bool receivedClient = false;
  bool receivedEnvironment = false;
  bool _closed = false;

  @override
  void terminate() {
    _closed = true;
    super.terminate();
  }

  @override
  Future<http.Response> send(
    clerk.HttpMethod method,
    Uri uri, {
    Map<String, String>? headers,
    Map<String, dynamic>? params,
    String? body,
  }) async {
    if (_closed) throw StateError('Sign-in request has ended');
    final request = super.send(
      method,
      uri,
      headers: headers,
      params: params,
      body: body,
    );
    if (!starting) return request;
    final stage = uri.path.endsWith('/environment') ? 'environment' : 'client';
    final elapsed = Stopwatch()..start();
    try {
      final response = await request.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          super.terminate();
          throw TimeoutException('Sign-in request timed out');
        },
      );
      debugPrint(
        '[ClerkStartup] $stage HTTP ${response.statusCode} ${elapsed.elapsedMilliseconds}ms',
      );
      if (response.statusCode == 200) {
        if (stage == 'environment') receivedEnvironment = true;
        if (uri.path.endsWith('/client')) receivedClient = true;
      } else if (response.statusCode >= 500 ||
          response.statusCode == 408 ||
          response.statusCode == 429) {
        // A transient GET failure must not make Clerk reset a saved client.
        throw http.ClientException('Temporary sign-in failure');
      }
      return response;
    } catch (error) {
      // Never print exception messages, request URLs, headers or bodies.
      final detail = error.toString().toLowerCase();
      final reason = error is TimeoutException
          ? 'timeout'
          : detail.contains('failed host lookup') ||
                detail.contains('getaddrinfo') ||
                detail.contains('no such host')
          ? 'dns'
          : detail.contains('handshake') || detail.contains('certificate')
          ? 'tls'
          : 'transport';
      debugPrint(
        '[ClerkStartup] $stage $reason ${elapsed.elapsedMilliseconds}ms',
      );
      rethrow;
    }
  }
}

/// Manages Clerk SDK initialization and deep-link handling for Attendance POC
/// using only the client-safe `CLERK_PUBLISHABLE_KEY`.
abstract final class ClerkConfig {
  static const connectionMessage =
      'Unable to connect to sign-in. Check your connection and try again.';
  static ClerkAuthState? _authState;
  static String? _initializationError;
  static StreamSubscription<clerk.ClerkError>? _backgroundErrorSub;
  static void Function(clerk.ClerkError error)? _activeErrorSink;
  static Future<String?>? _inFlightTokenFetch;
  static Future<void>? _initializing;
  static (ClerkAuthState, String, String)? _tokenOwner;
  static bool? _lastTokenHasAuthenticatedRole;
  static ClerkSessionPersistor? _sessionPersistor;

  static Future<void> setSessionRetention(bool retain) async {
    await _sessionPersistor?.setRetention(retain);
  }

  static bool get isInitialized => _authState != null;
  static String? get initializationError => _initializationError;
  static ClerkAuthState? get authStateOrNull => _authState;
  static bool? get lastTokenHasAuthenticatedRole =>
      _lastTokenHasAuthenticatedRole;

  /// Retrieves a valid, auto-refreshed Clerk session JWT for Supabase's
  /// `accessToken` provider.
  ///
  /// Returns `null` cleanly when uninitialized or signed out. When signed in,
  /// validates expiration, subject match, and the `'authenticated'` role claim,
  /// throwing [ClerkJwtException] rather than downgrading requests to `anon`.
  static Future<String?> getSupabaseAccessToken({
    ClerkAuthState? overrideState,
    String? expectedUserId,
  }) async {
    final state = overrideState ?? _authState;
    if (state == null || !state.isSignedIn || state.session == null) {
      return null;
    }

    final userId = state.user?.id;
    final sessionId = state.session?.id;
    if (userId == null ||
        sessionId == null ||
        (expectedUserId != null && expectedUserId.trim() != userId)) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.subjectMismatch,
        'The current Clerk user does not match the requested employee.',
      );
    }
    // The membership preflight and Supabase provider share one refresh.
    final owner = (state, sessionId, userId);
    final existing = _inFlightTokenFetch;
    if (existing != null && _tokenOwner == owner) return existing;
    _tokenOwner = owner;
    final future = _fetchValidSessionJwt(state, sessionId, userId);
    _inFlightTokenFetch = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightTokenFetch, future)) {
        _inFlightTokenFetch = null;
        _tokenOwner = null;
      }
    }
  }

  /// Requires a non-null validated Clerk session JWT before sending an
  /// authenticated database operation.
  static Future<String> requireValidSupabaseAccessToken({
    ClerkAuthState? overrideState,
    String? expectedUserId,
  }) async {
    final state = overrideState ?? _authState;
    if (state == null) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.notInitialized,
        'Clerk is not initialized. Check CLERK_PUBLISHABLE_KEY configuration.',
      );
    }
    if (!state.isSignedIn || state.session == null || state.user == null) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.signedOut,
        'No active Clerk session found. Please sign in again.',
      );
    }

    final jwt = await getSupabaseAccessToken(
      overrideState: state,
      expectedUserId: expectedUserId,
    );
    if (jwt == null || jwt.trim().isEmpty) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.missingToken,
        'Unable to retrieve Clerk session JWT. Please sign in again.',
      );
    }
    return jwt;
  }

  static Future<String?> _fetchValidSessionJwt(
    ClerkAuthState state,
    String sessionId,
    String userId,
  ) async {
    if (!state.isSignedIn || state.session == null) {
      return null;
    }

    late clerk.SessionToken token;
    late Map<String, dynamic> claims;
    try {
      token = await state.sessionToken();
      claims = token.body;
    } on ClerkJwtException {
      rethrow;
    } on clerk.ClerkError catch (error) {
      if (error.code == clerk.ClerkErrorCode.jwtPoorlyFormatted) {
        throw const ClerkJwtException(
          ClerkJwtFailureReason.invalidJwt,
          'Clerk returned a malformed session JWT.',
        );
      }
      if (error.code == clerk.ClerkErrorCode.noSessionTokenRetrieved) {
        throw const ClerkJwtException(
          ClerkJwtFailureReason.missingToken,
          'Clerk session token could not be retrieved. Please sign in again.',
        );
      }
      throw ClerkJwtException(
        ClerkJwtFailureReason.refreshFailed,
        connectionMessage,
      );
    } catch (error) {
      throw ClerkJwtException(
        ClerkJwtFailureReason.invalidJwt,
        'Unable to read the sign-in session.',
      );
    }

    if (!state.isSignedIn || state.session == null) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.signedOut,
        'Clerk session ended before database synchronization completed.',
      );
    }

    final jwt = token.jwt.trim();
    if (jwt.isEmpty || jwt.split('.').length != 3) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.invalidJwt,
        'Clerk session token is missing or invalid.',
      );
    }

    if (token.isExpired) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.expiredToken,
        'Clerk session JWT has expired. Please sign in again.',
      );
    }

    final activeUserId = state.user?.id;
    final subject = claims['sub'];
    if (activeUserId == null ||
        activeUserId.isEmpty ||
        activeUserId != userId ||
        state.session?.id != sessionId ||
        subject is! String ||
        subject.trim() != activeUserId) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.subjectMismatch,
        'Clerk session JWT subject does not match the signed-in employee.',
      );
    }

    final roleClaim = claims['role'];
    final hasAuthenticatedRole = roleClaim == 'authenticated';
    _lastTokenHasAuthenticatedRole = hasAuthenticatedRole;
    if (!hasAuthenticatedRole) {
      debugPrint(
        '[ClerkConfig] Error: Clerk session JWT is missing '
        '"role": "authenticated". Enable the '
        'Supabase integration in Clerk Dashboard.',
      );
      throw const ClerkJwtException(
        ClerkJwtFailureReason.missingAuthenticatedRole,
        'Clerk session JWT is missing the "authenticated" role claim. Enable the Supabase integration in your Clerk Dashboard.',
      );
    }

    return jwt;
  }

  static ClerkAuthState get authState {
    final state = _authState;
    if (state == null) {
      throw StateError(
        _initializationError ??
            'Clerk is not initialized. Provide CLERK_PUBLISHABLE_KEY via '
                '--dart-define=CLERK_PUBLISHABLE_KEY=pk_test_... or '
                '--dart-define-from-file=.env.json.',
      );
    }
    return state;
  }

  /// Registers an active operation sink so foreground Clerk errors are surfaced
  /// cleanly while background token-refresh errors do not throw unhandled.
  static void setActiveErrorSink(void Function(clerk.ClerkError error)? sink) {
    _activeErrorSink = sink;
  }

  static Uri? _redirectionGenerator(
    BuildContext context,
    clerk.Strategy strategy,
  ) {
    if (kIsWeb) return null;
    if (strategy.isOauth) {
      return EnvConfig.oauthRedirectUri;
    }
    return null;
  }

  static Stream<Uri?>? _createDeepLinkStream() {
    final redirectUri = EnvConfig.oauthRedirectUri;
    if (kIsWeb || redirectUri == null) return null;

    return AppLinks().uriLinkStream.map((uri) {
      if (uri.scheme == redirectUri.scheme && uri.host == redirectUri.host) {
        return uri;
      }
      return null;
    });
  }

  /// Initializes [ClerkAuthState] when a valid `CLERK_PUBLISHABLE_KEY` is provided.
  static Future<void> initialize() =>
      _initializing ??= _initialize().whenComplete(() => _initializing = null);

  static Future<void> _initialize() async {
    if (_authState != null) return;

    final key = EnvConfig.clerkPublishableKey.trim();
    final validationError = EnvConfig.validateClerkPublishableKey(key);
    if (validationError != null) {
      _initializationError = validationError;
      debugPrint('[ClerkConfig] $_initializationError');
      return;
    }

    debugPrint('[ClerkStartup] publishable key format valid');
    final transport = _StartupHttpService();
    var stage = 'preferences';
    try {
      final defaultConfig = ClerkAuthConfig(publishableKey: key);
      final persistor = ClerkSessionPersistor(
        kIsWeb ? ClerkWebPersistor(key) : defaultConfig.persistor,
        key,
        await const LocalPrefsService().loadSessionRetention().timeout(
          const Duration(seconds: 5),
        ),
      );
      final config = ClerkAuthConfig(
        publishableKey: key,
        persistor: persistor,
        httpService: transport,
        retryOptions: const clerk.RetryOptions(maxAttempts: 2),
        sessionTokenPolling: false,
        fileCache: kIsWeb ? ClerkWebFileCache() : defaultConfig.fileCache,
        redirectionGenerator: _redirectionGenerator,
        deepLinkStream: _createDeepLinkStream(),
      );

      stage = 'sdk';
      final state = await ClerkAuthState.create(config: config);
      if (!transport.receivedClient ||
          !transport.receivedEnvironment ||
          state.client.isEmpty ||
          state.env.isEmpty) {
        debugPrint('[ClerkStartup] incomplete fresh client or environment');
        state.terminate();
        _initializationError = connectionMessage;
        return;
      }
      transport.starting = false;
      _sessionPersistor = persistor;
      _authState = state;
      _initializationError = null;

      await _backgroundErrorSub?.cancel();
      _backgroundErrorSub = state.errorStream.listen((error) {
        final sink = _activeErrorSink;
        if (sink != null) {
          sink(error);
        } else {
          debugPrint('[ClerkConfig] Clerk background error: ${error.code}');
        }
      });

      if (!kIsWeb) {
        final redirectUri = EnvConfig.oauthRedirectUri;
        if (redirectUri != null) {
          try {
            final initialUri = await AppLinks().getInitialLink().timeout(
              const Duration(seconds: 2),
            );
            if (initialUri != null &&
                initialUri.scheme == redirectUri.scheme &&
                initialUri.host == redirectUri.host) {
              await state
                  .parseDeepLink(initialUri)
                  .timeout(const Duration(seconds: 5));
            }
          } catch (_) {
            debugPrint('[ClerkConfig] Initial deep link check skipped.');
          }
        }
      }

      debugPrint('[ClerkConfig] Clerk initialized cleanly.');
    } catch (error) {
      debugPrint('[ClerkStartup] $stage failed (${error.runtimeType})');
      _authState?.terminate();
      _authState = null;
      _sessionPersistor = null;
      transport.terminate();
      _initializationError = connectionMessage;
      debugPrint('[ClerkConfig] $_initializationError');
    }
  }

  static Future<void> dispose() async {
    await _backgroundErrorSub?.cancel();
    _backgroundErrorSub = null;
    _activeErrorSink = null;
    _inFlightTokenFetch = null;
    _tokenOwner = null;
    _lastTokenHasAuthenticatedRole = null;
    _sessionPersistor = null;
    _authState?.terminate();
    _authState = null;
  }
}
