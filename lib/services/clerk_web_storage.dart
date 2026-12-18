import 'dart:convert';
import 'dart:io' show File;

import 'package:clerk_auth/clerk_auth.dart' as clerk;
// The pinned SDK accepts this interface but does not export it.
// ignore: implementation_imports
import 'package:clerk_flutter/src/utils/clerk_file_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uses browser storage for the same values Clerk stores on disk on mobile.
class ClerkWebPersistor implements clerk.Persistor {
  ClerkWebPersistor(String publishableKey)
    : _prefix = 'clerk.web.$publishableKey.';

  final String _prefix;
  final _preferences = SharedPreferencesAsync();

  @override
  Future<void> initialize() async {}

  @override
  Future<T?> read<T>(String key) async {
    final stored = await _preferences.getString('$_prefix$key');
    if (stored == null) return null;
    try {
      return jsonDecode(stored) as T?;
    } on FormatException {
      await delete(key);
      return null;
    }
  }

  @override
  Future<void> write<T>(String key, T value) =>
      _preferences.setString('$_prefix$key', jsonEncode(value));

  @override
  Future<void> delete(String key) => _preferences.remove('$_prefix$key');

  @override
  void terminate() {}
}

/// Clerk's file cache returns native File objects, so web skips disk caching.
class ClerkWebFileCache extends ClerkFileCache {
  @override
  Stream<File> stream(
    Uri uri, {
    Duration ttl = ClerkFileCache.defaultTTL,
    Map<String, String>? headers,
  }) => const Stream<File>.empty();
}
