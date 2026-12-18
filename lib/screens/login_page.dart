import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_router.dart';
import '../config/env_config.dart';
import '../controllers/first_run_controller.dart';
import '../controllers/login_controller.dart';
import '../utils/app_validators.dart';
import '../widgets/employee_auth_components.dart';
import '../widgets/first_run_components.dart';
import '../widgets/google_sign_in_button.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _otp = TextEditingController();
  bool _initialEmailApplied = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialEmailApplied) return;
    _initialEmailApplied = true;
    final remembered = context.read<LoginController>().rememberedIdentifier;
    if (AppValidators.email(remembered) == null) _email.text = remembered;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _submit(LoginController auth) async {
    if (auth.isBusy || !(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    if (auth.mode == LoginMode.emailOtp) {
      await auth.sendEmailOtp(email: _email.text);
    } else {
      await auth.login(
        identifier: _email.text.trim().toLowerCase(),
        password: _password.text,
      );
    }
    if (mounted && (auth.isAuthenticated || auth.needsSecondFactor)) {
      _password.clear();
    }
  }

  void _openRecovery() => context.push(
    AppRoutes.forgotPassword,
    extra: AppValidators.email(_email.text) == null ? _email.text : null,
  );

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<LoginController>();
    final flow = context.watch<FirstRunController>();
    if (auth.accountLocked) return _locked(auth);
    if (auth.needsSecondFactor || auth.emailOtpSent) return _verify(auth);

    final emailMode = auth.mode == LoginMode.emailOtp;
    final showGoogle =
        (kIsWeb || defaultTargetPlatform == TargetPlatform.android) &&
        auth.isGoogleSignInSupported;
    final showApple =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        auth.isAppleSignInSupported;
    final configurationError = auth.configurationError;
    final error = auth.errorMessage;
    return FirstRunScaffold(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                decoration: BoxDecoration(
                  color: FirstRunColors.quiet,
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsetsDirectional.only(start: 10, end: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.apartment_outlined,
                      color: FirstRunColors.secondary,
                      size: 16,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        flow.workspaceName ?? 'Selected workspace',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: auth.isBusy || flow.saving
                          ? null
                          : () => flow.selectWorkspace(null),
                      style: TextButton.styleFrom(
                        foregroundColor: FirstRunColors.blue,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 13),
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: TeklynMark(size: 54),
            ),
            const SizedBox(height: 17),
            AuthHeading(
              emailMode ? 'Sign in with an email code' : 'Welcome back',
              emailMode
                  ? 'We’ll send a verification code to your work email.'
                  : 'Sign in with your work account to start your day.',
              large: true,
            ),
            if (configurationError != null) ...[
              const SizedBox(height: 12),
              AuthNotice(configurationError),
            ],
            if (flow.saveFailed) ...[
              const SizedBox(height: 12),
              const AuthNotice('Couldn’t change your workspace. Try again.'),
            ],
            const SizedBox(height: 20),
            AutofillGroup(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AuthField(
                      label: 'Work email',
                      inputKey: const ValueKey('login_identifier_input'),
                      controller: _email,
                      icon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      validator: AppValidators.email,
                      enabled: !auth.isBusy,
                      onChanged: (_) => auth.clearMessages(),
                    ),
                    if (!emailMode) ...[
                      const SizedBox(height: 13),
                      AuthField(
                        label: 'Password',
                        inputKey: const ValueKey('login_password_input'),
                        controller: _password,
                        icon: Icons.lock_outline_rounded,
                        obscure: auth.obscurePassword,
                        onVisibility: auth.toggleObscurePassword,
                        invalid: auth.incorrectPassword,
                        validator: (value) => AppValidators.requiredField(
                          value,
                          fieldName: 'Password',
                        ),
                        autofillHints: const [AutofillHints.password],
                        enabled: !auth.isBusy,
                        onChanged: (_) => auth.clearMessages(),
                        onSubmitted: (_) => _submit(auth),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 7),
                      AuthNotice(error),
                    ],
                    if (auth.infoMessage case final String info
                        when error == null) ...[
                      const SizedBox(height: 7),
                      AuthNotice(info, error: false),
                    ],
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 160,
                          child: CheckboxListTile(
                            key: const ValueKey('remember_me_checkbox'),
                            value: auth.rememberMe,
                            onChanged: auth.isBusy
                                ? null
                                : (value) => auth.setRememberMe(value ?? false),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            activeColor: FirstRunColors.blue,
                            title: const Text(
                              'Keep me signed in',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('forgot_password_btn'),
                          onPressed: auth.isBusy ? null : _openRecovery,
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: FirstRunColors.blue,
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                          child: const Text('Forgot password?'),
                        ),
                      ],
                    ),
                    FirstRunButton(
                      key: const ValueKey('login_submit_btn'),
                      label: auth.isSubmitting
                          ? 'Signing in…'
                          : emailMode
                          ? 'Send code'
                          : 'Sign in',
                      loading: auth.isSubmitting || auth.isSendingOtp,
                      showArrow: false,
                      onPressed: auth.isBusy ? null : () => _submit(auth),
                    ),
                  ],
                ),
              ),
            ),
            if (showGoogle || showApple) ...[
              const SizedBox(height: 12),
              const Row(
                children: [
                  Expanded(child: Divider(color: FirstRunColors.border)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'or',
                      style: TextStyle(
                        color: FirstRunColors.secondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Expanded(child: Divider(color: FirstRunColors.border)),
                ],
              ),
              const SizedBox(height: 12),
              if (showGoogle)
                GoogleSignInButton(
                  key: const ValueKey('google_sign_in_btn'),
                  isLoading: auth.isGoogleLoading,
                  isDisabled: auth.isBusy,
                  onPressed: () => auth.continueWithGoogle(context),
                )
              else
                OutlinedButton.icon(
                  key: const ValueKey('apple_sign_in_btn'),
                  icon: const Icon(Icons.apple, size: 22),
                  style: _outline(),
                  onPressed: auth.isBusy
                      ? null
                      : () => auth.continueWithApple(context),
                  label: Text(
                    auth.isGoogleLoading ? 'Connecting…' : 'Sign in with Apple',
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (auth.isEmailOtpSignInSupported &&
                    auth.isPasswordSignInSupported)
                  TextButton(
                    key: const ValueKey('email_code_mode'),
                    onPressed: auth.isBusy
                        ? null
                        : () => auth.setMode(
                            emailMode ? LoginMode.password : LoginMode.emailOtp,
                          ),
                    child: Text(
                      emailMode ? 'Use password' : 'Use an email code',
                    ),
                  ),
                TextButton(
                  key: const ValueKey('create_account_btn'),
                  onPressed: auth.isBusy
                      ? null
                      : () => context.push(AppRoutes.register),
                  child: const Text('Create account'),
                ),
              ],
            ),
            Center(
              child: TextButton(
                onPressed: _contactHr,
                child: const Text(
                  'Trouble signing in? Contact your HR admin',
                  style: TextStyle(
                    color: FirstRunColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _locked(LoginController auth) {
    final seconds = auth.lockoutSeconds;
    return FirstRunScaffold(
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FirstRunButton(
            label: 'Reset password',
            onPressed: _openRecovery,
            showArrow: false,
          ),
          const SizedBox(height: 7),
          OutlinedButton(
            style: _outline(),
            onPressed: _contactHr,
            child: const Text('Contact HR admin'),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Back to sign in',
              onPressed: auth.dismissLockout,
            ),
          ),
          const SizedBox(height: 24),
          const Center(
            child: FlowMedallion(
              icon: Icons.lock_outline_rounded,
              color: FirstRunColors.error,
              surface: Color(0xFFFEECEB),
            ),
          ),
          const SizedBox(height: 18),
          if (seconds != null)
            Center(
              child: Text(
                seconds == 0
                    ? 'You can try signing in again'
                    : 'Try again in ${authCountdown(seconds)}',
                style: const TextStyle(
                  color: FirstRunColors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          const SizedBox(height: 12),
          AuthHeading(
            seconds == null ? 'Account locked' : 'Account temporarily locked',
            seconds == null
                ? auth.lockoutMessage ??
                      'Contact your HR admin to recover access.'
                : 'Too many sign-in attempts. Clerk has paused sign-in for your security.',
            centered: true,
          ),
        ],
      ),
    );
  }

  Widget _verify(LoginController auth) {
    final second = auth.needsSecondFactor;
    final strategy = auth.secondFactorStrategy;
    final numeric = strategy?.requiresTextualCode != true;
    final canResend = !second || strategy?.requiresPreparation == true;
    final cooldown = auth.emailOtpCooldownSeconds;
    final target = auth.otpTargetEmail;
    final codeKey = ValueKey(
      second ? 'second_factor_code_input' : 'login_otp_input',
    );

    Future<void> verify() async {
      if (auth.isBusy || auth.codeExpired) return;
      if (numeric
          ? AppValidators.otpSixDigits(_otp.text) != null
          : _otp.text.trim().isEmpty) {
        return;
      }
      FocusScope.of(context).unfocus();
      if (second) {
        await auth.verifySecondFactor(code: _otp.text.trim());
      } else {
        await auth.verifyEmailOtp(otp: _otp.text.trim());
      }
      if (mounted &&
          (auth.isAuthenticated || second != auth.needsSecondFactor)) {
        _otp.clear();
      }
    }

    void back() {
      _otp.clear();
      if (second) {
        auth.cancelSecondFactor();
      } else {
        auth.editOtpEmail();
      }
    }

    return FirstRunScaffold(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Back',
              onPressed: auth.isBusy ? null : back,
            ),
          ),
          const SizedBox(height: 5),
          const AuthIcon(Icons.verified_user_outlined),
          const SizedBox(height: 18),
          AuthHeading(
            'Verify it’s you',
            strategy == clerk.Strategy.totp
                ? 'Enter the 6-digit code from your authenticator app.'
                : !numeric
                ? 'Enter one of your backup codes.'
                : target.isEmpty
                ? 'Enter the 6-digit code Clerk sent to your work email.'
                : 'We sent a 6-digit code to $target.',
          ),
          const SizedBox(height: 21),
          if (numeric)
            OtpCodeField(
              controller: _otp,
              inputKey: codeKey,
              invalid: auth.codeExpired,
              enabled: !auth.isBusy && !auth.codeExpired,
              onSubmitted: (_) => verify(),
            )
          else
            AuthField(
              label: 'Backup code',
              inputKey: codeKey,
              controller: _otp,
              icon: Icons.key_outlined,
              enabled: !auth.isBusy,
            ),
          if (auth.errorMessage case final message?) ...[
            const SizedBox(height: 10),
            AuthNotice(
              auth.codeExpired
                  ? 'This code has expired. Request a new one to continue.'
                  : message,
            ),
          ],
          if (canResend)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 16),
                style: TextButton.styleFrom(
                  foregroundColor: FirstRunColors.blue,
                ),
                onPressed: auth.isBusy || cooldown > 0
                    ? null
                    : () async {
                        final sent = second
                            ? await auth.resendSecondFactor()
                            : await auth.resendEmailOtp();
                        if (sent && mounted) _otp.clear();
                      },
                label: Text(
                  cooldown > 0
                      ? 'Resend code in ${authCountdown(cooldown)}'
                      : 'Resend code',
                ),
              ),
            ),
          const SizedBox(height: 9),
          ListenableBuilder(
            listenable: _otp,
            builder: (context, _) {
              final valid = numeric
                  ? AppValidators.otpSixDigits(_otp.text) == null
                  : _otp.text.trim().isNotEmpty;
              return FirstRunButton(
                key: ValueKey(
                  second ? 'verify_second_factor_btn' : 'verify_login_otp_btn',
                ),
                label: auth.isSubmitting ? 'Verifying…' : 'Verify & continue',
                loading: auth.isSubmitting,
                showArrow: false,
                onPressed: auth.isBusy || auth.codeExpired || !valid
                    ? null
                    : verify,
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _contactHr() async {
    final email = EnvConfig.hrSupportEmail.trim();
    if (email.isNotEmpty && AppValidators.email(email) == null) {
      try {
        if (await launchUrl(Uri(scheme: 'mailto', path: email))) return;
      } catch (_) {
        // Use the same fallback when a mail app is unavailable.
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Contact HR admin'),
        content: Text(
          email.isEmpty
              ? 'Contact your workspace HR team through your usual support channel.'
              : email,
        ),
        actions: [
          TextButton(onPressed: () => context.pop(), child: const Text('Done')),
        ],
      ),
    );
  }

  ButtonStyle _outline() => OutlinedButton.styleFrom(
    foregroundColor: FirstRunColors.ink,
    side: const BorderSide(color: FirstRunColors.border),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    minimumSize: const Size(0, 50),
  );
}
