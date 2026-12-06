import 'dart:ui';

import 'package:clovertap_about/clover_locale.dart';
import 'package:clovertap_about/model_families.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const zh = Locale('zh', 'CN');
  const en = Locale('en');
  const ja = Locale('ja');
  const fr = Locale('fr');

  test('supported locales and explicit preferences are canonical', () {
    expect(cloverSupportedLocales, [zh, en, ja]);
    for (final locale in cloverSupportedLocales) {
      expect(
        resolveCloverLocale(locale.languageCode, [fr, ja, en, zh]),
        locale,
      );
      expect(resolveCloverLocale(locale.languageCode, []), locale);
    }
  });

  test('system, missing and unknown preferences use system order', () {
    for (final preference in [null, 'system', '', 'obsolete']) {
      expect(resolveCloverLocale(preference, [fr, ja, zh]), ja);
      expect(
        resolveCloverLocale(preference, [fr, const Locale('en', 'GB'), ja]),
        en,
      );
      expect(resolveCloverLocale(preference, [const Locale('ja', 'JP')]), ja);
      expect(resolveCloverLocale(preference, [fr]), en);
      expect(resolveCloverLocale(preference, []), en);
    }
  });

  test('all Chinese language variants resolve to Simplified Chinese', () {
    for (final locale in [
      const Locale('zh'),
      const Locale('zh', 'HK'),
      const Locale('zh', 'TW'),
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      const Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: 'Hans',
        countryCode: 'SG',
      ),
    ]) {
      expect(resolveCloverLocale('system', [fr, locale, en]), zh);
    }
  });

  test('localized display names preserve family and tool identifiers', () {
    for (final locale in cloverSupportedLocales) {
      expect(
        cloverModelFamilyName('doubao', locale),
        locale == zh ? '豆包' : 'Doubao',
      );
      expect(
        cloverModelFamilyName('hunyuan', locale),
        locale == zh ? '混元' : 'Hunyuan',
      );
      expect(cloverModelFamilyName('gpt', locale), 'GPT');
      expect(cloverModelFamilyName('custom/deployment', locale), isNull);
      expect(cloverModelFamilyName(null, locale), isNull);
    }
    expect(cloverReportedModelFamily(modelId: 'vendor/doubao-test'), 'doubao');
    expect(cloverToolModelFamily('claude-code'), 'claude');
    expect(cloverToolBrand('open-code'), 'opencode');
  });
}
