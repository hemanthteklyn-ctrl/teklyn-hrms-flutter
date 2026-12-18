import 'package:shared_preferences/shared_preferences.dart';

/// Persists non-sensitive preferences locally.
class LocalPrefsService {
  const LocalPrefsService();

  static const String _keyRememberMe = 'auth_remember_me';
  static const String _keyRememberedIdentifier = 'auth_remembered_identifier';

  Future<
    ({
      String? language,
      bool completedOnboarding,
      String? workspaceId,
      String? workspaceName,
    })
  >
  loadFirstRunPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final selection = prefs.getStringList('first_run_workspace_selection');
    return (
      language: prefs.getString('first_run_language'),
      completedOnboarding:
          prefs.getBool('first_run_onboarding_complete') ?? false,
      workspaceId: selection == null
          ? prefs.getString('first_run_workspace_id')
          : selection.firstOrNull,
      workspaceName: selection?.length == 2 ? selection!.last : null,
    );
  }

  Future<void> saveLanguage(String language) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('first_run_language', language)) {
      throw StateError('Could not save language.');
    }
  }

  Future<void> completeOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool('first_run_onboarding_complete', true)) {
      throw StateError('Could not save onboarding progress.');
    }
  }

  Future<void> saveWorkspace(String? id, {String? name}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList('first_run_workspace_selection', [
      ?id,
      ?name,
    ])) {
      throw StateError('Could not save workspace.');
    }
  }

  Future<bool> completedDeviceSetup(String workspaceId, String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('field_setup_complete:$workspaceId:$userId') ?? false;
  }

  Future<void> completeDeviceSetup(String workspaceId, String userId) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(
      'field_setup_complete:$workspaceId:$userId',
      true,
    )) {
      throw StateError('Could not save device setup.');
    }
  }

  Future<bool> loadSessionRetention() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('auth_retain_session') ?? true;
  }

  Future<void> saveSessionRetention(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool('auth_retain_session', enabled)) {
      throw StateError('Could not save your sign-in preference.');
    }
  }

  Future<({bool rememberMe, String identifier})> loadLoginPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final remember = prefs.getBool(_keyRememberMe) ?? false;
    final identifier = remember
        ? (prefs.getString(_keyRememberedIdentifier) ?? '')
        : '';
    return (rememberMe: remember, identifier: identifier);
  }

  Future<void> saveLoginPreferences({
    required bool rememberMe,
    required String identifier,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyRememberMe, rememberMe);
    if (rememberMe && identifier.trim().isNotEmpty) {
      await prefs.setString(_keyRememberedIdentifier, identifier.trim());
    } else {
      await prefs.remove(_keyRememberedIdentifier);
    }
  }
}
