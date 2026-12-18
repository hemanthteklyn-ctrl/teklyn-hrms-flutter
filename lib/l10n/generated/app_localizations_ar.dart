// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appName => 'Teklyn HR';

  @override
  String get splashTagline =>
      'الحضور والزيارات الميدانية والموافقات —\nكلها في مكان واحد.';

  @override
  String get splashCredit => 'مدعوم من Teklyn Solutions';

  @override
  String get chooseLanguage => 'اختر لغتك';

  @override
  String languageDescription(int count) {
    return 'يمكنك تغيير اللغة في الإعدادات في أي وقت. تتوفر $count لغة.';
  }

  @override
  String get searchLanguages => 'ابحث عن لغة';

  @override
  String get suggested => 'اللغات المقترحة';

  @override
  String get allLanguages => 'جميع اللغات';

  @override
  String get noLanguages => 'لم يتم العثور على أي لغة.';

  @override
  String get india => 'الهند';

  @override
  String get rightToLeft => 'التنسيق من اليمين إلى اليسار';

  @override
  String get continueAction => 'متابعة';

  @override
  String get skip => 'تخطٍ';

  @override
  String get next => 'التالي';

  @override
  String get getStarted => 'ابدأ';

  @override
  String get trackingTitle => 'سجّل حضورك أينما تعمل';

  @override
  String get trackingDescription =>
      'سجّل حضورك بتحديد الموقع وصورة شخصية، وأضف صورًا إلى زيارات العملاء، ودع التطبيق يرسم مسار يومك.';

  @override
  String get checkedIn => 'تم تسجيل الحضور';

  @override
  String get sampleCheckIn => '09:02 ص · المكتب الرئيسي';

  @override
  String get sampleDistance => '18.4 كم';

  @override
  String get trackedToday => 'المسافة اليوم';

  @override
  String get requestsTitle => 'الإجازات والمصروفات والموافقات في جيبك';

  @override
  String get requestsDescription =>
      'قدّم طلب إجازة أو مطالبة بمصاريف السفر مع صورة الإيصال، وتابع كل موافقة لحظة بلحظة.';

  @override
  String get casualLeave => 'إجازة عارضة';

  @override
  String get sampleLeaveDates => '14–16 ديسمبر · 3 أيام';

  @override
  String get rajaMistry => 'راجا ميستري';

  @override
  String get approved => 'تمت الموافقة';

  @override
  String get travelClaim => 'مطالبة سفر';

  @override
  String get receiptAttached => 'تم إرفاق الإيصال';

  @override
  String get sampleTravelAmount => '₹1,240.00';

  @override
  String get pendingReview => 'قيد المراجعة';

  @override
  String get approvalsWaiting => '3 موافقات قيد الانتظار';

  @override
  String get offlineTitle => 'يعمل حتى بدون شبكة';

  @override
  String get offlineDescription =>
      'خارج نطاق التغطية؟ يُحفظ الحضور والمسار والزيارات على هاتفك وتتم مزامنتها تلقائيًا عند عودة الاتصال.';

  @override
  String get noNetwork => 'لا توجد شبكة';

  @override
  String get trackingOffline => 'يستمر التتبّع دون اتصال';

  @override
  String get sampleOffline => '40 نقطة · تم حفظ زيارة واحدة';

  @override
  String get queued => 'في قائمة الانتظار';

  @override
  String get backOnline => 'عاد الاتصال';

  @override
  String get everythingSynced => 'تمت مزامنة كل العناصر';

  @override
  String get noItemsPending => 'لا توجد عناصر معلّقة';

  @override
  String get joinTitle => 'انضم إلى مساحة عملك';

  @override
  String get joinDescription =>
      'أدخل رمز الشركة الذي أرسله فريق الموارد البشرية، أو امسح رمز QR من رسالة الانضمام.';

  @override
  String get companyCode => 'رمز الشركة';

  @override
  String get companyCodePlaceholder => 'أدخل رمز الشركة';

  @override
  String get codeHint => 'يمكن استخدام الأحرف الكبيرة أو الصغيرة';

  @override
  String get or => 'أو';

  @override
  String get scanCode => 'امسح رمز QR';

  @override
  String get invalidCode =>
      'لم نعثر على هذا الرمز. تحقق من كتابته أو اسأل فريق الموارد البشرية.';

  @override
  String get lookupUnavailable => 'تعذّر التحقق من الرمز. حاول مجددًا.';

  @override
  String get checkingCode => 'جارٍ التحقق من رمز الشركة…';

  @override
  String get qrInstruction => 'وجّه الكاميرا إلى رمز QR الخاص بمساحة العمل.';

  @override
  String get cameraDenied =>
      'اسمح باستخدام الكاميرا في إعدادات الجهاز أو أدخل رمز الشركة.';

  @override
  String get cameraUnavailable =>
      'لا يتوفر المسح بالكاميرا على هذا الجهاز. يمكنك إدخال رمز الشركة.';

  @override
  String get cancel => 'إلغاء';

  @override
  String get checkingAccess => 'جارٍ التحقق من صلاحية الوصول إلى مساحة العمل…';

  @override
  String get workspaceDenied =>
      'لا يملك حسابك صلاحية الوصول إلى مساحة العمل هذه. اطلب من فريق الموارد البشرية تأكيد عضويتك.';

  @override
  String get workspaceUnavailable =>
      'تعذّر التحقق من صلاحية الوصول إلى مساحة العمل. حاول مجددًا.';

  @override
  String get changeWorkspace => 'تغيير مساحة العمل';

  @override
  String get signOut => 'تسجيل الخروج';

  @override
  String get retry => 'حاول مجددًا';

  @override
  String get startupError => 'تعذّر تحميل إعداداتك.';

  @override
  String get saveError => 'تعذّر حفظ اختيارك. حاول مجددًا.';

  @override
  String get homeTab => 'الرئيسية';

  @override
  String get attendanceTab => 'الحضور';

  @override
  String get visitsTab => 'الزيارات';

  @override
  String get requestsTab => 'الطلبات';

  @override
  String get profileTab => 'الملف الشخصي';

  @override
  String get tabComingSoon => 'سيتوفر هذا القسم قريبًا.';
}
