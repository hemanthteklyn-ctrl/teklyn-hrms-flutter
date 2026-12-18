import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../utils/responsive.dart';
import 'responsive_auth_container.dart';

/// Responsive authentication shell layout:
/// - Wide Desktop/Web (>= 1024px): Split Navy branding panel + centered card
/// - Mobile/Tablet (< 1024px): Clean centered scrollable card
class AuthSplitLayout extends StatelessWidget {
  const AuthSplitLayout({
    super.key,
    required this.child,
    this.maxWidth = Responsive.maxAuthCardWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!Responsive.isDesktop(context)) {
      return ResponsiveAuthContainer(maxWidth: maxWidth, child: child);
    }

    return Row(
      children: [
        const Expanded(flex: 9, child: _AuthDesktopShowcase()),
        Expanded(
          flex: 13,
          child: ResponsiveAuthContainer(maxWidth: maxWidth, child: child),
        ),
      ],
    );
  }
}

class _AuthDesktopShowcase extends StatelessWidget {
  const _AuthDesktopShowcase();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.navyDark,
            AppColors.navyPrimary,
            Color(0xFF173F74),
          ],
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 44),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: const Icon(
                  Icons.verified_user_rounded,
                  color: Color(0xFF2DD4BF),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Attendance POC',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              'CLERK AUTH • EMAIL OTP • GOOGLE OAUTH',
              style: TextStyle(
                color: Color(0xFF2DD4BF),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Secure Workforce Identity & Attendance Access.',
            style: theme.textTheme.headlineLarge?.copyWith(
              color: Colors.white,
              fontSize: 34,
              height: 1.18,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Sign in with your email and password, 6-digit Email OTP, or Google account powered by Clerk Authentication.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: Colors.white.withValues(alpha: 0.82),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 28),
          const Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _SecurityPill(
                icon: Icons.password_rounded,
                label: 'Password & Email OTP',
              ),
              _SecurityPill(
                icon: Icons.verified_user_outlined,
                label: 'Clerk Session Security',
              ),
              _SecurityPill(
                icon: Icons.g_mobiledata_rounded,
                label: 'Google OAuth Ready',
              ),
            ],
          ),
          const Spacer(),
          Text(
            'Attendance POC • Android • Clerk Auth',
            style: theme.textTheme.bodySmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }
}

class _SecurityPill extends StatelessWidget {
  const _SecurityPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF2DD4BF)),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
