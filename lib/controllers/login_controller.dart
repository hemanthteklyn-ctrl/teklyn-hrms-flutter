import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/material.dart';

import '../models/auth_user.dart';
import '../services/auth_service.dart';
import '../services/local_prefs_service.dart';
import '../services/profile_sync_service.dart';
import '../utils/auth_error_mapper.dart';

enum LoginMode { password, emailOtp }

/// State controller for [LoginPage] and global Clerk auth session synchronization.
class LoginController extends ChangeNotifier {
  LoginController({
    AuthService? authService,
    LocalPrefsService? prefsService,
    ProfileSyncService? profileSyncService,
  }) : _authService = authService ?? AuthService(),
       _prefsService = prefsService ?? const LocalPrefsService(),
       _profileSyncService = profileSyncService ?? ProfileSyncService();

  static const int _otpCooldownSeconds = 60;

  final AuthService _authService;
  final LocalPrefsService _prefsService;
  final ProfileSyncService _profileSyncService;

  Listenable? _authListenable;
  Future<void>? _initFuture;
  bool _syncingAuth = false;
  bool _disposed = false;

  bool _isSyncingProfile = false;
  UserProfileRecord? _syncedProfile;
  String? _profileSyncError;
  Future<bool>? _inFlightProfileSync;
  String? _inFlightSyncUserId;
  String? _syncedUserIdForSession;
  String? _lastAutoSyncFailedUserId;
  bool _deferAuthNavigation = false;

  LoginMode _mode = LoginMode.password;
  bool _isSubmitting = false;
  bool _isGoogleLoading = false;
  bool _waitingForSocialCallback = false;
  bool _incorrectPassword = false;
  bool _codeExpired = false;
  bool _accountLocked = false;
  String? _lockoutMessage;
  DateTime? _lockoutUntil;
  Timer? _lockoutTimer;
  DateTime? _otpResendAt;
  bool _isSendingOtp = false;
  bool _isSigningOut = false;

  bool _emailOtpSent = false;
  String _otpTargetEmail = '';
  int _emailOtpCooldownSeconds = 0;
  Timer? _otpCooldownTimer;

  bool _needsSecondFactor = false;
  clerk.Strategy? _secondFactorStrategy;
  bool _secondFactorPrepared = false;

  bool _obscurePassword = true;
  bool _rememberMe = false;
  String _rememberedIdentifier = '';
  String? _errorMessage;
  String? _infoMessage;
  AuthUser? _authenticatedUser;

  LoginMode get mode => _mode;
  bool get isSubmitting => _isSubmitting;
  bool get isGoogleLoading => _isGoogleLoading;
  bool get isSendingOtp => _isSendingOtp;
  bool get isSigningOut => _isSigningOut;
  bool get isBusy =>
      _isSubmitting || _isGoogleLoading || _isSendingOtp || _isSigningOut;

  bool get emailOtpSent => _emailOtpSent;
  String get otpTargetEmail => _otpTargetEmail;
  int get emailOtpCooldownSeconds => _emailOtpCooldownSeconds;

  bool get needsSecondFactor => _needsSecondFactor;
  clerk.Strategy? get secondFactorStrategy => _secondFactorStrategy;
  bool get secondFactorPrepared => _secondFactorPrepared;

  bool get obscurePassword => _obscurePassword;
  bool get rememberMe => _rememberMe;
  String get rememberedIdentifier => _rememberedIdentifier;
  String? get errorMessage => _errorMessage;
  String? get infoMessage => _infoMessage;
  String? get configurationError => _authService.configurationError;
  bool get isBackendReady => _authService.isBackendReady;
  bool get isPasswordSignInSupported => _authService.isPasswordSignInSupported;
  bool get isEmailOtpSignInSupported => _authService.isEmailOtpSignInSupported;
  bool get isGoogleSignInSupported => _authService.isGoogleSignInSupported;

  AuthUser? get authenticatedUser => _authenticatedUser;
  bool get isAuthenticated => _authenticatedUser != null;
  bool get isAppleSignInSupported => _authService.isAppleSignInSupported;
  bool get incorrectPassword => _incorrectPassword;
  bool get codeExpired => _codeExpired;
  bool get accountLocked => _accountLocked;
  String? get lockoutMessage => _lockoutMessage;
  int? get lockoutSeconds {
    final until = _lockoutUntil;
    if (until == null) return null;
    final remaining = until.difference(DateTime.now()).inMilliseconds;
    return remaining <= 0 ? 0 : (remaining / 1000).ceil();
  }

