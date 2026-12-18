import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../utils/app_validators.dart';

/// Evaluates and renders real-time password strength criteria aligned with
/// Clerk's configured [ClerkPasswordPolicy] when available.
class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({
    super.key,
    required this.password,
    this.policy,
  });

  final String password;
  final ClerkPasswordPolicy? policy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectivePolicy = policy ?? const ClerkPasswordPolicy();
    final minLength =
        effectivePolicy.minLength > 0 ? effectivePolicy.minLength : 8;

    final hasLength = password.length >= minLength &&
        (effectivePolicy.maxLength == 0 ||
            password.length <= effectivePolicy.maxLength);
    final hasUpper = RegExp(r'[A-Z]').hasMatch(password);
    final hasLower = RegExp(r'[a-z]').hasMatch(password);
    final hasDigit = RegExp(r'\d').hasMatch(password);
    final allowedSpecials = effectivePolicy.allowedSpecialCharacters.runes.toSet();
    final hasSpecial = allowedSpecials.isNotEmpty
        ? password.runes.any(allowedSpecials.contains)
        : RegExp(r'''[!@#\$%^&*(),.?":{}|<>_\-+=/\\\[\];'`~]''')
            .hasMatch(password);

    final score = [
      hasLength,
      hasUpper,
      hasLower,
      hasDigit,
      hasSpecial,
    ].where((met) => met).length;

    final meetsRequiredPolicy = hasLength &&
        (!effectivePolicy.requireUppercase || hasUpper) &&
        (!effectivePolicy.requireLowercase || hasLower) &&
        (!effectivePolicy.requireNumbers || hasDigit) &&
        (!effectivePolicy.requireSpecialChar || hasSpecial);

    final String label;
    final Color color;
    final int activeBars;

    if (password.isEmpty) {
      label = 'Enter password';
      color = theme.colorScheme.outline;
      activeBars = 0;
    } else if (score <= 2 || !meetsRequiredPolicy && !hasLength) {
      label = 'Weak';
      color = AppColors.crimsonError;
      activeBars = 1;
    } else if (score == 3) {
      label = 'Fair';
      color = AppColors.amberWarning;
      activeBars = 2;
    } else if (score == 4) {
      label = 'Good';
      color = AppColors.blueAccent;
      activeBars = 3;
    } else {
      label = 'Strong';
      color = AppColors.tealSuccess;
      activeBars = 4;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: List.generate(4, (index) {
                  final filled = index < activeBars;
                  return Expanded(
                    child: Container(
                      height: 5,
                      margin: EdgeInsets.only(right: index < 3 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: filled ? color : theme.colorScheme.outline,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: password.isEmpty
                    ? theme.colorScheme.onSurfaceVariant
                    : color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _RuleChip(label: '$minLength+ chars', met: hasLength),
            _RuleChip(
              label: effectivePolicy.requireUppercase
                  ? 'Uppercase *'
                  : 'Uppercase',
              met: hasUpper,
            ),
            _RuleChip(
              label: effectivePolicy.requireLowercase
                  ? 'Lowercase *'
                  : 'Lowercase',
              met: hasLower,
            ),
            _RuleChip(
              label:
                  effectivePolicy.requireNumbers ? 'Number *' : 'Number',
              met: hasDigit,
            ),
            _RuleChip(
              label: effectivePolicy.requireSpecialChar
                  ? 'Symbol *'
                  : 'Symbol',
              met: hasSpecial,
            ),
          ],
        ),
      ],
    );
  }
}

class _RuleChip extends StatelessWidget {
  const _RuleChip({required this.label, required this.met});

  final String label;
  final bool met;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = met
        ? AppColors.tealSuccess
        : theme.colorScheme.onSurfaceVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          met ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: color,
            fontWeight: met ? FontWeight.w600 : FontWeight.w500,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
