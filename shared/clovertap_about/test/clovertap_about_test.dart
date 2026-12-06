import 'dart:convert';
import 'dart:io';

import 'package:clovertap_about/clovertap_about.dart';
import 'package:clovertap_about/clover_locale.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _defaultCatalog = 'assets/models/model-art.json';
const _packageLicensePath = 'packages/clovertap_about/assets/licenses/';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = File(
    '../../mobile/assets/models/model-art.json',
  ).readAsStringSync();
  final models = (jsonDecode(catalog)['models'] as List<dynamic>)
      .cast<Map<String, dynamic>>();

  testWidgets('about displays the shared brand, version and build', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: cloverSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: CloverAboutPage(version: '0.4.0', buildNumber: '8'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('关于三叶窗'), findsOneWidget);
    expect(find.text('三叶窗'), findsOneWidget);
    expect(find.text('CloverTap'), findsOneWidget);
    expect(find.text('版本 0.4.0 · 构建 8'), findsOneWidget);
    expect(find.textContaining('Codex'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: cloverSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: CloverAboutPage(version: '0.4.0'),
      ),
    );
    expect(find.text('版本 0.4.0'), findsOneWidget);
    expect(find.textContaining('构建'), findsNothing);
  });

  testWidgets(
    'open notices, artwork and license titles follow language changes',
    (tester) async {
      final language = ValueNotifier(const Locale('en'));
      addTearDown(language.dispose);
      final bundle = _HostAssets({_defaultCatalog: catalog});
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: bundle,
          child: ValueListenableBuilder<Locale>(
            valueListenable: language,
            builder: (_, locale, __) => MaterialApp(
              locale: locale,
              supportedLocales: cloverSupportedLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: const CloverAboutPage(version: '0.4.29', buildNumber: '40'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Version 0.4.29 · Build 40'), findsOneWidget);
      await _tapVisible(tester, find.text('Credits and licenses'));
      expect(find.text('Hunyuan'), findsOneWidget);
      expect(
        find.text('Artist · 上善无形 (original design) · ZipZipPipe (adaptation)'),
        findsOneWidget,
      );
      expect(find.text('The artist specifies CC BY-NC.'), findsOneWidget);
      language.value = const Locale('ja');
      await tester.pumpAndSettle();
      expect(find.text('クレジットとライセンス'), findsOneWidget);
      expect(find.text('OpenCode の擬人化イラスト'), findsOneWidget);
      expect(find.text('作者は CC BY-NC を指定しています。'), findsOneWidget);
      await _tapVisible(tester, find.text('Iroh 1.6.0'));
      await _tapVisible(tester, find.text('MIT ライセンス全文'));
      language.value = const Locale('zh', 'CN');
      await tester.pumpAndSettle();
      expect(find.text('MIT 许可全文'), findsOneWidget);
      final original = find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            (widget.data?.contains('Permission is hereby granted') ?? false),
      );
      await tester.runAsync(() => _waitFor(tester, original));
      expect(original, findsOneWidget);
    },
  );

  testWidgets('updated catalog credits remain visible verbatim',
      (tester) async {
    final bundle = _HostAssets({
      _defaultCatalog: jsonEncode({
        'models': [
          {
            'id': 'doubao',
            'name': 'Archive edition',
            'author': '作者 Ω',
            'usage': 'Terms revised by the artist',
          },
        ],
      }),
    });
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: bundle,
      child: const MaterialApp(
        locale: Locale('ja'),
        supportedLocales: cloverSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: CloverNoticesPage(version: '0.4.29'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Archive edition'), findsOneWidget);
    expect(find.text('作者 · 作者 Ω'), findsOneWidget);
    expect(find.text('Terms revised by the artist'), findsOneWidget);
  });

  testWidgets('all bundled credits are readable on a narrow offline screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final bundle = _HostAssets({_defaultCatalog: catalog});
    var requests = 0;
    await HttpOverrides.runZoned(
      () async {
        await _openNotices(tester, bundle, scale: 1.4);
        expect(bundle.catalogRequests, [_defaultCatalog]);
        expect(models, hasLength(15));
        for (final model in models) {
          final card = find.widgetWithText(Card, model['name'] as String);
          await tester.ensureVisible(card);
          await tester.pump();
          expect(card, findsOneWidget);
          expect(
            find.descendant(
              of: card,
              matching: find.text('作者 · ${model['author']}'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: card,
              matching: find.text(model['usage'] as String),
            ),
            findsOneWidget,
          );
        }

        final deepSeek = find.widgetWithText(Card, 'DeepSeek');
        expect(
          find.descendant(of: deepSeek, matching: find.text('许可条款')),
          findsOneWidget,
        );
        final mimo = find.widgetWithText(Card, 'MiMo');
        expect(
          find.descendant(of: mimo, matching: find.text('作者声明 CC BY-NC')),
          findsOneWidget,
        );
        final openCode = find.widgetWithText(Card, 'OpenCode 工具拟人');
        await tester.ensureVisible(openCode);
        await tester.pump();
        expect(openCode.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: openCode, matching: find.text('作者 · ZipZipPipe')),
          findsOneWidget,
        );
        expect(find.textContaining('随包角色素材用于个人非商业展示'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      createHttpClient: (_) {
        requests++;
        throw const SocketException('Offline');
      },
    );
    expect(requests, 0);
  });

  testWidgets(
    'OpenCode uses the host opener and copies a link when opening fails',
    (tester) async {
      final bundle = _HostAssets({'assets/credits/custom.json': catalog});
      final opened = <Uri>[];
      var openSucceeds = true;
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await _openNotices(
        tester,
        bundle,
        page: CloverAboutPage(
          version: '0.4.0',
          artCatalogAsset: 'assets/credits/custom.json',
          onOpenExternal: (uri) async {
            opened.add(uri);
            return openSucceeds;
          },
        ),
      );
      expect(bundle.catalogRequests, ['assets/credits/custom.json']);
      final openCode = find.widgetWithText(Card, 'OpenCode 工具拟人');
      await _tapVisible(
        tester,
        find.descendant(of: openCode, matching: find.text('原作')),
      );
      expect(
        opened.single,
        Uri.parse('https://www.bilibili.com/opus/1233069202138464289'),
      );
      expect(find.byType(AlertDialog), findsNothing);

      openSucceeds = false;
      await _tapVisible(
        tester,
        find.descendant(of: openCode, matching: find.text('作者声明')),
      );
      final url = opened.last.toString();
      expect(url, 'https://www.bilibili.com/video/BV1bARXBYEZz/');
      expect(find.widgetWithText(SelectableText, url), findsOneWidget);
      await _tapVisible(tester, find.text('复制链接'));
      expect(copied, url);
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets(
    'local release notices and the Flutter license page open from the same screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1050, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const fixture = 'Offline license for a Flutter test component';
      LicenseRegistry.addLicense(
        () => Stream.value(
          const LicenseEntryWithLineBreaks([
            'CloverTap test dependency',
          ], fixture),
        ),
      );
      var openedLocal = 0;
      await _openNotices(
        tester,
        _HostAssets({_defaultCatalog: catalog}),
        page: CloverAboutPage(
          version: '0.4.0',
          onOpenPlatformNotices: () => openedLocal++,
        ),
        theme: ThemeData(colorSchemeSeed: const Color(0xff236649)),
      );
      await _tapVisible(tester, find.text('本机发行包许可文件'));
      expect(openedLocal, 1);
      await _tapVisible(tester, find.text('Flutter 组件许可'));
      expect(find.byType(LicensePage), findsOneWidget);
      final dependency = find.widgetWithText(
        ListTile,
        'CloverTap test dependency',
      );
      await tester.runAsync(() => _waitFor(tester, dependency));
      await _tapVisible(tester, dependency);
      expect(find.textContaining(fixture, findRichText: true), findsOneWidget);
    },
  );

  testWidgets('Iroh license pages read the bundled files offline', (
    tester,
  ) async {
    final bundle = _HostAssets({_defaultCatalog: catalog});
    await _openNotices(tester, bundle);
    expect(find.text('本机发行包许可文件'), findsNothing);
    expect(find.textContaining('MIT OR Apache-2.0'), findsOneWidget);
    await _tapVisible(tester, find.text('Iroh 1.6.0'));
    const licenses = [
      ('MIT 许可全文', 'iroh-LICENSE-MIT.txt', 'Permission is hereby granted'),
      (
        'Apache-2.0 许可全文',
        'iroh-LICENSE-APACHE.txt',
        'Version 2.0, January 2004',
      ),
      (
        'Iroh NOTICE（BSD 3-Clause）',
        'iroh-NOTICE.txt',
        'Copyright (c) 2020 Tailscale Inc & AUTHORS.',
      ),
    ];
    for (final (title, file, phrase) in licenses) {
      await _tapVisible(tester, find.text(title));
      final contents = find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            (widget.data?.contains(phrase) ?? false),
      );
      await tester.runAsync(() => _waitFor(tester, contents));
      expect(contents, findsOneWidget);
      expect(bundle.licenseRequests, contains('$_packageLicensePath$file'));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'a missing catalog leaves software licenses and verified OpenCode credits readable',
    (tester) async {
      await _openNotices(tester, _HostAssets({}));
      expect(find.text('无法读取随包模型图鉴资料。'), findsOneWidget);
      expect(find.text('Flutter 组件许可'), findsOneWidget);
      expect(find.text('OpenCode 工具拟人'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _HostAssets extends CachingAssetBundle {
  _HostAssets(this.catalogs);

  final Map<String, String> catalogs;
  final catalogRequests = <String>[];
  final licenseRequests = <String>[];

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (key.startsWith(_packageLicensePath)) {
      licenseRequests.add(key);
      final assets = (await AssetManifest.loadFromAssetBundle(
        rootBundle,
      ))
          .listAssets();
      if (assets.contains(key)) return rootBundle.loadString(key, cache: cache);
      // The library package itself has unprefixed assets when its tests are the app.
      return rootBundle.loadString(
        'assets/licenses/${key.substring(_packageLicensePath.length)}',
        cache: cache,
      );
    }
    catalogRequests.add(key);
    final catalog = catalogs[key];
    if (catalog != null) return catalog;
    throw FlutterError('Fixture has no $key');
  }
}

Future<void> _openNotices(
  WidgetTester tester,
  _HostAssets bundle, {
  CloverAboutPage page = const CloverAboutPage(version: '0.4.0'),
  ThemeData? theme,
  double scale = 1,
}) async {
  await tester.pumpWidget(
    DefaultAssetBundle(
      bundle: bundle,
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: cloverSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme,
        home: page,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _tapVisible(tester, find.text('版权、素材与许可'));
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final watch = Stopwatch()..start();
  while (
      finder.evaluate().isEmpty && watch.elapsed < const Duration(seconds: 3)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump();
  }
}
