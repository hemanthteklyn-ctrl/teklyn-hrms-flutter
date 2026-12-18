import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_colors.dart';
import '../utils/app_validators.dart';

/// Reusable 6-digit OTP verification panel used for Email OTP flows.
class OtpVerificationPanel extends StatelessWidget {
  const OtpVerificationPanel({
    super.key,
    required this.title,
    required this.otpController,
    required this.otpSent,
    required this.isVerified,
    required this.isSending,
    required this.isVerifying,
    required this.isBusy,
    required this.cooldownSeconds,
    required this.sendLabel,
    required this.verifyLabel,
    required this.onSendOtp,
    required this.onResendOtp,
    required this.onVerifyOtp,
    this.otpFieldKey,
    this.sendButtonKey,
    this.verifyButtonKey,
    this.prerequisiteHint,
    this.canSend = true,
  });

  final String title;
  final TextEditingController otpController;
  final bool otpSent;
  final bool isVerified;
  final bool isSending;
  final bool isVerifying;
  final bool isBusy;
  final int cooldownSeconds;
  final String sendLabel;
  final String verifyLabel;
  final VoidCallback onSendOtp;
  final VoidCallback onResendOtp;
  final VoidCallback onVerifyOtp;
  final Key? otpFieldKey;
  final Key? sendButtonKey;
  final Key? verifyButtonKey;
  final String? prerequisiteHint;
  final bool canSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final statusColor = isVerified
        ? AppColors.tealSuccess
        : (otpSent ? AppColors.blueAccent : AppColors.amberWarning);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isVerified
            ? AppColors.tealSuccess.withValues(alpha: 0.08)
            : (isDark ? AppColors.darkSurfaceAlt : AppColors.lightSurfaceAlt),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isVerified
              ? AppColors.tealSuccess.withValues(alpha: 0.45)
              : theme.colorScheme.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isVerified
                    ? Icons.verified_rounded
                    : Icons.mark_chat_read_outlined,
                size: 18,
                color: statusColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isVerified
                      ? 'Verified'
                      : (otpSent ? 'OTP Sent' : 'Unverified'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
          if (!isVerified) ...[
            if (prerequisiteHint != null && !canSend) ...[
              const SizedBox(height: 8),
              Text(
                prerequisiteHint!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.amberWarning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: sendButtonKey,
                  onPressed:
                      (!canSend || isBusy || (otpSent && cooldownSeconds > 0))
                      ? null
                      : (otpSent ? onResendOtp : onSendOtp),
                  icon: isSending
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          otpSent ? Icons.refresh_rounded : Icons.send_rounded,
                          size: 16,
                        ),
                  label: Text(
                    isSending
                        ? 'Sending...'
                        : otpSent
                        ? (cooldownSeconds > 0
                              ? 'Resend in ${cooldownSeconds}s'
                              : 'Resend OTP')
                        : sendLabel,
                  ),
                ),
              ],
            ),
            if (otpSent) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: otpFieldKey,
                      controller: otpController,
                      enabled: !isBusy,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(
                        letterSpacing: 4,
                        fontWeight: FontWeight.w700,
                      ),
                      validator: (val) => otpSent && !isVerified
                          ? AppValidators.otpSixDigits(val)
                          : null,
                      decoration: const InputDecoration(
                        labelText: '6-digit OTP',
                        hintText: '123456',
                        counterText: '',
                        prefixIcon: Icon(Icons.pin_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: verifyButtonKey,
                      onPressed: isBusy ? null : onVerifyOtp,
                      child: isVerifying
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: theme.colorScheme.onPrimary,
                              ),
                            )
                          : Text(verifyLabel),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
