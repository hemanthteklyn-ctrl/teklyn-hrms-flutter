import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/workspace.dart';
import '../services/device_permission_service.dart';
import '../services/local_prefs_service.dart';
import '../services/workspace_service.dart';
import 'login_controller.dart';

enum WorkspaceAccess { waiting, checking, allowed, denied, unavailable }

class FirstRunController extends ChangeNotifier {
  FirstRunController(
    this._prefs,
    this._workspaces,
    this._login, [
    this._permissions = const DevicePermissionService(),
  ]) {
    _login.addListener(_onAuthChanged);
  }

  static const splashDuration = Duration.zero;

  final LocalPrefsService _prefs;
  final WorkspaceService _workspaces;
  final LoginController _login;
  final DevicePermissionService _permissions;

  bool _ready = false;
  bool _startupFailed = false;
  bool _disposed = false;
  bool _saving = false;
  bool _saveFailed = false;
  String? _language;
  bool _completedOnboarding = false;
  String? _workspaceId;
  String? _workspaceName;
  bool _deviceSetupComplete = false;
  bool _deviceSetupReviewed = false;
  ({String workspaceId, String userId})? _membershipTarget;
  int _membershipAttempt = 0;
  WorkspaceAccess _access = WorkspaceAccess.waiting;
  WorkspaceMembership? _membership;

  bool get ready => _ready;
  bool get startupFailed => _startupFailed;
  bool get saving => _saving;
  bool get saveFailed => _saveFailed;
  String? get language => _language;
  bool get completedOnboarding => _completedOnboarding;
  String? get workspaceId => _workspaceId;
  String? get workspaceName => _workspaceName;
  bool get deviceSetupComplete => _deviceSetupComplete;
  bool get canReviewJourney => _deviceSetupReviewed && _membership != null;
  WorkspaceAccess get access => _access;
  WorkspaceMembership? get membership => _membership;

  Future<void> initialize() async {
    _startupFailed = false;
    notifyListeners();
    try {
      final prefs = await _prefs.loadFirstRunPreferences().timeout(
        const Duration(seconds: 5),
      );
      await _login.initialize();
      if (_disposed) return;
      _language = prefs.language;
      _completedOnboarding = prefs.completedOnboarding;
      _workspaceId = prefs.workspaceId;
      _workspaceName = prefs.workspaceName;
      _ready = true;
      _onAuthChanged();
      if (_workspaceId case final String id when _workspaceName == null) {
        unawaited(_loadWorkspaceName(id));
      }
    } catch (_) {
      if (_disposed) return;
      _startupFailed = true;
    }
    notifyListeners();
  }

  Future<void> chooseLanguage(String language) => _save(() async {
    await _prefs.saveLanguage(language);
    _language = language;
  });

  Future<void> finishOnboarding() => _save(() async {
    await _prefs.completeOnboarding();
    _completedOnboarding = true;
  });

  Future<void> selectWorkspace(WorkspacePreview? workspace) => _save(() async {
    await _prefs.saveWorkspace(workspace?.id, name: workspace?.name);
    _workspaceId = workspace?.id;
    _workspaceName = workspace?.name;
  });

  Future<void> _loadWorkspaceName(String id) async {
    try {
      final workspace = await _workspaces.lookupSelection(id);
      if (_disposed || _workspaceId != id || _workspaceName != null) return;
      _workspaceName = workspace?.name;
      notifyListeners();
    } catch (_) {
      // The locally selected ID remains usable if a legacy preview is unavailable.
    }
  }

  Future<void> finishDeviceSetup() async {
    final target = _membershipTarget;
    final attempt = _membershipAttempt;
    if (target == null || _membership == null) return;
    await _save(() async {
      if (!await _requiredPermissionsGranted()) {
        throw StateError('Required device permissions are missing.');
      }
      if (_disposed || attempt != _membershipAttempt) return;
      await _prefs.completeDeviceSetup(target.workspaceId, target.userId);
      if (attempt == _membershipAttempt) {
        _deviceSetupComplete = true;
        _deviceSetupReviewed = true;
      }
    });
  }

  Future<bool> _requiredPermissionsGranted() async {
    if (!_permissions.isAndroid) return true;
    try {
      final statuses = await _permissions.readStatuses();
      return SetupPermission.values.every(
        (permission) => statuses[permission] == SetupPermissionStatus.allowed,
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> recheckDeviceSetup() async {
    if (!_permissions.isAndroid || !_deviceSetupComplete) return;
    final attempt = _membershipAttempt;
    final granted = await _requiredPermissionsGranted();
    if (!_disposed &&
        attempt == _membershipAttempt &&
        !granted &&
        _deviceSetupComplete) {
      _deviceSetupComplete = false;
      notifyListeners();
    }
  }

  Future<void> _save(Future<void> Function() update) async {
    if (_saving) return;
    _saving = true;
    _saveFailed = false;
    notifyListeners();
    try {
      await update();
    } catch (_) {
      _saveFailed = true;
    } finally {
      _saving = false;
      if (!_disposed) {
        _onAuthChanged();
        notifyListeners();
      }
    }
  }

  void _onAuthChanged() {
    final userId = _login.isSigningOut ? null : _login.authenticatedUser?.id;
    final id = _workspaceId;
    final target =
        _ready && _completedOnboarding && id != null && userId != null
        ? (workspaceId: id, userId: userId)
        : null;
    if (target == _membershipTarget) return;
    _membershipTarget = target;
    unawaited(verifyMembership());
  }

  Future<void> verifyMembership() async {
    final attempt = ++_membershipAttempt;
    final target = _membershipTarget;
    _membership = null;
    _deviceSetupComplete = false;
    _deviceSetupReviewed = false;
    _access = target == null
        ? WorkspaceAccess.waiting
        : WorkspaceAccess.checking;
    notifyListeners();
    if (target == null) return;
    try {
      final membership = await _workspaces
          .verifyMembership(
            workspaceId: target.workspaceId,
            clerkUserId: target.userId,
          )
          .timeout(const Duration(seconds: 12));
      if (_disposed || attempt != _membershipAttempt) return;
      if (membership?.workspaceId == target.workspaceId &&
          membership?.clerkUserId == target.userId) {
        // Recheck Android grants on each entry without repeating completed setup.
        final completed =
            await _prefs.completedDeviceSetup(
              target.workspaceId,
              target.userId,
            ) &&
            await _requiredPermissionsGranted();
        if (_disposed || attempt != _membershipAttempt) return;
        _membership = membership;
        _deviceSetupComplete = completed;
        _deviceSetupReviewed = completed;
        _access = WorkspaceAccess.allowed;
      } else {
        _access = WorkspaceAccess.denied;
      }
    } catch (_) {
      if (_disposed || attempt != _membershipAttempt) return;
      _access = WorkspaceAccess.unavailable;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _login.removeListener(_onAuthChanged);
    super.dispose();
  }
}
