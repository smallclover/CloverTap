import 'dart:ui' show Locale;

/// Canonical UI locales shared by the Android and Windows apps.
const List<Locale> cloverSupportedLocales = [
  Locale('zh', 'CN'),
  Locale('en'),
  Locale('ja'),
];

Locale? _supportedLanguage(String? languageCode) {
  for (final supported in cloverSupportedLocales) {
    if (supported.languageCode == languageCode) return supported;
  }
  return null;
}

/// Resolves a saved preference, or follows the system's ordered language list.
/// Missing, unknown and `system` preferences all follow the system.
Locale resolveCloverLocale(String? preference, Iterable<Locale> systemLocales) {
  final selected = _supportedLanguage(preference);
  if (selected != null) return selected;
  for (final locale in systemLocales) {
    final supported = _supportedLanguage(locale.languageCode);
    if (supported != null) return supported;
  }
  return const Locale('en');
}
