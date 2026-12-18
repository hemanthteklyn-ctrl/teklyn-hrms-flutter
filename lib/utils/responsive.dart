import 'package:flutter/material.dart';

enum DeviceFormFactor { mobile, tablet, desktop }

/// Centralized responsive breakpoints and adaptive sizing helpers
/// supporting Android, iOS, and Web viewports.
abstract final class Responsive {
  static const double mobileMaxWidth = 600;
  static const double tabletMaxWidth = 1024;
  static const double maxAuthCardWidth = 480;
  static const double maxWideContainerWidth = 1120;

  static DeviceFormFactor formFactor(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < mobileMaxWidth) return DeviceFormFactor.mobile;
    if (width < tabletMaxWidth) return DeviceFormFactor.tablet;
    return DeviceFormFactor.desktop;
  }

  static bool isMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < mobileMaxWidth;

  static bool isTablet(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width >= mobileMaxWidth && width < tabletMaxWidth;
  }

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= tabletMaxWidth;

  static EdgeInsets pagePadding(BuildContext context) {
    switch (formFactor(context)) {
      case DeviceFormFactor.mobile:
        return const EdgeInsets.symmetric(horizontal: 16, vertical: 20);
      case DeviceFormFactor.tablet:
        return const EdgeInsets.symmetric(horizontal: 32, vertical: 28);
      case DeviceFormFactor.desktop:
        return const EdgeInsets.symmetric(horizontal: 48, vertical: 36);
    }
  }

  static double cardPadding(BuildContext context) {
    return isMobile(context) ? 20 : 28;
  }
}