  bool get isSyncingProfile => _isSyncingProfile;
  UserProfileRecord? get syncedProfile => _syncedProfile;
  String? get profileSyncError => _profileSyncError;
  bool get isSupabaseConfigured => _profileSyncService.isConfigured;
  String? get supabaseConfigError => _profileSyncService.configurationError;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() {
    return _initFuture ??= _performInitialize().catchError((
      Object error,
      StackTrace stack,
    ) {
      _initFuture = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _performInitialize() async {
    final prefs = await _prefsService.loadLoginPreferences().timeout(
      const Duration(seconds: 5),
    );
    _rememberMe = await _prefsService.loadSessionRetention().timeout(
      const Duration(seconds: 5),
    );
    _rememberedIdentifier = prefs.identifier;
    _authenticatedUser = _authService.currentUser;

    final listenable = _authService.authListenable;
    if (listenable != null) {
      _authListenable = listenable;
      listenable.addListener(_onClerkAuthChanged);
    }

    final restoredUser = _authenticatedUser;
    if (restoredUser != null && !_deferAuthNavigation) {
      unawaited(_syncProfileForLogin(restoredUser, fromAutoSync: true));
    }

    _safeNotify();
  }

  Future<void> _onClerkAuthChanged() async {
    if (_syncingAuth || _disposed) return;
    _syncingAuth = true;
    try {
      final transferredUser = await _authService
          .completePendingOAuthTransferIfNeeded();
      final nextUser = transferredUser ?? _authService.currentUser;
      final prevId = _authenticatedUser?.id;
      final challenge =
          nextUser == null && _waitingForSocialCallback && !_isGoogleLoading
          ? _authService.pendingSecondFactor
          : null;
      if (challenge != null) {
        _waitingForSocialCallback = false;
        await _enterSecondFactorFlow(challenge.secondFactorStrategies);
        _safeNotify();
        return;
      }

      if (_deferAuthNavigation && nextUser != null) {
        _isGoogleLoading = false;
        _resetTransientFlows();
        _safeNotify();
        return;
      }

      if (nextUser?.id != prevId ||
          (nextUser != null && _authenticatedUser == null)) {
        _authenticatedUser = nextUser;
        if (nextUser != null) {
          _isGoogleLoading = false;
          _resetTransientFlows();
          _errorMessage = null;
          unawaited(_syncProfileForLogin(nextUser, fromAutoSync: true));
        }
        _safeNotify();
      } else if (nextUser == null && prevId != null) {
        _authenticatedUser = null;
        _clearProfileSyncState();
        _safeNotify();
      } else if (nextUser != null &&
          _syncedUserIdForSession != nextUser.id &&
          _lastAutoSyncFailedUserId != nextUser.id) {
        unawaited(_syncProfileForLogin(nextUser, fromAutoSync: true));
      }
    } catch (error) {
      _isGoogleLoading = false;
      _errorMessage = AuthErrorMapper.map(error);
      _safeNotify();
    } finally {
      _syncingAuth = false;
    }
  }

  void setMode(LoginMode nextMode) {
    if (_mode == nextMode || isBusy) return;
    _mode = nextMode;
    _resetTransientFlows();
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();
  }

  void toggleObscurePassword() {
    _obscurePassword = !_obscurePassword;
    _safeNotify();
  }

  void setRememberMe(bool value) {
    _rememberMe = value;
    _safeNotify();
  }

  void clearMessages() {
    if (_errorMessage != null || _infoMessage != null || _incorrectPassword) {
      _incorrectPassword = false;
      _errorMessage = null;
      _infoMessage = null;
      _safeNotify();
    }
  }

  void dismissLockout() {
    _accountLocked = false;
    _lockoutTimer?.cancel();
    _lockoutUntil = null;
    _lockoutMessage = null;
    clearMessages();
    _safeNotify();
  }

  void _captureSignInError(Object error) {
    _errorMessage = AuthErrorMapper.map(error);
    _incorrectPassword = AuthErrorMapper.isIncorrectPassword(error);
    if (AuthErrorMapper.isCodeExpired(error)) _codeExpired = true;
    final lockout = AuthErrorMapper.accountLockout(error);
    if (lockout == null) return;
    _accountLocked = true;
    _lockoutMessage = lockout.message;
    final retryAfter = lockout.retryAfter;
    _lockoutUntil = retryAfter == null ? null : DateTime.now().add(retryAfter);
    _lockoutTimer?.cancel();
    if (_lockoutUntil != null) {
      _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (lockoutSeconds == 0) timer.cancel();
        _safeNotify();
      });
    }
  }

  Future<void> _prepareSession() async {
    await _prefsService.saveSessionRetention(_rememberMe);
    await _authService.setSessionRetention(_rememberMe);
  }

  Future<void> beginRecoveryReset() async {
    _deferAuthNavigation = true;
    await _authService.setSessionRetention(false);
  }

  Future<void> endRecoveryReset() async {
    if (_authService.isSignedIn) await _authService.signOut();
    _deferAuthNavigation = false;
  }

  /// Defers automatic router transition when RegistrationPage verifies OTP and
  /// must complete Supabase profile creation before entering Attendance Home.
  void setDeferAuthNavigation(bool defer) {
    _deferAuthNavigation = defer;
  }

  Future<bool> syncAuthenticatedUser(
    AuthUser user, {
    bool deferNavigationOnFailure = false,
  }) async {
    _lastAutoSyncFailedUserId = null;
    if (!deferNavigationOnFailure) {
      _deferAuthNavigation = false;
      _authenticatedUser = user;
      _resetTransientFlows();
      _errorMessage = null;
      _safeNotify();
      return _syncProfileForLogin(user, force: true);
    }

    final ok = await _syncProfileForLogin(user, force: true);
    if (!ok) {
      _deferAuthNavigation = true;
      _authenticatedUser = null;
      _safeNotify();
      return false;
    }

    _deferAuthNavigation = false;
    _authenticatedUser = user;
    _resetTransientFlows();
    _errorMessage = null;
    _safeNotify();
    return true;
  }

  Future<bool> syncProfileNow() async {
    final user = _authenticatedUser;
    if (user == null || _disposed) return false;
    _lastAutoSyncFailedUserId = null;
    return _syncProfileForLogin(user, force: true);
  }

  void editOtpEmail() {
    if (isBusy) return;
    _emailOtpSent = false;
    _codeExpired = false;
    _otpCooldownTimer?.cancel();
    _emailOtpCooldownSeconds = 0;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();
  }

  void cancelSecondFactor() {
    if (isBusy) return;
    _needsSecondFactor = false;
    _secondFactorStrategy = null;
    _secondFactorPrepared = false;
    _codeExpired = false;
    _otpCooldownTimer?.cancel();
    _emailOtpCooldownSeconds = 0;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();
  }

  Future<bool> login({
    required String identifier,
    required String password,
  }) async {
    if (isBusy) return false;

    _isSubmitting = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      _incorrectPassword = false;
      await _prepareSession();
      final result = await _authService.signInWithPassword(
        identifier: identifier,
        password: password,
      );

      await _prefsService.saveLoginPreferences(
        rememberMe: _rememberMe,
        identifier: identifier,
      );

      if (result.needsSecondFactor) {
        _otpTargetEmail = identifier;
        await _enterSecondFactorFlow(result.secondFactorStrategies);
        return false;
      }

      final user = result.user;
      _authenticatedUser = user;
      _resetTransientFlows();
      if (user != null) {
        _lastAutoSyncFailedUserId = null;
        await _syncProfileForLogin(user, force: true);
      }
      _infoMessage = 'Signed in successfully.';
      return true;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isSubmitting = false;
      _safeNotify();
    }
  }

