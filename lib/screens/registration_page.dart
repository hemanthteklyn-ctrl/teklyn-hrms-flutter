import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/app_router.dart';
import '../controllers/login_controller.dart';
import '../controllers/registration_controller.dart';
import '../services/registration_service.dart';
import '../utils/app_validators.dart';
import '../widgets/auth_split_layout.dart';
import '../widgets/brand_header.dart';
import '../widgets/feedback_banner.dart';
import '../widgets/loading_button.dart';
import '../widgets/password_strength_meter.dart';

/// Clerk Sign Up Page supporting dynamic Clerk attribute fields,
/// 6-digit Email OTP verification, and automatic navigation to Attendance Home.
class RegistrationPage extends StatelessWidget {
  const RegistrationPage({super.key, this.registrationService});

  final RegistrationService? registrationService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<RegistrationController>(
      create: (_) =>
          RegistrationController(registrationService: registrationService),
      child: const _RegistrationView(),
    );
  }
}

class _RegistrationView extends StatefulWidget {
  const _RegistrationView();

  @override
  State<_RegistrationView> createState() => _RegistrationViewState();
}

class _RegistrationViewState extends State<_RegistrationView> {
  final _signUpFormKey = GlobalKey<FormState>();
  final _emailOtpFormKey = GlobalKey<FormState>();

  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _employeeIdController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _emailOtpController = TextEditingController();
  LoginController? _loginController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _loginController = Provider.of<LoginController?>(context, listen: false);
    } catch (_) {
      _loginController = null;
    }
  }

  @override
  void dispose() {
    _loginController?.setDeferAuthNavigation(false);
    _firstNameController.dispose();
    _lastNameController.dispose();
    _usernameController.dispose();
    _employeeIdController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _emailOtpController.dispose();
    super.dispose();
  }

  Future<void> _submitSignUp(RegistrationController controller) async {
    FocusScope.of(context).unfocus();
    if (!(_signUpFormKey.currentState?.validate() ?? false)) return;

    _loginController?.setDeferAuthNavigation(true);
    final ok = await controller.submitSignUp(
      email: _emailController.text,
      password: _passwordController.text,
      firstName: _firstNameController.text,
      lastName: _lastNameController.text,
      username: _usernameController.text,
      employeeId: _employeeIdController.text,
    );

    if (!ok || !mounted || controller.signedInUser == null) {
      _loginController?.setDeferAuthNavigation(false);
      return;
    }
    await _syncAndEnterHome(controller);
  }

  Future<void> _verifyEmailOtp(RegistrationController controller) async {
    FocusScope.of(context).unfocus();
    if (!(_emailOtpFormKey.currentState?.validate() ?? false)) return;

    _loginController?.setDeferAuthNavigation(true);
    final ok = await controller.verifyEmailOtp(_emailOtpController.text);
    if (!ok || !mounted || controller.signedInUser == null) {
      _loginController?.setDeferAuthNavigation(false);
      return;
    }
    _emailOtpController.clear();
    await _syncAndEnterHome(controller);
  }

  Future<void> _syncAndEnterHome(RegistrationController controller) async {
    final user = controller.signedInUser;
    if (user == null) return;

    final loginController = _loginController;
    if (loginController == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Account verified and signed in.'),
          backgroundColor: AppColors.tealSuccess,
        ),
      );
      context.go(AppRoutes.home);
      return;
    }

    final synced = await controller.completeProfileSync(
      (verifiedUser) => loginController.syncAuthenticatedUser(
        verifiedUser,
        deferNavigationOnFailure: true,
      ),
      readError: () => loginController.profileSyncError,
    );

    if (!mounted || !synced) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Account verified and signed in.'),
        backgroundColor: AppColors.tealSuccess,
      ),
    );
    context.go(AppRoutes.home);
  }

  void _navigateToLogin() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RegistrationController>();
    final theme = Theme.of(context);
    final reqs = controller.requirements;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to Sign In',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: controller.isBusy ? null : _navigateToLogin,
        ),
        title: const Text('Create Account'),
      ),
      body: AuthSplitLayout(
        maxWidth: 580,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const BrandHeader(
              title: 'Sign Up',
              subtitle: 'Attendance POC • Secured by Clerk',
            ),
            const SizedBox(height: 18),
            if (controller.needsProfileSyncRetry &&
                controller.signedInUser != null)
              _buildProfileSyncRetryStep(controller, theme)
            else if (controller.emailOtpSent && !controller.emailVerified)
              _buildEmailOtpStep(controller, theme)
            else
              _buildSignUpForm(controller, theme, reqs),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Text(
                  'Already have an account?',
                  style: theme.textTheme.bodyMedium,
                ),
                TextButton(
                  onPressed: controller.isBusy ? null : _navigateToLogin,
                  child: const Text('Sign In'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignUpForm(
    RegistrationController controller,
    ThemeData theme,
    ClerkSignUpRequirements reqs,
  ) {
    final showNameRow = reqs.firstNameEnabled && reqs.lastNameEnabled;

    return Form(
      key: _signUpFormKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final twoColumn = constraints.maxWidth >= 480;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Create your Attendance POC account',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 14),
              if (showNameRow && twoColumn) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildFirstNameField(controller, reqs)),
                    const SizedBox(width: 12),
                    Expanded(child: _buildLastNameField(controller, reqs)),
                  ],
                ),
                const SizedBox(height: 14),
              ] else ...[
                if (reqs.firstNameEnabled) ...[
                  _buildFirstNameField(controller, reqs),
                  const SizedBox(height: 14),
                ],
                if (reqs.lastNameEnabled) ...[
                  _buildLastNameField(controller, reqs),
                  const SizedBox(height: 14),
                ],
              ],
              if (reqs.usernameEnabled) ...[
                TextFormField(
                  key: const ValueKey('signup_username_input'),
                  controller: _usernameController,
                  enabled: !controller.isBusy,
                  textInputAction: TextInputAction.next,
                  validator: (val) => AppValidators.username(
                    val,
                    required: reqs.usernameRequired,
                  ),
                  onChanged: (_) => controller.clearMessages(),
                  decoration: InputDecoration(
                    labelText: reqs.usernameRequired
                        ? 'Username *'
                        : 'Username (optional)',
                    hintText: 'aarav_mehta',
                    prefixIcon: const Icon(Icons.alternate_email_rounded),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                key: const ValueKey('signup_email_input'),
                controller: _emailController,
                enabled: !controller.isBusy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                validator: AppValidators.email,
                onChanged: (_) => controller.clearMessages(),
                decoration: const InputDecoration(
                  labelText: 'Email Address *',
                  hintText: 'name@company.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const ValueKey('signup_employee_id_input'),
                controller: _employeeIdController,
                enabled: !controller.isBusy,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
                validator: (val) =>
                    AppValidators.employeeId(val, required: false),
                onChanged: (_) => controller.clearMessages(),
                decoration: const InputDecoration(
                  labelText: 'Employee ID (Optional)',
                  hintText: 'EMP-1042',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              if (reqs.passwordEnabled) ...[
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey('signup_password_input'),
                  controller: _passwordController,
                  enabled: !controller.isBusy,
                  obscureText: controller.obscurePassword,
                  textInputAction: TextInputAction.next,
                  validator: (val) => AppValidators.registrationPassword(
                    val,
                    policy: reqs.passwordPolicy,
                  ),
                  onChanged: (_) {
                    controller.clearMessages();
                    setState(() {});
                  },
                  decoration: InputDecoration(
                    labelText: 'Password *',
                    hintText: 'Min ${reqs.passwordPolicy.minLength} characters',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      tooltip: controller.obscurePassword
                          ? 'Show password'
                          : 'Hide password',
                      onPressed: controller.isBusy
                          ? null
                          : controller.toggleObscurePassword,
                      icon: Icon(
                        controller.obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                PasswordStrengthMeter(
                  password: _passwordController.text,
                  policy: reqs.passwordPolicy,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const ValueKey('signup_confirm_password_input'),
                  controller: _confirmPasswordController,
                  enabled: !controller.isBusy,
                  obscureText: controller.obscureConfirmPassword,
                  textInputAction: TextInputAction.done,
                  validator: (val) => AppValidators.confirmPassword(
                    val,
                    _passwordController.text,
                  ),
                  onChanged: (_) => controller.clearMessages(),
                  onFieldSubmitted: (_) => _submitSignUp(controller),
                  decoration: InputDecoration(
                    labelText: 'Confirm Password *',
                    prefixIcon: const Icon(Icons.lock_reset_rounded),
                    suffixIcon: IconButton(
                      tooltip: controller.obscureConfirmPassword
                          ? 'Show confirm password'
                          : 'Hide confirm password',
                      onPressed: controller.isBusy
                          ? null
                          : controller.toggleObscureConfirmPassword,
                      icon: Icon(
                        controller.obscureConfirmPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
              ],
              if (reqs.legalConsentEnabled) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  value: controller.legalAccepted,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: controller.isBusy
                      ? null
                      : (val) => controller.setLegalAccepted(val ?? false),
                  title: Text(
                    'I agree to the Terms of Service and Privacy Policy.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
              if (controller.errorMessage != null) ...[
                const SizedBox(height: 14),
                FeedbackBanner(
                  message: controller.errorMessage!,
                  isError: true,
                ),
              ] else if (controller.infoMessage != null) ...[
                const SizedBox(height: 14),
                FeedbackBanner(
                  message: controller.infoMessage!,
                  isError: false,
                ),
              ],
              const SizedBox(height: 20),
              LoadingButton(
                key: const ValueKey('signup_submit_btn'),
                label: controller.isSubmitting
                    ? 'Creating Account...'
                    : 'Create Account',
                icon: Icons.person_add_alt_1_rounded,
                isLoading: controller.isSubmitting,
                onPressed: () => _submitSignUp(controller),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmailOtpStep(
    RegistrationController controller,
    ThemeData theme,
  ) {
    final cooldown = controller.emailResendSeconds;
    return Form(
      key: _emailOtpFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.colorScheme.outline),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.mark_email_read_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    controller.pendingEmail ?? _emailController.text.trim(),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: controller.isBusy
                      ? null
                      : () {
                          _emailOtpController.clear();
                          controller.editSignUpDetails();
                        },
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Enter the 6-digit verification code sent to your email address.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          TextFormField(
            key: const ValueKey('signup_email_otp_input'),
            controller: _emailOtpController,
            enabled: !controller.isBusy,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(
              fontSize: 20,
              letterSpacing: 8,
              fontWeight: FontWeight.w700,
            ),
            validator: AppValidators.otpSixDigits,
            onChanged: (_) => controller.clearMessages(),
            onFieldSubmitted: (_) => _verifyEmailOtp(controller),
            decoration: const InputDecoration(
              labelText: '6-digit Email OTP *',
              hintText: '000000',
              counterText: '',
              prefixIcon: Icon(Icons.pin_outlined),
            ),
          ),
          if (controller.errorMessage != null) ...[
            const SizedBox(height: 12),
            FeedbackBanner(message: controller.errorMessage!, isError: true),
          ] else if (controller.infoMessage != null) ...[
            const SizedBox(height: 12),
            FeedbackBanner(message: controller.infoMessage!, isError: false),
          ],
          const SizedBox(height: 16),
          LoadingButton(
            key: const ValueKey('signup_verify_email_otp_btn'),
            label: controller.isVerifyingEmailOtp
                ? 'Verifying Email...'
                : 'Verify Email & Continue',
            icon: Icons.verified_rounded,
            isLoading: controller.isVerifyingEmailOtp,
            isDisabled: controller.isSendingEmailOtp,
            onPressed: () => _verifyEmailOtp(controller),
          ),
          const SizedBox(height: 12),
          LoadingButton(
            key: const ValueKey('signup_resend_email_otp_btn'),
            outlined: true,
            label: controller.isSendingEmailOtp
                ? 'Resending...'
                : cooldown > 0
                ? 'Resend OTP in ${cooldown}s'
                : 'Resend 6-digit OTP',
            icon: Icons.refresh_rounded,
            isLoading: controller.isSendingEmailOtp,
            isDisabled: cooldown > 0 || controller.isVerifyingEmailOtp,
            onPressed: controller.resendEmailOtp,
          ),
        ],
      ),
    );
  }

  Widget _buildProfileSyncRetryStep(
    RegistrationController controller,
    ThemeData theme,
  ) {
    final user = controller.signedInUser!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.tealSuccess.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.tealSuccess.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.verified_rounded,
                color: AppColors.tealSuccess,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Email Verified in Clerk',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppColors.tealSuccess,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email ?? user.id,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Your Clerk account is active, but your employee profile could not yet be saved in Supabase.',
          style: theme.textTheme.bodyMedium,
        ),
        if (controller.errorMessage != null) ...[
          const SizedBox(height: 12),
          FeedbackBanner(message: controller.errorMessage!, isError: true),
        ] else if (controller.infoMessage != null) ...[
          const SizedBox(height: 12),
          FeedbackBanner(message: controller.infoMessage!, isError: false),
        ],
        const SizedBox(height: 16),
        LoadingButton(
          key: const ValueKey('signup_retry_profile_sync_btn'),
          label: controller.isSyncingProfile
              ? 'Syncing Profile...'
              : 'Retry Profile Sync',
          icon: Icons.sync_rounded,
          isLoading: controller.isSyncingProfile,
          onPressed: () => _syncAndEnterHome(controller),
        ),
      ],
    );
  }

  Widget _buildFirstNameField(
    RegistrationController controller,
    ClerkSignUpRequirements reqs,
  ) {
    return TextFormField(
      key: const ValueKey('signup_first_name_input'),
      controller: _firstNameController,
      enabled: !controller.isBusy,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      validator: (val) => AppValidators.personName(
        val,
        label: 'First Name',
        required: reqs.firstNameRequired,
      ),
      onChanged: (_) => controller.clearMessages(),
      decoration: InputDecoration(
        labelText: reqs.firstNameRequired ? 'First Name *' : 'First Name',
        hintText: 'Aarav',
        prefixIcon: const Icon(Icons.person_outline_rounded),
      ),
    );
  }

  Widget _buildLastNameField(
    RegistrationController controller,
    ClerkSignUpRequirements reqs,
  ) {
    return TextFormField(
      key: const ValueKey('signup_last_name_input'),
      controller: _lastNameController,
      enabled: !controller.isBusy,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      validator: (val) => AppValidators.personName(
        val,
        label: 'Last Name',
        required: reqs.lastNameRequired,
      ),
      onChanged: (_) => controller.clearMessages(),
      decoration: InputDecoration(
        labelText: reqs.lastNameRequired ? 'Last Name *' : 'Last Name',
        hintText: 'Mehta',
        prefixIcon: const Icon(Icons.person_outline_rounded),
      ),
    );
  }
}
