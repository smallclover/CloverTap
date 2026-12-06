import 'package:clovertap_about/app_icon_setting.dart';
import 'package:clovertap_about/clover_locale.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'the icon picker follows the system while open and keeps its native value',
      (tester) async {
    const channel = MethodChannel('clover/icon-test');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getDarkIcon') return false;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearLocalesTestValue);
    platform.localesTestValue = [const Locale('fr'), const Locale('ja', 'JP')];
    final changes = <bool>[];
    await tester.pumpWidget(MaterialApp(
      supportedLocales: cloverSupportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      localeListResolutionCallback: (locales, _) =>
          resolveCloverLocale('system', locales ?? const []),
      home: Scaffold(body: Builder(builder: (context) {
        final scope = switch (Localizations.localeOf(context).languageCode) {
          'ja' => 'ホーム画面',
          'zh' => '手机桌面',
          _ => 'Home screen',
        };
        return AppIconSetting(
          channel: channel,
          scope: scope,
          onChanged: changes.add,
          previewAssetPrefix: 'assets/icons/',
        );
      })),
    ));
    await tester.pumpAndSettle();
    expect(find.text('白背景 · ホーム画面'), findsOneWidget);
    await tester.tap(find.text('アプリアイコン'));
    await tester.pumpAndSettle();
    expect(find.text('黒背景'), findsOneWidget);
    platform.localesTestValue = [const Locale('fr')];
    await tester.pumpAndSettle();
    expect(find.text('White background · Home screen'), findsOneWidget);
    await tester.tap(find.text('Black background'));
    await tester.pumpAndSettle();
    expect(find.text('Black background · Home screen'), findsOneWidget);
    platform.localesTestValue = [const Locale('zh', 'TW')];
    await tester.pumpAndSettle();
    expect(find.text('黑底 · 手机桌面'), findsOneWidget);
    expect(changes, [false, true]);
    expect(calls.map((call) => call.method), ['getDarkIcon', 'setDarkIcon']);
    expect(calls.last.arguments, true);
    expect(tester.takeException(), isNull);
  });
}
