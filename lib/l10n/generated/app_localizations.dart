import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('hi'),
  ];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Teklyn HR'**
  String get appName;

  /// No description provided for @splashTagline.
  ///
  /// In en, this message translates to:
  /// **'Attendance, field visits & approvals —\nall in one place.'**
  String get splashTagline;

  /// No description provided for @splashCredit.
  ///
  /// In en, this message translates to:
  /// **'Powered by Teklyn Solutions'**
  String get splashCredit;

  /// No description provided for @chooseLanguage.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get chooseLanguage;

  /// No description provided for @languageDescription.
  ///
  /// In en, this message translates to:
  /// **'You can change this anytime in Settings. {count} languages available.'**
  String languageDescription(int count);

  /// No description provided for @searchLanguages.
  ///
  /// In en, this message translates to:
  /// **'Search languages'**
  String get searchLanguages;

  /// No description provided for @suggested.
  ///
  /// In en, this message translates to:
  /// **'Suggested'**
  String get suggested;

  /// No description provided for @allLanguages.
  ///
  /// In en, this message translates to:
  /// **'All languages'**
  String get allLanguages;

  /// No description provided for @noLanguages.
  ///
  /// In en, this message translates to:
  /// **'No languages found.'**
  String get noLanguages;

  /// No description provided for @india.
  ///
  /// In en, this message translates to:
  /// **'India'**
  String get india;

  /// No description provided for @rightToLeft.
  ///
  /// In en, this message translates to:
  /// **'Right-to-left layout'**
  String get rightToLeft;

  /// No description provided for @continueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueAction;

  /// No description provided for @skip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skip;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @getStarted.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get getStarted;

  /// No description provided for @trackingTitle.
  ///
  /// In en, this message translates to:
  /// **'Attendance that knows where work happens'**
  String get trackingTitle;

  /// No description provided for @trackingDescription.
  ///
  /// In en, this message translates to:
  /// **'Check in with GPS and a selfie, log customer visits with photos, and let your day’s route build itself.'**
  String get trackingDescription;

  /// No description provided for @checkedIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in'**
  String get checkedIn;

  /// No description provided for @sampleCheckIn.
  ///
  /// In en, this message translates to:
  /// **'09:02 AM · Head Office'**
  String get sampleCheckIn;

  /// No description provided for @sampleDistance.
  ///
  /// In en, this message translates to:
  /// **'18.4 km'**
  String get sampleDistance;

  /// No description provided for @trackedToday.
  ///
  /// In en, this message translates to:
  /// **'Tracked today'**
  String get trackedToday;

  /// No description provided for @requestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave, expenses & approvals in your pocket'**
  String get requestsTitle;

  /// No description provided for @requestsDescription.
  ///
  /// In en, this message translates to:
  /// **'Apply for leave, claim travel expenses with a photo of the receipt, and track every approval in real time.'**
  String get requestsDescription;

  /// No description provided for @casualLeave.
  ///
  /// In en, this message translates to:
  /// **'Casual leave'**
  String get casualLeave;

  /// No description provided for @sampleLeaveDates.
  ///
  /// In en, this message translates to:
  /// **'14–16 Dec · 3 days'**
  String get sampleLeaveDates;

  /// No description provided for @rajaMistry.
  ///
  /// In en, this message translates to:
  /// **'Raja Mistry'**
  String get rajaMistry;

  /// No description provided for @approved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get approved;

  /// No description provided for @travelClaim.
  ///
  /// In en, this message translates to:
  /// **'Travel claim'**
  String get travelClaim;

  /// No description provided for @receiptAttached.
  ///
  /// In en, this message translates to:
  /// **'Receipt attached'**
  String get receiptAttached;

  /// No description provided for @sampleTravelAmount.
  ///
  /// In en, this message translates to:
  /// **'₹1,240.00'**
  String get sampleTravelAmount;

  /// No description provided for @pendingReview.
  ///
  /// In en, this message translates to:
  /// **'Pending review'**
  String get pendingReview;

  /// No description provided for @approvalsWaiting.
  ///
  /// In en, this message translates to:
  /// **'3 approvals waiting'**
  String get approvalsWaiting;

  /// No description provided for @offlineTitle.
  ///
  /// In en, this message translates to:
  /// **'Works even without network'**
  String get offlineTitle;

  /// No description provided for @offlineDescription.
  ///
  /// In en, this message translates to:
  /// **'Out of coverage? Attendance, route and visits are saved on your phone and sync automatically when you’re back online.'**
  String get offlineDescription;

  /// No description provided for @noNetwork.
  ///
  /// In en, this message translates to:
  /// **'No network'**
  String get noNetwork;

  /// No description provided for @trackingOffline.
  ///
  /// In en, this message translates to:
  /// **'Tracking continues offline'**
  String get trackingOffline;

  /// No description provided for @sampleOffline.
  ///
  /// In en, this message translates to:
  /// **'40 points · 1 visit saved'**
  String get sampleOffline;

  /// No description provided for @queued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get queued;

  /// No description provided for @backOnline.
  ///
  /// In en, this message translates to:
  /// **'Back online'**
  String get backOnline;

  /// No description provided for @everythingSynced.
  ///
  /// In en, this message translates to:
  /// **'Everything synced'**
  String get everythingSynced;

  /// No description provided for @noItemsPending.
  ///
  /// In en, this message translates to:
  /// **'0 items pending'**
  String get noItemsPending;

  /// No description provided for @joinTitle.
  ///
  /// In en, this message translates to:
  /// **'Join your workspace'**
  String get joinTitle;

  /// No description provided for @joinDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter the company code shared by your HR team, or scan the QR code from your joining email.'**
  String get joinDescription;

  /// No description provided for @companyCode.
  ///
  /// In en, this message translates to:
  /// **'Company code'**
  String get companyCode;

  /// No description provided for @companyCodePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Enter company code'**
  String get companyCodePlaceholder;

  /// No description provided for @codeHint.
  ///
  /// In en, this message translates to:
  /// **'Codes are not case-sensitive'**
  String get codeHint;

  /// No description provided for @or.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get or;

  /// No description provided for @scanCode.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scanCode;

  /// No description provided for @invalidCode.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t find this code. Check the spelling or ask your HR team.'**
  String get invalidCode;

  /// No description provided for @lookupUnavailable.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t check the code. Try again.'**
  String get lookupUnavailable;

  /// No description provided for @checkingCode.
  ///
  /// In en, this message translates to:
  /// **'Checking company code…'**
  String get checkingCode;

  /// No description provided for @qrInstruction.
  ///
  /// In en, this message translates to:
  /// **'Point your camera at the workspace QR code.'**
  String get qrInstruction;

  /// No description provided for @cameraDenied.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access in your device settings, or enter the company code.'**
  String get cameraDenied;

  /// No description provided for @cameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Camera scanning is unavailable on this device. You can enter the company code.'**
  String get cameraUnavailable;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @checkingAccess.
  ///
  /// In en, this message translates to:
  /// **'Checking your workspace access…'**
  String get checkingAccess;

  /// No description provided for @workspaceDenied.
  ///
  /// In en, this message translates to:
  /// **'Your account doesn’t have access to this workspace. Ask your HR team to confirm your membership.'**
  String get workspaceDenied;

  /// No description provided for @workspaceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t verify your workspace access. Try again.'**
  String get workspaceUnavailable;

  /// No description provided for @changeWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Change workspace'**
  String get changeWorkspace;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// No description provided for @startupError.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t load your settings.'**
  String get startupError;

  /// No description provided for @saveError.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t save your selection. Try again.'**
  String get saveError;

  /// No description provided for @homeTab.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTab;

  /// No description provided for @attendanceTab.
  ///
  /// In en, this message translates to:
  /// **'Attendance'**
  String get attendanceTab;

  /// No description provided for @visitsTab.
  ///
  /// In en, this message translates to:
  /// **'Visits'**
  String get visitsTab;

  /// No description provided for @requestsTab.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get requestsTab;

  /// No description provided for @profileTab.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTab;

  /// No description provided for @tabComingSoon.
  ///
  /// In en, this message translates to:
  /// **'This section is coming soon.'**
  String get tabComingSoon;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en', 'hi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
