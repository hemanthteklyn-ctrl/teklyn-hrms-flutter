import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../config/app_router.dart';
import '../controllers/forgot_password_controller.dart';
import '../controllers/login_controller.dart';
import '../services/device_permission_service.dart';
import '../services/forgot_password_service.dart';
import '../utils/app_validators.dart';
import '../widgets/employee_auth_components.dart';
import '../widgets/first_run_components.dart';
import '../widgets/password_strength_meter.dart';

class ForgotPasswordPage extends StatelessWidget {
  const ForgotPasswordPage({super.key, this.service, this.initialEmail});

  final ForgotPasswordService? service;
  final String? initialEmail;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => ForgotPasswordController(service: service),
    child: _RecoveryForm(initialEmail: initialEmail),
  );
}

class _RecoveryForm extends StatefulWidget {
  const _RecoveryForm({this.initialEmail});
  final String? initialEmail;

  @override
  State<_RecoveryForm> createState() => _RecoveryFormState();
}

class _RecoveryFormState extends State<_RecoveryForm> {
  final _emailForm = GlobalKey<FormState>();
  final _passwordForm = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _resetInProgress = false;
  bool _closingSession = false;
  bool _sessionClosed = false;
  String? _localError;

  @override
  void dispose() {
    _email.dispose();
    _otp.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _send(
    ForgotPasswordController recovery, {
    bool resend = false,
  }) async {
    if (!resend && !(_emailForm.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final sent = await recovery.sendRecoveryOtp(
      email: _email.text,
      isResend: resend,
    );
    if (sent && mounted) _otp.clear();
  }

  Future<void> _update(ForgotPasswordController recovery) async {
    if (_resetInProgress ||
        !(_passwordForm.currentState?.validate() ?? false)) {
      return;
    }
    FocusScope.of(context).unfocus();
    final auth = context.read<LoginController>();
    setState(() {
      _resetInProgress = true;
      _localError = null;
    });
    try {
      await auth.beginRecoveryReset();
      if (!mounted) {
        await auth.endRecoveryReset();
        return;
      }
      final updated = await recovery.resetPassword(newPassword: _password.text);
      if (!mounted) {
        await auth.endRecoveryReset();
        return;
      }
      if (updated) {
        _otp.clear();
        _password.clear();
        _confirm.clear();
        await _closeSession(auth);
      } else {
        await auth.endRecoveryReset();
        if (mounted && recovery.step == ForgotPasswordStep.verifyOtp) {
          _otp.clear();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _localError = 'Couldn’t complete password recovery. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _resetInProgress = false);
    }
  }

  Future<bool> _closeSession(LoginController auth) async {
    if (_sessionClosed) return true;
    setState(() {
      _closingSession = true;
      _localError = null;
    });
    try {
      await auth.endRecoveryReset();
      _sessionClosed = true;
      return true;
    } catch (_) {
      if (mounted) {
        setState(
          () => _localError = 'Your password was updated. Try again to close the recovery session.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _closingSession = false);
    }
  }

  void _back(ForgotPasswordController recovery) {
    switch (recovery.step) {
      case ForgotPasswordStep.requestOtp:
        context.go(AppRoutes.login);
      case ForgotPasswordStep.verifyOtp:
        recovery.returnToEmailStep();
      case ForgotPasswordStep.resetPassword:
        recovery.returnToOtpStep();
      case ForgotPasswordStep.completed:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final recovery = context.watch<ForgotPasswordController>();
    final step = recovery.step;
    final completed = step == ForgotPasswordStep.completed;
    final emailCode = step == ForgotPasswordStep.verifyOtp;
    final creating = step == ForgotPasswordStep.resetPassword;
    final busy = _resetInProgress || _closingSession || recovery.isBusy;
    final error = _localError ?? recovery.errorMessage;
    return PopScope(
      canPop: !busy && step == ForgotPasswordStep.requestOtp,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !busy && !completed) _back(recovery);
      },
      child: FirstRunScaffold(
        footer: completed
            ? FirstRunButton(
                label: 'Sign in',
                loading: _closingSession,
                showArrow: false,
                onPressed: busy
                    ? null
                    : () async {
                        if (await _closeSession(
                              context.read<LoginController>(),
                            ) &&
                            context.mounted) {
                          context.go(AppRoutes.login);
                        }
                      },
              )
            : creating
            ? FirstRunButton(
                key: const ValueKey('forgot_reset_submit_btn'),
                label: 'Update password',
                loading: busy,
                showArrow: false,
                onPressed: busy ? null : () => _update(recovery),
              )
            : null,
        child: ListView(
          key: ValueKey(step),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            if (!completed)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: busy ? null : () => _back(recovery),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
            if (error != null) ...[
              AuthNotice(error),
              const SizedBox(height: 12),
            ],
            if (completed)
              ..._success()
            else if (emailCode)
              ..._checkEmail(recovery, busy)
            else if (creating)
              ..._newPassword(recovery, busy)
            else
              ..._requestCode(recovery, busy),
          ],
        ),
      ),
    );
  }

  List<Widget> _requestCode(ForgotPasswordController recovery, bool busy) => [
    const SizedBox(height: 10),
    const AuthIcon(Icons.lock_outline_rounded),
    const SizedBox(height: 17),
    const AuthHeading(
      'Forgot password?',
      'Enter your work email and we’ll send a verification code to reset your password.',
    ),
    const SizedBox(height: 20),
    Form(
      key: _emailForm,
      child: AuthField(
        label: 'Work email',
        controller: _email,
        icon: Icons.mail_outline_rounded,
        inputKey: const ValueKey('forgot_email_input'),
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        validator: AppValidators.email,
        enabled: !busy,
        onChanged: (_) => recovery.clearMessages(),
        onSubmitted: (_) => _send(recovery),
      ),
    ),
    const SizedBox(height: 14),
    FirstRunButton(
      key: const ValueKey('forgot_send_otp_btn'),
      label: recovery.resendCooldownSeconds > 0
          ? 'Wait before requesting another code'
          : 'Send reset code',
      showArrow: false,
      loading: recovery.isSendingOtp,
      onPressed: busy || recovery.resendCooldownSeconds > 0
          ? null
          : () => _send(recovery),
    ),
  ];

  List<Widget> _checkEmail(ForgotPasswordController recovery, bool busy) {
    final cooldown = recovery.resendCooldownSeconds;
    final expired = recovery.otpExpiredNeedsResend;
    final service = context.read<DevicePermissionService>();
    return [
      const SizedBox(height: 20),
      const Center(
        child: FlowMedallion(
          icon: Icons.mail_outline_rounded,
          color: FirstRunColors.success,
          surface: FirstRunColors.successSurface,
        ),
      ),
      const SizedBox(height: 19),
      AuthHeading(
        'Check your email',
        'We sent a 6-digit reset code to ${recovery.targetEmail}. Enter it below to continue.',
        centered: true,
      ),
      if (service.isAndroid)
        Center(
          child: TextButton(
            onPressed: busy
                ? null
                : () async {
                    final opened = await service.openEmailApp().catchError(
                      (_) => false,
                    );
                    if (!opened && mounted) {
                      setState(
                        () => _localError =
                            'Open your email app to find the reset code.',
                      );
                    }
                  },
            child: const Text('Open email app'),
          ),
        )
      else
        const SizedBox(height: 18),
      OtpCodeField(
        inputKey: const ValueKey('forgot_otp_input'),
        controller: _otp,
        invalid: expired,
        enabled: !busy && !recovery.isVerificationLocked && !expired,
      ),
      const SizedBox(height: 12),
      ListenableBuilder(
        listenable: _otp,
        builder: (context, _) => FirstRunButton(
          key: const ValueKey('forgot_verify_otp_btn'),
          label: 'Continue',
          showArrow: false,
          onPressed:
              busy ||
                  expired ||
                  recovery.isVerificationLocked ||
                  AppValidators.otpSixDigits(_otp.text) != null
              ? null
              : () {
                  FocusScope.of(context).unfocus();
                  recovery.proceedWithOtp(_otp.text);
                },
        ),
      ),
      Center(
        child: TextButton(
          key: const ValueKey('forgot_resend_otp_btn'),
          onPressed: busy || cooldown > 0 || recovery.hasReachedResendLimit
              ? null
              : () => _send(recovery, resend: true),
          child: Text(
            recovery.hasReachedResendLimit
                ? 'Resend limit reached'
                : cooldown > 0
                ? 'Resend code in ${authCountdown(cooldown)}'
                : 'Resend code',
          ),
        ),
      ),
      Center(
        child: TextButton(
          onPressed: busy ? null : () => context.go(AppRoutes.login),
          child: const Text('Back to sign in'),
        ),
      ),
    ];
  }

  List<Widget> _newPassword(ForgotPasswordController recovery, bool busy) => [
    const SizedBox(height: 7),
    const AuthHeading(
      'Create new password',
      'Choose a password that meets your account’s security requirements.',
    ),
    const SizedBox(height: 18),
    Form(
      key: _passwordForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthField(
            label: 'New password',
            controller: _password,
            inputKey: const ValueKey('forgot_new_password_input'),
            icon: Icons.lock_outline_rounded,
            obscure: recovery.obscureNewPassword,
            onVisibility: recovery.toggleObscureNewPassword,
            enabled: !busy,
            autofillHints: const [AutofillHints.newPassword],
            validator: (value) => AppValidators.registrationPassword(
              value,
              policy: recovery.passwordPolicy,
            ),
            onChanged: (_) => recovery.clearMessages(),
          ),
          const SizedBox(height: 10),
          ListenableBuilder(
            listenable: _password,
            builder: (context, _) => PasswordStrengthMeter(
              password: _password.text,
              policy: recovery.passwordPolicy,
            ),
          ),
          const SizedBox(height: 16),
          AuthField(
            label: 'Confirm password',
            controller: _confirm,
            inputKey: const ValueKey('forgot_confirm_password_input'),
            icon: Icons.lock_outline_rounded,
            obscure: recovery.obscureConfirmPassword,
            onVisibility: recovery.toggleObscureConfirmPassword,
            enabled: !busy,
            autofillHints: const [AutofillHints.newPassword],
            validator: (value) =>
                AppValidators.confirmPassword(value, _password.text),
            onSubmitted: (_) => _update(recovery),
          ),
        ],
      ),
    ),
  ];

  List<Widget> _success() => const [
    SizedBox(height: 65),
    Center(
      child: FlowMedallion(
        icon: Icons.verified_user_outlined,
        color: FirstRunColors.success,
        surface: FirstRunColors.successSurface,
        filled: true,
      ),
    ),
    SizedBox(height: 20),
    AuthHeading(
      'Password updated',
      'Sign in again with your new password.',
      centered: true,
    ),
  ];
}