  Future<bool> sendEmailOtp({required String email}) async {
    if (isBusy) return false;

    final normalized = email.trim().toLowerCase();
    _isSendingOtp = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      await _prepareSession();
      await _authService.sendEmailOtpForSignIn(email: normalized);
      await _prefsService.saveLoginPreferences(
        rememberMe: _rememberMe,
        identifier: normalized,
      );

      _emailOtpSent = true;
      _otpTargetEmail = normalized;
      _startOtpCooldown();
      _infoMessage = 'A 6-digit sign-in OTP has been sent to $normalized.';
      return true;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isSendingOtp = false;
      _safeNotify();
    }
  }

  Future<bool> resendEmailOtp() async {
    if (isBusy || !_emailOtpSent || _emailOtpCooldownSeconds > 0) return false;

    _isSendingOtp = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      await _authService.resendEmailOtpForSignIn();
      _codeExpired = false;
      _startOtpCooldown();
      _infoMessage = 'A fresh 6-digit OTP has been sent to $_otpTargetEmail.';
      return true;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isSendingOtp = false;
      _safeNotify();
    }
  }

  Future<bool> verifyEmailOtp({required String otp}) async {
    if (isBusy || _codeExpired) return false;

    _isSubmitting = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      final result = await _authService.verifyEmailOtpForSignIn(code: otp);
      if (result.needsSecondFactor) {
        await _enterSecondFactorFlow(result.secondFactorStrategies);
        return false;
      }

      final user = result.user;
      _authenticatedUser = user;
      _resetTransientFlows();
      if (user != null) {
        _lastAutoSyncFailedUserId = null;
        await _syncProfileForLogin(user, force: true);
      }
      _infoMessage = 'Email OTP verified. Signed in successfully.';
      return true;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isSubmitting = false;
      _safeNotify();
    }
  }

  Future<bool> verifySecondFactor({required String code}) async {
    final strategy = _secondFactorStrategy;
    if (isBusy || strategy == null || _codeExpired) return false;

    _isSubmitting = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      final result = await _authService.verifySecondFactor(
        strategy: strategy,
        code: code,
      );
      if (result.needsSecondFactor || result.user == null) {
        throw const AuthAppException(
          'Verification has not completed. Try again.',
        );
      }
      final user = result.user;
      _authenticatedUser = user;
      _resetTransientFlows();
      if (user != null) {
        _lastAutoSyncFailedUserId = null;
        await _syncProfileForLogin(user, force: true);
      }
      _infoMessage = 'Verification complete. Signed in successfully.';
      return true;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isSubmitting = false;
      _safeNotify();
    }
  }

  Future<bool> resendSecondFactor() async {
    final strategy = _secondFactorStrategy;
    if (isBusy || strategy == null || _emailOtpCooldownSeconds > 0) {
      return false;
    }

    _isSendingOtp = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      if (_secondFactorPrepared) {
        await _authService.resendSecondFactor(strategy: strategy);
      } else {
        await _authService.prepareSecondFactor(strategy: strategy);
        _secondFactorPrepared = true;
      }
      _codeExpired = false;
      _startOtpCooldown();
      _infoMessage = 'A fresh verification code has been sent.';
      return true;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isSendingOtp = false;
      _safeNotify();
    }
  }

  Future<bool> continueWithGoogle(BuildContext context) =>
      _continueWithProvider(context, _authService.signInWithGoogle);

  Future<bool> continueWithApple(BuildContext context) =>
      _continueWithProvider(context, _authService.signInWithApple);

  Future<bool> _continueWithProvider(
    BuildContext context,
    Future<AuthLoginResult> Function(BuildContext) signIn,
  ) async {
    if (isBusy) return false;

    _isGoogleLoading = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      await _prepareSession();
      if (!context.mounted) return false;
      final result = await signIn(context);
      if (result.needsSecondFactor) {
        await _enterSecondFactorFlow(result.secondFactorStrategies);
        return false;
      }
      if (result.user != null) {
        final user = result.user!;
        _authenticatedUser = user;
        _resetTransientFlows();
        _lastAutoSyncFailedUserId = null;
        await _syncProfileForLogin(user, force: true);
        _infoMessage = 'Signed in successfully.';
        return true;
      }
      if (result.oauthRedirectInitiated) {
        _waitingForSocialCallback = true;
        _infoMessage =
            'Complete sign-in in your browser to return to Teklyn HR.';
        return true;
      }
      return false;
    } catch (error) {
      _captureSignInError(error);
      return false;
    } finally {
      _isGoogleLoading = false;
      _safeNotify();
    }
  }

  Future<void> signOut() async {
    if (isBusy) return;

    _isSigningOut = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      await _authService.signOut();
      _authenticatedUser = null;
      _clearProfileSyncState();
      _resetTransientFlows();
      _infoMessage = 'Signed out cleanly.';
    } catch (error) {
      _errorMessage = AuthErrorMapper.map(error);
    } finally {
      _isSigningOut = false;
      _safeNotify();
    }
  }

  Future<void> _enterSecondFactorFlow(List<clerk.Strategy> strategies) async {
    final allowedStrategies = strategies
        .where((s) => s != clerk.Strategy.phoneCode)
        .toList(growable: false);
    if (allowedStrategies.isEmpty) {
      throw const AuthAppException(
        'SMS verification is disabled. Enable Email Code or Authenticator App in your Clerk Dashboard.',
      );
    }

    final preferred = allowedStrategies.firstWhere(
      (s) =>
          s == clerk.Strategy.emailCode ||
          s == clerk.Strategy.totp ||
          s == clerk.Strategy.backupCode,
      orElse: () => allowedStrategies.first,
    );

    _needsSecondFactor = true;
    _secondFactorStrategy = preferred;
    _secondFactorPrepared = false;

    if (preferred.requiresPreparation) {
      await _authService.prepareSecondFactor(strategy: preferred);
      _secondFactorPrepared = true;
      _startOtpCooldown();
      _infoMessage =
          'Enter the 6-digit verification code sent for two-step verification.';
    } else {
      _infoMessage = 'Enter the verification code from your authenticator app.';
    }
  }

  void _clearProfileSyncState() {
    _syncedProfile = null;
    _profileSyncError = null;
    _syncedUserIdForSession = null;
    _lastAutoSyncFailedUserId = null;
    _deferAuthNavigation = false;
  }

  Future<bool> _syncProfileForLogin(
    AuthUser user, {
    bool force = false,
    bool fromAutoSync = false,
  }) {
    if (_disposed) return Future<bool>.value(false);

    if (_inFlightProfileSync != null && _inFlightSyncUserId == user.id) {
      return _inFlightProfileSync!;
    }

    if (!force && _syncedUserIdForSession == user.id) {
      return Future<bool>.value(true);
    }

    if (fromAutoSync && _lastAutoSyncFailedUserId == user.id) {
      return Future<bool>.value(false);
    }

    final future = _executeProfileSync(user, fromAutoSync: fromAutoSync);
    _inFlightSyncUserId = user.id;
    _inFlightProfileSync = future;
    return future;
  }

  Future<bool> _executeProfileSync(
    AuthUser user, {
    bool fromAutoSync = false,
  }) async {
    _isSyncingProfile = true;
    _profileSyncError = null;
    _safeNotify();

    try {
      // Wait for SupabaseClerkInitializer to finish initializing Supabase
      // before checking ProfileSyncService readiness.
      await _profileSyncService.ensureReady();

      if (!_profileSyncService.isConfigured) {
        final configError = _profileSyncService.configurationError;
        if (configError != null) {
          _profileSyncError = configError;
          if (fromAutoSync) {
            _lastAutoSyncFailedUserId = user.id;
          }
          return false;
        }
      }

      final record = await _profileSyncService.syncProfileOnLogin(user);
      if (_disposed) return false;
      _syncedProfile = record;
      _profileSyncError = null;
      _syncedUserIdForSession = user.id;
      _lastAutoSyncFailedUserId = null;
      return true;
    } catch (error) {
      if (_disposed) return false;
      // Never mark user as synchronized when synchronization fails so retries
      // can execute cleanly.
      _profileSyncError = AuthErrorMapper.map(error);
      if (fromAutoSync) {
        _lastAutoSyncFailedUserId = user.id;
      }
      return false;
    } finally {
      _isSyncingProfile = false;
      _inFlightProfileSync = null;
      _inFlightSyncUserId = null;
      _safeNotify();
    }
  }

  void _resetTransientFlows() {
    _emailOtpSent = false;
    _otpTargetEmail = '';
    _waitingForSocialCallback = false;
    _codeExpired = false;
    _incorrectPassword = false;
    _otpCooldownTimer?.cancel();
    _emailOtpCooldownSeconds = 0;
    _needsSecondFactor = false;
    _secondFactorStrategy = null;
    _secondFactorPrepared = false;
  }

  void _startOtpCooldown() {
    _otpCooldownTimer?.cancel();
    _emailOtpCooldownSeconds = _otpCooldownSeconds;
    _otpResendAt = DateTime.now().add(
      const Duration(seconds: _otpCooldownSeconds),
    );
    _otpCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // The timer may pause while the user checks their inbox.
      final next = _otpResendAt!.difference(DateTime.now()).inMilliseconds;
      _emailOtpCooldownSeconds = ((_emailOtpCooldownSeconds - 1).clamp(
        0,
        (next / 1000).ceil().clamp(0, _otpCooldownSeconds),
      )).toInt();
      if (_emailOtpCooldownSeconds == 0) timer.cancel();
      _safeNotify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _otpCooldownTimer?.cancel();
    _lockoutTimer?.cancel();
    _authListenable?.removeListener(_onClerkAuthChanged);
    super.dispose();
  }
}
