// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'Teklyn HR';

  @override
  String get splashTagline =>
      'Attendance, field visits & approvals —\nall in one place.';

  @override
  String get splashCredit => 'Powered by Teklyn Solutions';

  @override
  String get chooseLanguage => 'Choose your language';

  @override
  String languageDescription(int count) {
    return 'You can change this anytime in Settings. $count languages available.';
  }

  @override
  String get searchLanguages => 'Search languages';

  @override
  String get suggested => 'Suggested';

  @override
  String get allLanguages => 'All languages';

  @override
  String get noLanguages => 'No languages found.';

  @override
  String get india => 'India';

  @override
  String get rightToLeft => 'Right-to-left layout';

  @override
  String get continueAction => 'Continue';

  @override
  String get skip => 'Skip';

  @override
  String get next => 'Next';

  @override
  String get getStarted => 'Get started';

  @override
  String get trackingTitle => 'Attendance that knows where work happens';

  @override
  String get trackingDescription =>
      'Check in with GPS and a selfie, log customer visits with photos, and let your day’s route build itself.';

  @override
  String get checkedIn => 'Checked in';

  @override
  String get sampleCheckIn => '09:02 AM · Head Office';

  @override
  String get sampleDistance => '18.4 km';

  @override
  String get trackedToday => 'Tracked today';

  @override
  String get requestsTitle => 'Leave, expenses & approvals in your pocket';

  @override
  String get requestsDescription =>
      'Apply for leave, claim travel expenses with a photo of the receipt, and track every approval in real time.';

  @override
  String get casualLeave => 'Casual leave';

  @override
  String get sampleLeaveDates => '14–16 Dec · 3 days';

  @override
  String get rajaMistry => 'Raja Mistry';

  @override
  String get approved => 'Approved';

  @override
  String get travelClaim => 'Travel claim';

  @override
  String get receiptAttached => 'Receipt attached';

  @override
  String get sampleTravelAmount => '₹1,240.00';

  @override
  String get pendingReview => 'Pending review';

  @override
  String get approvalsWaiting => '3 approvals waiting';

  @override
  String get offlineTitle => 'Works even without network';

  @override
  String get offlineDescription =>
      'Out of coverage? Attendance, route and visits are saved on your phone and sync automatically when you’re back online.';

  @override
  String get noNetwork => 'No network';

  @override
  String get trackingOffline => 'Tracking continues offline';

  @override
  String get sampleOffline => '40 points · 1 visit saved';

  @override
  String get queued => 'Queued';

  @override
  String get backOnline => 'Back online';

  @override
  String get everythingSynced => 'Everything synced';

  @override
  String get noItemsPending => '0 items pending';

  @override
  String get joinTitle => 'Join your workspace';

  @override
  String get joinDescription =>
      'Enter the company code shared by your HR team, or scan the QR code from your joining email.';

  @override
  String get companyCode => 'Company code';

  @override
  String get companyCodePlaceholder => 'Enter company code';

  @override
  String get codeHint => 'Codes are not case-sensitive';

  @override
  String get or => 'or';

  @override
  String get scanCode => 'Scan QR code';

  @override
  String get invalidCode =>
      'We couldn’t find this code. Check the spelling or ask your HR team.';

  @override
  String get lookupUnavailable => 'We couldn’t check the code. Try again.';

  @override
  String get checkingCode => 'Checking company code…';

  @override
  String get qrInstruction => 'Point your camera at the workspace QR code.';

  @override
  String get cameraDenied =>
      'Allow camera access in your device settings, or enter the company code.';

  @override
  String get cameraUnavailable =>
      'Camera scanning is unavailable on this device. You can enter the company code.';

  @override
  String get cancel => 'Cancel';

  @override
  String get checkingAccess => 'Checking your workspace access…';

  @override
  String get workspaceDenied =>
      'Your account doesn’t have access to this workspace. Ask your HR team to confirm your membership.';

  @override
  String get workspaceUnavailable =>
      'We couldn’t verify your workspace access. Try again.';

  @override
  String get changeWorkspace => 'Change workspace';

  @override
  String get signOut => 'Sign out';

  @override
  String get retry => 'Try again';

  @override
  String get startupError => 'We couldn’t load your settings.';

  @override
  String get saveError => 'We couldn’t save your selection. Try again.';

  @override
  String get homeTab => 'Home';

  @override
  String get attendanceTab => 'Attendance';

  @override
  String get visitsTab => 'Visits';

  @override
  String get requestsTab => 'Requests';

  @override
  String get profileTab => 'Profile';

  @override
  String get tabComingSoon => 'This section is coming soon.';
}
