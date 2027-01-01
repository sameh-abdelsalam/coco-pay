import 'dart:ui';

/// Arabic on a phone set to Arabic, English on any other. Android 13 and later can also set it for
/// this app alone (android:localeConfig). A change starts the screens again (MainActivity has no
/// "locale" in configChanges), so nothing here listens for one.
bool get arabic => forcedArabic ?? PlatformDispatcher.instance.locale.languageCode == 'ar';

/// Set by tests only.
bool? forcedArabic;

String tr(String ar, String en) => arabic ? ar : en;

/// An amount with its currency: 1,250 ج.م or 1,250 EGP.
String pounds(String amount) => '$amount ${tr('ج.م', 'EGP')}';
