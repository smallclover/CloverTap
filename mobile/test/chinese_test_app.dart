import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// The pre-localization widget fixtures exercise the Simplified Chinese UI.
class ChineseTestApp extends MaterialApp {
  const ChineseTestApp({super.key, super.theme, super.home, super.builder})
      : super(
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates);
}
