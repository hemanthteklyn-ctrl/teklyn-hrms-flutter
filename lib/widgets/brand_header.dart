import 'package:flutter/material.dart';

import '../config/app_colors.dart';

/// Reusable brand header used across application entry and auth pages.
class BrandHeader extends StatelessWidget {
  const BrandHeader({
    super.key,
    this.title = 'Attendance POC',
    this.subtitle = 'Workforce Access • Secured by Clerk',
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.navyPrimary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.verified_user_rounded,
            color: Colors.white,
            size: 24,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
