import 'dart:convert';

/// Compile-time environment configuration supplied via `--dart-define`
/// or `--dart-define-from-file=.env.json`.
/// Only client-safe publishable keys (`CLERK_PUBLISHABLE_KEY`,
/// `SUPABASE_PUBLISHABLE_KEY`) are permitted in the Flutter client.
abstract final class EnvConfig {
  static const String clerkPublishableKey = String.fromEnvironment(
    'CLERK_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  static const String oauthRedirectUrl = String.fromEnvironment(
    'OAUTH_REDIRECT_URL',
    defaultValue: 'attendencepoc://oauth-callback',
  );

  static const String hrSupportEmail = String.fromEnvironment(
    'HR_SUPPORT_EMAIL',
  );
  static const journeyTileUrl = String.fromEnvironment('JOURNEY_TILE_URL');
  static const journeyTileAttribution = String.fromEnvironment(
    'JOURNEY_TILE_ATTRIBUTION',
  );

  static bool get isClerkConfigured =>
      isValidClerkPublishableKey(clerkPublishableKey);

  static bool get isSupabaseConfigured =>
      validateSupabaseConfig(supabaseUrl, supabasePublishableKey) == null;

  static Uri? get oauthRedirectUri {
    final trimmed = oauthRedirectUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.isEmpty) return null;
    return uri;
  }

  static bool isPlaceholderValue(String rawValue) {
    final upper = rawValue.trim().toUpperCase();
    return upper.contains('YOUR_CLERK_PUBLISHABLE_KEY') ||
        upper.contains('YOUR_SUPABASE_URL') ||
        upper.contains('YOUR_SUPABASE_PUBLISHABLE_KEY') ||
        upper.contains('YOUR_PUBLISHABLE_KEY') ||
        upper.contains('YOUR-PUBLISHABLE-KEY') ||
        upper.contains('YOUR_ANON_KEY') ||
        upper.contains('YOUR_PROJECT_REF');
  }

  /// Rejects Clerk secret keys (`sk_test_...`, `sk_live_...`) and Supabase
  /// secret/service-role keys (`sb_secret_...` or JWT with `role: service_role`)
  /// so secret keys can never be initialized in client builds.
  static bool isSecretKey(String rawKey) {
    final trimmed = rawKey.trim();
    final key = trimmed.toLowerCase();
    if (key.isEmpty) return false;
    if (key.startsWith('sk_test_') ||
        key.startsWith('sk_live_') ||
        key.startsWith('sk_') ||
        key.startsWith('sb_secret_')) {
      return true;
    }

    final jwtRole = _extractJwtRole(trimmed);
    return jwtRole == 'service_role' || jwtRole == 'supabase_admin';
  }

  static String? _extractJwtRole(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final decoded = utf8.decode(base64.decode(base64.normalize(parts[1])));
      final payload = jsonDecode(decoded);
      if (payload is Map<String, dynamic>) {
        final role = payload['role'];
        return role is String ? role.toLowerCase() : null;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Validates that [rawKey] matches Clerk's client-safe publishable key format
  /// (`pk_test_...` or `pk_live_...` with a base64-encoded Frontend API host).
  static bool isValidClerkPublishableKey(String rawKey) {
    final key = rawKey.trim();
    if (key.isEmpty || isPlaceholderValue(key) || isSecretKey(key)) {
      return false;
    }
    if (!key.startsWith('pk_test_') && !key.startsWith('pk_live_')) {
      return false;
    }

    final domainStart = key.lastIndexOf('_') + 1;
    if (domainStart <= 0 || domainStart >= key.length) {
      return false;
    }

    final encodedDomain = key.substring(domainStart);
    try {
      final decoded = utf8.decode(
        base64.decode(base64.normalize(encodedDomain)),
      );
      final host = decoded.split('\$').first.trim();
      return host.contains('.') && !host.contains(' ');
    } catch (_) {
      return false;
    }
  }

  static String? validateClerkPublishableKey(String rawKey) {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty || isPlaceholderValue(trimmed)) {
      return 'CLERK_PUBLISHABLE_KEY is not configured. Run with '
          '--dart-define-from-file=.env.json or provide '
          '--dart-define=CLERK_PUBLISHABLE_KEY=pk_test_....';
    }
    if (isSecretKey(trimmed)) {
      return 'Security violation: Clerk Secret Keys must never be used in the '
          'Flutter client. Provide CLERK_PUBLISHABLE_KEY (pk_test_... or pk_live_...) only.';
    }
    if (!isValidClerkPublishableKey(trimmed)) {
      return 'Invalid CLERK_PUBLISHABLE_KEY format. Expected a Clerk '
          'publishable key starting with pk_test_ or pk_live_.';
    }
    return null;
  }

  static bool isValidSupabaseUrl(String rawUrl) =>
      validateSupabaseUrl(rawUrl) == null;

  static String? validateSupabaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || isPlaceholderValue(trimmed)) {
      return 'SUPABASE_URL is not configured. Run with '
          '--dart-define-from-file=.env.json or provide '
          '--dart-define=SUPABASE_URL=https://<project-ref>.supabase.co.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'Invalid SUPABASE_URL format. Expected https://<project-ref>.supabase.co.';
    }
    final isLocalHttp =
        uri.scheme == 'http' &&
        (uri.host == 'localhost' ||
            uri.host == '127.0.0.1' ||
            uri.host == '10.0.2.2');
    if (uri.scheme != 'https' && !isLocalHttp) {
      return 'SUPABASE_URL must use HTTPS (except localhost / 10.0.2.2 for local development).';
    }
    return null;
  }

  static bool isValidSupabasePublishableKey(String rawKey) =>
      validateSupabasePublishableKey(rawKey) == null;

  static String? validateSupabasePublishableKey(String rawKey) {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty || isPlaceholderValue(trimmed)) {
      return 'SUPABASE_PUBLISHABLE_KEY is not configured. Run with '
          '--dart-define-from-file=.env.json or provide '
          '--dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_....';
    }
    if (isSecretKey(trimmed)) {
      return 'Security violation: Supabase Secret or service_role keys must '
          'never be used in the Flutter client. Provide SUPABASE_PUBLISHABLE_KEY only.';
    }
    final isPublishable = trimmed.startsWith('sb_publishable_');
    final isAnonJwt =
        trimmed.startsWith('eyJ') && _extractJwtRole(trimmed) == 'anon';
    if (!isPublishable && !isAnonJwt) {
      return 'Invalid SUPABASE_PUBLISHABLE_KEY format. Expected a Supabase '
          'publishable key (sb_publishable_...) or anon key.';
    }
    return null;
  }

  static String? validateSupabaseConfig(
    String rawUrl,
    String rawPublishableKey,
  ) {
    return validateSupabaseUrl(rawUrl) ??
        validateSupabasePublishableKey(rawPublishableKey);
  }
}
