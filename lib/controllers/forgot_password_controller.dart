import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_user.dart';
import '../services/forgot_password_service.dart';
import '../utils/app_validators.dart';
import '../utils/auth_error_mapper.dart';

enum ForgotPasswordStep { requestOtp, verifyOtp, resetPassword, completed }

/// State controller for Clerk Forgot Password & Reset Password via 6-digit email OTP.
class ForgotPasswordController extends ChangeNotifier {
  ForgotPasswordController({ForgotPasswordService? service})
    : _service = service ?? ForgotPasswordService();

  static const int resendCooldownDurationSeconds = 60;
  static const int maxResendAttempts = 3;
  static const int maxVerifyAttempts = 5;

  final ForgotPasswordService _service;

  ForgotPasswordStep _step = ForgotPasswordStep.requestOtp;
  String _targetEmail = '';
  String _pendingOtp = '';
  bool _hasRequestedInitialOtp = false;
  int _resendCount = 0;
  int _resendCooldownSeconds = 0;
  int _failedVerifyAttempts = 0;
  bool _otpExpiredNeedsResend = false;

  bool _isSendingOtp = false;
  bool _isUpdatingPassword = false;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;

  AuthUser? _signedInUser;
  String? _errorMessage;
  String? _infoMessage;
  Timer? _cooldownTimer;
  bool _disposed = false;

  ForgotPasswordStep get step => _step;
  String get targetEmail => _targetEmail;
  String get pendingOtp => _pendingOtp;
  ClerkPasswordPolicy get passwordPolicy => _service.getPasswordPolicy();

  int get resendCooldownSeconds => _resendCooldownSeconds;
  int get remainingResends =>
      (maxResendAttempts - _resendCount).clamp(0, maxResendAttempts);
  int get failedVerifyAttempts => _failedVerifyAttempts;
  bool get isVerificationLocked => _failedVerifyAttempts >= maxVerifyAttempts;
  bool get otpExpiredNeedsResend => _otpExpiredNeedsResend;
  bool get hasReachedResendLimit =>
      _hasRequestedInitialOtp && _resendCount >= maxResendAttempts;

  bool get isSendingOtp => _isSendingOtp;
  bool get isUpdatingPassword => _isUpdatingPassword;
  bool get isBusy => _isSendingOtp || _isUpdatingPassword;

  bool get obscureNewPassword => _obscureNewPassword;
  bool get obscureConfirmPassword => _obscureConfirmPassword;
  AuthUser? get signedInUser => _signedInUser;
  String? get errorMessage => _errorMessage;
  String? get infoMessage => _infoMessage;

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

  void toggleObscureNewPassword() {
    _obscureNewPassword = !_obscureNewPassword;
    _safeNotify();
  }

  void toggleObscureConfirmPassword() {
    _obscureConfirmPassword = !_obscureConfirmPassword;
    _safeNotify();
  }

  Future<bool> sendRecoveryOtp({
    required String email,
    bool isResend = false,
  }) async {
    if (isBusy || _resendCooldownSeconds > 0) return false;

    if (isResend && hasReachedResendLimit) {
      _errorMessage = 'Maximum OTP resend limit reached for security. Please wait and try again later.';
      _safeNotify();
      return false;
    }

    final normalizedEmail = email.trim().toLowerCase();
    _isSendingOtp = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      if (isResend &&
          (_step == ForgotPasswordStep.verifyOtp ||
              _step == ForgotPasswordStep.resetPassword)) {
        await _service.resendRecoveryOtp();
      } else {
        await _service.sendRecoveryOtp(email: normalizedEmail);
      }

      _targetEmail = normalizedEmail;
      _pendingOtp = '';
      if (isResend || _hasRequestedInitialOtp) {
        _resendCount++;
      } else {
        _hasRequestedInitialOtp = true;
      }
      _failedVerifyAttempts = 0;
      _otpExpiredNeedsResend = false;
      _step = ForgotPasswordStep.verifyOtp;
      _startCooldown();

      _infoMessage =
          'A 6-digit recovery OTP has been sent to $normalizedEmail.';
      return true;
    } catch (error) {
      _errorMessage = AuthErrorMapper.map(error);
      return false;
    } finally {
      _isSendingOtp = false;
      _safeNotify();
    }
  }

  /// Stores the validated 6-digit OTP locally and advances to the Reset Password step,
  /// where Clerk's `attemptSignIn(strategy: resetPasswordEmailCode)` verifies the OTP
  /// atomically alongside the new password.
  bool proceedWithOtp(String otp) {
    if (isBusy) return false;

    if (isVerificationLocked) {
      _errorMessage = 'Too many invalid OTP attempts. Request a fresh recovery OTP to continue.';
      _safeNotify();
      return false;
    }

    if (_otpExpiredNeedsResend) return false;

    final trimmed = otp.trim();
    final validationError = AppValidators.otpSixDigits(trimmed);
    if (validationError != null) {
      _errorMessage = validationError;
      _safeNotify();
      return false;
    }

    _pendingOtp = trimmed;
    _errorMessage = null;
    _infoMessage = 'Create your new password to verify the OTP and complete password reset.';
    _step = ForgotPasswordStep.resetPassword;
    _safeNotify();
    return true;
  }

  Future<bool> resetPassword({String? otp, required String newPassword}) async {
    if (isBusy) return false;

    if (isVerificationLocked) {
      _errorMessage = 'Too many invalid OTP attempts. Request a fresh recovery OTP to continue.';
      _safeNotify();
      return false;
    }

    final effectiveOtp = (otp ?? _pendingOtp).trim();
    _isUpdatingPassword = true;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();

    try {
      final result = await _service.resetPassword(
        email: _targetEmail,
        code: effectiveOtp,
        newPassword: newPassword,
      );

      _failedVerifyAttempts = 0;
      _otpExpiredNeedsResend = false;
      _cooldownTimer?.cancel();
      _resendCooldownSeconds = 0;
      _signedInUser = result.signedInUser;
      _step = ForgotPasswordStep.completed;
      _pendingOtp = '';
      return true;
    } catch (error) {
      final mapped = AuthErrorMapper.map(error);
      final expired = AuthErrorMapper.isCodeExpired(error);
      final isOtpFailure = expired || AuthErrorMapper.isIncorrectCode(error);

      if (isOtpFailure) {
        _failedVerifyAttempts++;
        _otpExpiredNeedsResend = expired;
        _pendingOtp = '';
        _step = ForgotPasswordStep.verifyOtp;
      }

      if (isVerificationLocked) {
        _errorMessage = 'Maximum verification attempts reached. Please request a fresh OTP.';
      } else {
        _errorMessage = mapped;
      }
      return false;
    } finally {
      _isUpdatingPassword = false;
      _safeNotify();
    }
  }

  void returnToOtpStep() {
    if (isBusy) return;
    _step = ForgotPasswordStep.verifyOtp;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();
  }

  void returnToEmailStep() {
    if (isBusy) return;
    _step = ForgotPasswordStep.requestOtp;
    _pendingOtp = '';
    _failedVerifyAttempts = 0;
    _otpExpiredNeedsResend = false;
    _errorMessage = null;
    _infoMessage = null;
    _safeNotify();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _resendCooldownSeconds = resendCooldownDurationSeconds;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      if (_resendCooldownSeconds <= 1) {
        _resendCooldownSeconds = 0;
        timer.cancel();
      } else {
        _resendCooldownSeconds--;
      }
      _safeNotify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _cooldownTimer?.cancel();
    super.dispose();
  }
}
