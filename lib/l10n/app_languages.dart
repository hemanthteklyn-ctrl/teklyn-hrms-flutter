import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'generated/app_localizations.dart';

class AppLanguage {
  const AppLanguage(this.code, this.name, this.nativeName);

  final String code;
  final String name;
  final String nativeName;

  Locale get locale => Locale(code);
}

const appLanguages = [
  AppLanguage('en', 'English', 'English (India)'),
  AppLanguage('hi', 'Hindi', 'हिन्दी'),
  AppLanguage('gu', 'Gujarati', 'ગુજરાતી'),
  AppLanguage('mr', 'Marathi', 'मराठी'),
  AppLanguage('ar', 'Arabic', 'العربية'),
  AppLanguage('es', 'Spanish', 'Español'),
  AppLanguage('fr', 'French', 'Français'),
  AppLanguage('bn', 'Bengali', 'বাংলা'),
  AppLanguage('zh', 'Chinese', '中文'),
  AppLanguage('nl', 'Dutch', 'Nederlands'),
  AppLanguage('de', 'German', 'Deutsch'),
  AppLanguage('id', 'Indonesian', 'Bahasa Indonesia'),
  AppLanguage('it', 'Italian', 'Italiano'),
  AppLanguage('ja', 'Japanese', '日本語'),
  AppLanguage('kn', 'Kannada', 'ಕನ್ನಡ'),
  AppLanguage('ko', 'Korean', '한국어'),
  AppLanguage('ms', 'Malay', 'Bahasa Melayu'),
  AppLanguage('ml', 'Malayalam', 'മലയാളം'),
  AppLanguage('pt', 'Portuguese', 'Português'),
  AppLanguage('pa', 'Punjabi', 'ਪੰਜਾਬੀ'),
  AppLanguage('ta', 'Tamil', 'தமிழ்'),
  AppLanguage('te', 'Telugu', 'తెలుగు'),
  AppLanguage('th', 'Thai', 'ไทย'),
  AppLanguage('ur', 'Urdu', 'اردو'),
  AppLanguage('vi', 'Vietnamese', 'Tiếng Việt'),
];

/// Keeps Flutter's selected locale, formatting and direction for every option.
/// App copy defaults to the English ARB until a translation is added.
class AppCopyDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppCopyDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppLocalizations> load(Locale locale) {
    final delegate = AppLocalizations.delegate;
    final language = delegate.isSupported(locale) ? locale : const Locale('en');
    return SynchronousFuture(lookupAppLocalizations(language));
  }

  @override
  bool shouldReload(AppCopyDelegate old) => false;
}
