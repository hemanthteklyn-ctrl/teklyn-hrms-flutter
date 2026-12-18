import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;

/// Applies the device's session retention choice to the pinned Clerk SDK.
/// Environment, browser transfer and session state stay available in process.
class ClerkSessionPersistor implements clerk.Persistor {
  ClerkSessionPersistor(this._disk, String publishableKey, this._retain)
    : _sessionKeys = {
        r'$client',
        '_clerkSession_Id_${publishableKey.hashCode}',
        '_clerkSession_Tokens_${publishableKey.hashCode}',
        '_clerkClient_Token_${publishableKey.hashCode}',
        '_clerkClient_Id_${publishableKey.hashCode}',
      };

  final clerk.Persistor _disk;
  final Set<String> _sessionKeys;
  final Map<String, Object?> _session = {};
  bool _retain;

  @override
  Future<void> initialize() async {
    await _disk.initialize();
    if (!_retain) await _clearRetainedSession();
  }

  Future<void> setRetention(bool retain) async {
    if (retain == _retain) return;
    _retain = retain;
    if (!retain) {
      for (final key in _sessionKeys) {
        if (!_session.containsKey(key)) {
          _session[key] = await _disk.read<Object>(key);
        }
      }
      await _clearRetainedSession();
    } else {
      for (final entry in _session.entries) {
        if (entry.value != null) await _disk.write(entry.key, entry.value);
      }
    }
  }

  Future<void> _clearRetainedSession() async {
    for (final key in _sessionKeys) {
      await _disk.delete(key);
    }
  }

  @override
  FutureOr<T?> read<T>(String key) => !_retain && _sessionKeys.contains(key)
      ? _session[key] as T?
      : _disk.read<T>(key);

  @override
  Future<void> write<T>(String key, T value) async {
    if (_sessionKeys.contains(key)) {
      _session[key] = value;
      if (!_retain) return;
    }
    await _disk.write(key, value);
  }

  @override
  FutureOr<void> delete(String key) {
    _session.remove(key);
    return _disk.delete(key);
  }

  @override
  void terminate() {
    _session.clear();
    _disk.terminate();
  }
}
