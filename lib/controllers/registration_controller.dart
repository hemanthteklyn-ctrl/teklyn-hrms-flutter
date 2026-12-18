import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_user.dart';
import '../services/registration_service.dart';
import '../utils/auth_error_mapper.dart';

/// State controller for Clerk Sign Up & 6-digit Email OTP Verification.
class RegistrationController extends ChangeNotifier {
  RegistrationController({RegistrationService? registrationService})
    : _registrationService = registrationService ?? RegistrationService();

  static const int _otpCooldownSeconds = 60;

  final RegistrationService _registrationService;

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _legalAccepted = false;

  bool _isSubmitting = false;
  bool _isSendingEmailOtp = false;
  bool _isVerifyingEmailOtp = false;
  bool _isSyncingProfile = false;
  bool _emailOtpSent = false;
  bool _emailVerified = false;
  bool _needsProfileSyncRetry = false;
  String? _pendingEmail;
  int _emailResendSeconds = 0;
  Timer? _emailCooldownTimer;

  String? _errorMessage;
  String? _infoMessage;
  AuthUser? _signedInUser;
  bool _disposed = false;

  ClerkSignUpRequirements get requirements =>
      _registrationService.getSignUpRequirements();

  bool get obscurePassword => _obscurePassword;
  bool get obscureConfirmPassword => _obscureConfirmPassword;
  bool get legalAccepted => _legalAccepted;

  bool get isSubmitting => _isSubmitting;
  bool get isSendingEmailOtp => _isSendingEmailOtp;
  bool get isVerifyingEmailOtp => _isVerifyingEmailOtp;
  bool get isSyncingProfile => _isSyncingProfile;
  bool get emailOtpSent => _emailOtpSent;
  bool get emailVerified => _emailVerified;
  bool get needsProfileSyncRetry => _needsProfileSyncRetry;
  String? get pendingEmail => _pendingEmail;
  int get emailResendSeconds => _emailResendSeconds;

  bool get isAwaitingVerification => _emailOtpSent;
  bool get isBusy =>
      _isSubmitting ||
      _isSendingEmailOtp ||
      _isVerifyingEmailOtp ||
      _isSyncingProfile;

  String? get errorMessage => _errorMessage;
  String? get infoMessage => _infoMessage;
  AuthUser? get signedInUser => _signedInUser;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void clearMessages() {
    if (_errorMessage != null || _infoMessage != null) {
      _errorMessage = null;
      _infoMessage = null;
      _safeNotify();
    }
  }

  void toggleObscurePassword() {
    _obscurePassword = !_obscurePassword;
    _safeNotify();
  }

  void toggleObscureConfirmPassword() {
    _obscureConfirmPassword = !_obscureConfirmPassword;
    _safeNotify();
  }

  void setLegalAccepted(bool accepted) {
    _legalAccepted = accepted;
    _safeNotify();
  }

  void editSignUpDetails() {
    if (isBusy) return;
    _emailOtpSent = false;
    _emailVerified = false;
    _needsProfileSyncRetry = false;
    _signedInUser = null;
    _emailCooldownTimer?.cancel();
    _emailResendSeconds = 0;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();
  }

  Future<bool> completeProfileSync(
    Future<bool> Function(AuthUser user) syncAction, {
    String? Function()? readError,
  }) async {
    final user = _signedInUser;
    if (user == null || _isSyncingProfile) return false;

    _isSyncingProfile = true;
    _errorMessage = null;
    _infoMessage = 'Saving employee profile to Supabase...';
    _safeNotify();

    try {
      final synced = await syncAction(user);
      if (_disposed) return false;
      if (synced) {
        _needsProfileSyncRetry = false;
        _errorMessage = null;
        _infoMessage = 'Account verified and profile saved.';
        return true;
      }

      _needsProfileSyncRetry = true;
      _errorMessage =
          readError?.call() ??
          'Failed to save employee profile in Supabase. Please retry.';
      _infoMessage = 'Clerk verification succeeded. Retry profile synchronization without creating a new account.';
      return false;
    } catch (error) {
      if (_disposed) return false;
      _needsProfileSyncRetry = true;
      _errorMessage = AuthErrorMapper.map(error);
      _infoMessage = 'Clerk verification succeeded. Retry profile synchronization without creating a new account.';
      return false;
    } finally {
      _isSyncingProfile = false;
      _safeNotify();
    }
  }

  Future<bool> submitSignUp({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? username,
    String? employeeId,
  }) async {
    if (isBusy) return false;

    final reqs = requirements;
    if (reqs.legalConsentEnabled && !_legalAccepted) {
      _errorMessage =
          'Please accept the Terms of Service and Privacy Policy to continue.';
      _safeNotify();
      return false;
    }

    final normalizedEmail = email.trim().toLowerCase();
    _isSubmitting = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      final result = await _registrationService.startSignUp(
        email: normalizedEmail,
        password: password,
        firstName: firstName,
        lastName: lastName,
        username: username,
        employeeId: employeeId,
        legalAccepted: _legalAccepted,
      );

      if (result.isComplete && result.user != null) {
        _signedInUser = result.user;
        _emailVerified = true;
        _infoMessage = 'Account created successfully.';
        return true;
      }

      if (result.needsEmailOtp) {
        _pendingEmail = normalizedEmail;
        _emailOtpSent = true;
        _emailVerified = false;
        _startEmailCooldown();
        _infoMessage =
            'A 6-digit verification OTP has been sent to $normalizedEmail.';
        return true;
      }

      return false;
    } catch (error) {
      _errorMessage = AuthErrorMapper.map(error);
      return false;
    } finally {
      _isSubmitting = false;
      _safeNotify();
    }
  }

  Future<bool> resendEmailOtp() async {
    if (isBusy || _emailResendSeconds > 0) return false;

    _isSendingEmailOtp = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      await _registrationService.resendEmailOtp();
      _startEmailCooldown();
      _infoMessage =
          'A fresh 6-digit verification OTP has been sent to ${_pendingEmail ?? 'your email'}.';
      return true;
    } catch (error) {
      _errorMessage = AuthErrorMapper.map(error);
      return false;
    } finally {
      _isSendingEmailOtp = false;
      _safeNotify();
    }
  }

  Future<bool> verifyEmailOtp(String otp) async {
    if (isBusy) return false;

    _isVerifyingEmailOtp = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      final result = await _registrationService.verifyEmailOtp(otp: otp.trim());
      _emailVerified = true;
      _emailCooldownTimer?.cancel();
      _emailResendSeconds = 0;

      if (result.isComplete && result.user != null) {
        _signedInUser = result.user;
        _infoMessage = 'Email verified! Your account is ready.';
        return true;
      }

      return false;
    } catch (error) {
      _errorMessage = AuthErrorMapper.map(error);
      return false;
    } finally {
      _isVerifyingEmailOtp = false;
      _safeNotify();
    }
  }

  void _startEmailCooldown() {
    _emailCooldownTimer?.cancel();
    _emailResendSeconds = _otpCooldownSeconds;
    _emailCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      if (_emailResendSeconds <= 1) {
        _emailResendSeconds = 0;
        timer.cancel();
      } else {
        _emailResendSeconds--;
      }
      _safeNotify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _emailCooldownTimer?.cancel();
    super.dispose();
  }
}
