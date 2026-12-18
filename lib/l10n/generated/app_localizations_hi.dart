// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get appName => 'Teklyn HR';

  @override
  String get splashTagline =>
      'उपस्थिति, फ़ील्ड विज़िट और मंज़ूरियाँ —\nसब एक जगह।';

  @override
  String get splashCredit => 'Teklyn Solutions द्वारा संचालित';

  @override
  String get chooseLanguage => 'अपनी भाषा चुनें';

  @override
  String languageDescription(int count) {
    return 'आप सेटिंग्स में इसे कभी भी बदल सकते हैं। $count भाषाएँ उपलब्ध हैं।';
  }

  @override
  String get searchLanguages => 'भाषाएँ खोजें';

  @override
  String get suggested => 'सुझाई गई भाषाएँ';

  @override
  String get allLanguages => 'सभी भाषाएँ';

  @override
  String get noLanguages => 'कोई भाषा नहीं मिली।';

  @override
  String get india => 'भारत';

  @override
  String get rightToLeft => 'दाएँ से बाएँ लेआउट';

  @override
  String get continueAction => 'जारी रखें';

  @override
  String get skip => 'छोड़ें';

  @override
  String get next => 'आगे';

  @override
  String get getStarted => 'शुरू करें';

  @override
  String get trackingTitle => 'जहाँ काम हो, वहीं उपस्थिति दर्ज करें';

  @override
  String get trackingDescription =>
      'GPS और सेल्फ़ी से चेक इन करें, फ़ोटो के साथ ग्राहक विज़िट दर्ज करें और अपने दिन का रूट अपने आप बनाएँ।';

  @override
  String get checkedIn => 'चेक इन हो गया';

  @override
  String get sampleCheckIn => 'सुबह 09:02 · मुख्य कार्यालय';

  @override
  String get sampleDistance => '18.4 किमी';

  @override
  String get trackedToday => 'आज की दूरी';

  @override
  String get requestsTitle => 'छुट्टियाँ, खर्च और मंज़ूरियाँ आपकी जेब में';

  @override
  String get requestsDescription =>
      'छुट्टी के लिए आवेदन करें, रसीद की फ़ोटो से यात्रा खर्च का दावा करें और हर मंज़ूरी की स्थिति देखें।';

  @override
  String get casualLeave => 'आकस्मिक छुट्टी';

  @override
  String get sampleLeaveDates => '14–16 दिसंबर · 3 दिन';

  @override
  String get rajaMistry => 'राजा मिस्त्री';

  @override
  String get approved => 'मंज़ूर';

  @override
  String get travelClaim => 'यात्रा खर्च का दावा';

  @override
  String get receiptAttached => 'रसीद संलग्न है';

  @override
  String get sampleTravelAmount => '₹1,240.00';

  @override
  String get pendingReview => 'समीक्षा बाकी';

  @override
  String get approvalsWaiting => '3 मंज़ूरियाँ बाकी';

  @override
  String get offlineTitle => 'नेटवर्क के बिना भी काम करता है';

  @override
  String get offlineDescription =>
      'नेटवर्क नहीं है? उपस्थिति, रूट और विज़िट आपके फ़ोन पर सेव होते हैं और ऑनलाइन होते ही सिंक हो जाते हैं।';

  @override
  String get noNetwork => 'नेटवर्क नहीं है';

  @override
  String get trackingOffline => 'ट्रैकिंग ऑफ़लाइन जारी है';

  @override
  String get sampleOffline => '40 पॉइंट · 1 विज़िट सेव';

  @override
  String get queued => 'कतार में';

  @override
  String get backOnline => 'फिर से ऑनलाइन';

  @override
  String get everythingSynced => 'सब सिंक हो गया';

  @override
  String get noItemsPending => '0 आइटम बाकी';

  @override
  String get joinTitle => 'अपने कार्यस्थल से जुड़ें';

  @override
  String get joinDescription =>
      'अपनी HR टीम का कंपनी कोड डालें या जॉइनिंग ईमेल में दिया QR कोड स्कैन करें।';

  @override
  String get companyCode => 'कंपनी कोड';

  @override
  String get companyCodePlaceholder => 'कंपनी कोड डालें';

  @override
  String get codeHint => 'बड़े या छोटे अक्षर इस्तेमाल कर सकते हैं';

  @override
  String get or => 'या';

  @override
  String get scanCode => 'QR कोड स्कैन करें';

  @override
  String get invalidCode =>
      'यह कोड नहीं मिला। वर्तनी जाँचें या अपनी HR टीम से पूछें।';

  @override
  String get lookupUnavailable => 'कोड की जाँच नहीं हो सकी। फिर कोशिश करें।';

  @override
  String get checkingCode => 'कंपनी कोड की जाँच हो रही है…';

  @override
  String get qrInstruction => 'कैमरे को कार्यस्थल के QR कोड की ओर करें।';

  @override
  String get cameraDenied =>
      'डिवाइस सेटिंग्स में कैमरे की अनुमति दें या कंपनी कोड डालें।';

  @override
  String get cameraUnavailable =>
      'इस डिवाइस पर कैमरा स्कैन उपलब्ध नहीं है। आप कंपनी कोड डाल सकते हैं।';

  @override
  String get cancel => 'रद्द करें';

  @override
  String get checkingAccess => 'कार्यस्थल की पहुँच की जाँच हो रही है…';

  @override
  String get workspaceDenied =>
      'इस खाते को इस कार्यस्थल की पहुँच नहीं है। अपनी HR टीम से सदस्यता की पुष्टि करें।';

  @override
  String get workspaceUnavailable =>
      'कार्यस्थल की पहुँच की पुष्टि नहीं हो सकी। फिर कोशिश करें।';

  @override
  String get changeWorkspace => 'कार्यस्थल बदलें';

  @override
  String get signOut => 'साइन आउट';

  @override
  String get retry => 'फिर कोशिश करें';

  @override
  String get startupError => 'सेटिंग्स लोड नहीं हो सकीं।';

  @override
  String get saveError => 'आपका चयन सेव नहीं हो सका। फिर कोशिश करें।';

  @override
  String get homeTab => 'होम';

  @override
  String get attendanceTab => 'उपस्थिति';

  @override
  String get visitsTab => 'विज़िट';

  @override
  String get requestsTab => 'अनुरोध';

  @override
  String get profileTab => 'प्रोफ़ाइल';

  @override
  String get tabComingSoon => 'यह सेक्शन जल्द उपलब्ध होगा।';
}
