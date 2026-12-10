import '../chinese_test_app.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:convert';

import 'package:agent_monitor/model_art/model_art.dart';
import 'package:agent_monitor/model_families.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _gpt = 'assets/models/gpt.jpg';
const _claude = 'assets/models/claude.jpg';
const _deepseek = 'assets/models/deepseek.jpg';
const _opencode = 'assets/models/tool-opencode-zipzippipe';
const _gptPortrait = 'assets/models/gpt-tool-portrait.png';
const _claudePortrait = 'assets/models/claude-tool-portrait.png';
const _deepseekPortrait = 'assets/models/deepseek-tool-portrait.png';
const _openCodePortrait = 'assets/models/opencode-tool-portrait.png';
const _geminiPortrait = 'assets/models/gemini-tool-portrait.png';
const _kimiPortrait = 'assets/models/kimi-tool-portrait.png';
const _qwenPortrait = 'assets/models/qwen-tool-portrait.png';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fixed family lookup accepts explicit tool IDs and aliases', () {
    const expected = {
      'codex': 'gpt',
      'Codex CLI': 'gpt',
      'OpenAI_Codex': 'gpt',
      'claude': 'claude',
      'claude-code': 'claude',
      'claude_code': 'claude',
      'claudecode': 'claude',
      ' Claude Code ': 'claude',
      'gemini-cli': 'gemini',
      'Kimi Code': 'kimi',
      'qwen_code': 'qwen',
      'deepseek-harness': 'deepseek',
      'antigravity': null,
      'opencode': null,
      'gpt': 'gpt',
      'g-l-m': null,
      'glm-wrapper': null,
      'grok-model-router': null,
      'codex-wrapper': null,
    };
    for (final entry in expected.entries) {
      expect(cloverToolModelFamily(entry.key), entry.value, reason: entry.key);
    }
  });

  testWidgets('fixed family cards keep their full head and shoulders offline', (
    tester,
  ) async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    rootBundle.evict('assets/models/model-art.json');
    var networkRequests = 0;

    await HttpOverrides.runZoned(
      () async {
        for (final (toolId, asset, headline, changingModel) in [
          ('codex', _gptPortrait, 'GPT · 白发龙角、龙翼', 'claude-sonnet'),
          ('claude_code', _claudePortrait, 'Claude · 橙色长发、花饰与书', 'gpt-5.4'),
          (
            'deepseek-harness',
            _deepseekPortrait,
            'DeepSeek · 蓝发鲸尾、深蓝女仆装',
            'gpt-5.4',
          ),
        ]) {
          await _render(tester, _toolCard(toolId: toolId, modelId: null));
          expect(find.text('模型未报告'), findsOneWidget);
          final image = tester.widget<Image>(find.byType(Image));
          expect(_assetOf(image), asset);
          expect(image.semanticLabel, headline);

          _expectWholePortrait(tester, const Size(168, 94));

          await _render(
            tester,
            _toolCard(
              toolId: toolId,
              modelId: changingModel,
              size: const Size(320, 112),
            ),
          );
          expect(find.text(changingModel), findsOneWidget);
          expect(_assetOf(tester.widget<Image>(find.byType(Image))), asset);
          _expectWholePortrait(tester, const Size(320, 112));
        }
      },
      createHttpClient: (_) {
        networkRequests++;
        throw const SocketException('Offline first launch');
      },
    );
    expect(networkRequests, 0);
  });

  for (final (tool, family, asset, portrait, name) in [
    ('codex', 'gpt', _gpt, _gptPortrait, 'GPT'),
    ('claude-code', 'claude', _claude, _claudePortrait, 'Claude'),
  ]) {
    testWidgets(
      '$tool crop, avatar, full artwork and gallery use the same source',
      (tester) async {
        const launcher = MethodChannel('plugins.flutter.io/url_launcher');
        final messenger = tester.binding.defaultBinaryMessenger;
        final opened = <String>[];
        messenger.setMockMethodCallHandler(launcher, (call) async {
          opened.add(call.arguments['url'] as String);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

        await _render(tester, _toolCard(toolId: tool, modelId: null));
        final card = tester.widget<Image>(find.byType(Image));
        expect(_assetOf(card), portrait);

        await _render(
          tester,
          ChineseTestApp(
            home: Scaffold(
              body: Center(child: CloverModelAvatar(family: family, size: 42)),
            ),
          ),
        );
        expect(_assetOf(tester.widget<Image>(find.byType(Image))), asset);

        await _render(
          tester,
          ChineseTestApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CloverToolArtwork(toolId: tool, compact: false),
              ),
            ),
          ),
        );
        final full = tester.widget<Image>(find.byType(Image));
        expect(_assetOf(full), asset);
        expect(full.fit, BoxFit.contain);
        expect(full.semanticLabel, '${name}全身立绘');
        expect(find.text('作者 · ZipZipPipe'), findsOneWidget);
        await tester.tap(find.text('原作'));
        await tester.pump();
        await tester.tap(find.text('作者声明'));
        await tester.pump();

        final featured = find.byKey(ValueKey('gallery-hero-artwork-$family'));
        await _render(
          tester,
          ChineseTestApp(home: CloverGallery(initialFamily: family)),
          match: find.descendant(of: featured, matching: _decoded),
        );
        expect(_assetOf(tester.widget<Image>(featured)),
            'assets/character_art/$family-close.png');
        expect(find.textContaining('ZipZipPipe'), findsNothing);
        final source = find.text('查看原作');
        expect(source, findsNothing);
        await tester.tap(find.byKey(const ValueKey('gallery-profile')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('gallery-open-artwork')));
        await tester.pumpAndSettle();
        final fullImage = find.byWidgetPredicate(
          (widget) => widget is Image && widget.semanticLabel == '${name}大图',
        );
        expect(_assetOf(tester.widget<Image>(fullImage)), asset);
        expect(find.textContaining('ZipZipPipe'), findsNothing);
        await tester.tap(find.text('个人资料'));
        await tester.pumpAndSettle();
        expect(find.text('ZipZipPipe'), findsOneWidget);
        await tester.ensureVisible(source);
        await tester.pumpAndSettle();
        await tester.tap(source);
        await tester.pump();
        expect(opened, [
          'https://www.pixiv.net/artworks/148186519',
          'https://www.bilibili.com/video/BV1bARXBYEZz/',
          'https://www.pixiv.net/artworks/148186519',
        ]);
      },
    );
  }

  testWidgets('wallet keeps enough source pixels at high display densities',
      (tester) async {
    final art = find.byKey(const ValueKey('wallet-character-claude'));
    const nativeWidth = 1536;
    for (final density in [2.0, 4.0, 6.0]) {
      await _render(
        tester,
        ChineseTestApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(devicePixelRatio: density),
            child: child!,
          ),
          home: const Center(
              child: SizedBox(
            width: 180,
            height: 137,
            child: CloverToolBackdrop(toolId: 'claude', walletCard: true),
          )),
        ),
        match: find.descendant(of: art, matching: _decoded),
      );
      final provider = tester.widget<Image>(art).image;
      final requiredWidth = (tester.getSize(art).width * density).ceil();
      if (requiredWidth < nativeWidth) {
        expect((provider as ResizeImage).width, requiredWidth);
        if (density == 4) expect(requiredWidth, greaterThan(1024));
      } else {
        expect(provider, isA<AssetImage>());
      }
    }
  });

  testWidgets('DeepSeek gallery keeps the original full-height artwork', (
    tester,
  ) async {
    final featured = find.byKey(
      const ValueKey('gallery-hero-artwork-deepseek'),
    );
    await _render(
      tester,
      const ChineseTestApp(home: CloverGallery(initialFamily: 'deepseek')),
      match: find.descendant(of: featured, matching: _decoded),
    );
    expect(_assetOf(tester.widget<Image>(featured)),
        'assets/character_art/deepseek-close.png');
    expect(find.text('许可条款'), findsNothing);
    expect(find.text('作者声明'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('gallery-profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gallery-open-artwork')));
    await tester.pumpAndSettle();
    final image = find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == 'DeepSeek大图',
    );
    expect(_assetOf(tester.widget<Image>(image)), _deepseek);
    expect(find.text('CC BY-NC-SA 4.0'), findsNothing);
    await tester.tap(find.text('个人资料'));
    await tester.pumpAndSettle();
    expect(find.textContaining('上善无形'), findsOneWidget);
    expect(find.textContaining('ZipZipPipe'), findsOneWidget);
    expect(find.text('查看原作'), findsOneWidget);
    expect(find.text('CC BY-NC-SA 4.0'), findsOneWidget);
    final lore = find.text('人物设定');
    await tester.ensureVisible(lore);
    await tester.pumpAndSettle();
    await tester.tap(lore);
    await tester.pumpAndSettle();
    expect(find.text('趣闻'), findsOneWidget);
    expect(find.text('许可条款'), findsOneWidget);
  });

  testWidgets('OpenCode selects its existing tool artwork independently', (
    tester,
  ) async {
    await _render(tester, _toolCard(toolId: 'opencode', modelId: 'gpt-5.4'));
    expect(
      _assetOf(tester.widget<Image>(find.byType(Image))),
      _openCodePortrait,
    );
    await _render(
      tester,
      const ChineseTestApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CloverToolArtwork(toolId: 'opencode', compact: false),
          ),
        ),
      ),
    );
    expect(
      _assetOf(tester.widget<Image>(find.byType(Image))),
      '$_opencode.jpg',
    );
    expect(find.text('作者 · ZipZipPipe'), findsOneWidget);
    expect(find.text('作者声明'), findsOneWidget);
  });

  testWidgets('an unlisted tool uses a terminal without a model image', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ChineseTestApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 168,
                height: 94,
                child: CloverToolArtwork(toolId: 'custom-runner'),
              ),
              CloverToolArtwork(toolId: 'my-tool', compact: false),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.terminal_rounded), findsOneWidget);
    expect(find.text('代班终端'), findsOneWidget);
  });

  testWidgets('tool backdrops share the transparent art behind controls', (
    tester,
  ) async {
    for (final (toolId, asset) in [
      ('codex', _gptPortrait),
      ('claude-code', _claudePortrait),
      ('deepseek-harness', _deepseekPortrait),
      ('opencode', _openCodePortrait),
      ('gemini-cli', _geminiPortrait),
      ('kimi-code', _kimiPortrait),
      ('qwen-code', _qwenPortrait),
    ]) {
      var pressed = false;
      await _render(
        tester,
        ChineseTestApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 240,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xffe2f2e8)),
                  CloverToolBackdrop(toolId: toolId),
                  Align(
                    alignment: Alignment.topLeft,
                    child: TextButton(
                      onPressed: () => pressed = true,
                      child: const Text('Host title'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final backdrop = find.byType(CloverToolBackdrop);
      final layer = find.descendant(of: backdrop, matching: find.byType(Image));
      final image = tester.widget<Image>(layer);
      expect(_assetOf(image), asset);
      expect(image.alignment, Alignment.bottomRight);
      expect(image.fit, BoxFit.contain);
      expect(image.excludeFromSemantics, isTrue);
      expect(
        find.descendant(of: backdrop, matching: find.byType(Text)),
        findsNothing,
      );
      await tester.tap(find.text('Host title'));
      expect(pressed, isTrue);
    }
  });

  testWidgets('canonical tool IDs display each verified portrait offline', (
    tester,
  ) async {
    final manifest = await tester.runAsync(
      () => rootBundle.loadString('assets/models/model-art.json'),
    );
    final data = jsonDecode(manifest!) as Map;
    final models = (data['models'] as List).cast<Map>();
    expect(
      models.map((model) => model['id']).toSet(),
      cloverModelFamilyNames.keys.toSet(),
    );
    for (final model in models) {
      final id = model['id'] as String;
      expect(cloverToolModelFamily(id), id);
      final file = model['toolPortraitAsset'] ?? model['avatarAsset'];
      expect(file, isNotNull, reason: id);
      for (final artwork in [
        CloverToolArtwork(toolId: id),
        CloverToolBackdrop(toolId: id),
      ]) {
        await _render(
          tester,
          ChineseTestApp(
            home: Center(
              child: SizedBox(width: 210, height: 142, child: artwork),
            ),
          ),
        );
        final image = tester.widget<Image>(find.byType(Image));
        expect(_assetOf(image), 'assets/models/$file', reason: id);
        expect(image.fit, BoxFit.contain, reason: id);
        if (id == 'doubao') {
          expect(_assetOf(image), 'assets/models/doubao.png');
          expect(tester.getSize(_decoded), const Size.square(72));
        }
      }
    }
  });

  testWidgets('a missing portrait leaves the gallery artwork in the gallery', (
    tester,
  ) async {
    final manifest = await tester.runAsync(
      () => rootBundle.loadString('assets/models/model-art.json'),
    );
    for (final portrait in [null, 'unavailable-portrait.png']) {
      final data = jsonDecode(manifest!) as Map<String, dynamic>;
      final gemini = (data['models'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .singleWhere((work) => work['id'] == 'gemini');
      gemini['toolPortraitAsset'] = portrait;
      await _render(
        tester,
        DefaultAssetBundle(
          bundle: _ToolTestBundle(jsonEncode(data)),
          child: const ChineseTestApp(
            home: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    width: 180,
                    height: 120,
                    child: CloverToolArtwork(toolId: 'gemini-cli'),
                  ),
                  SizedBox(
                    width: 180,
                    height: 200,
                    child: CloverToolBackdrop(toolId: 'gemini-cli'),
                  ),
                ],
              ),
            ),
          ),
        ),
        match: find.byIcon(Icons.terminal_rounded),
      );
      expect(_decoded, findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image && _assetOf(widget) == 'assets/models/gemini.jpg',
        ),
        findsNothing,
      );
    }
  });

  testWidgets('an unlisted tool leaves the detail backdrop empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ChineseTestApp(home: CloverToolBackdrop(toolId: 'unlisted')),
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('Codex wallet animates only the GPT art with motion enabled', (
    tester,
  ) async {
    const idle = 'assets/models/gpt-tool-idle.webp';
    for (final (family, animate, reduced, asset) in [
      ('gpt', true, false, idle),
      ('gpt', true, true, _gptPortrait),
      ('gpt', false, false, _gptPortrait),
      ('claude', true, false, _claudePortrait),
    ]) {
      final expectedImage = asset == idle
          ? find.byKey(const ValueKey(idle))
          : find.byWidgetPredicate(
              (widget) => widget is Image && _assetOf(widget) == asset,
            );
      await _render(
        tester,
        ChineseTestApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: CloverToolBackdrop(toolId: family, animateCodex: animate),
          ),
        ),
        match: expectedImage,
      );
      expect(
        asset == idle
            ? tester.widget<RawImage>(expectedImage).fit
            : tester.widget<Image>(expectedImage).fit,
        BoxFit.contain,
      );
      if (asset != idle) {
        expect(find.byKey(const ValueKey(idle)), findsNothing);
      }
    }
  });

  testWidgets(
    'all wallet portraits decode locally and respect reduced motion',
    (tester) async {
      final sources = [...cloverModelFamilyNames.keys, 'opencode'];
      for (final id in sources) {
        Widget wallet(bool reduced) => ChineseTestApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: Center(
                  child: SizedBox(
                    width: 200,
                    height: 130,
                    child: CloverToolBackdrop(
                      toolId: id,
                      animatePortrait: true,
                      fallbackToTerminal: true,
                      softenWalletCrop: true,
                    ),
                  ),
                ),
              ),
            );
        if (const {'gpt', 'claude', 'qwen'}.contains(id)) {
          final base = _imageAsset('assets/models/$id-atlas-image.webp');
          final half = find.byKey(const ValueKey('station-portrait-half'));
          final shut = find.byKey(const ValueKey('station-portrait-shut'));
          await _render(tester, wallet(false), match: base);
          expect(
            find.descendant(
              of: half,
              matching: _imageAsset('assets/models/$id-atlas-half.webp'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: shut,
              matching: _imageAsset('assets/models/$id-atlas-shut.webp'),
            ),
            findsOneWidget,
          );
          double opacity(Finder layer) =>
              tester.widget<FadeTransition>(layer).opacity.value;
          expect(opacity(half), 0, reason: id);
          expect(opacity(shut), 0, reason: id);
          await tester.tap(find.byType(CloverStationPortrait));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 240));
          expect(opacity(half), closeTo(1, .001), reason: id);
          await tester.pump(const Duration(milliseconds: 40));
          expect(opacity(shut), closeTo(1, .001), reason: id);
          await tester.pump(const Duration(milliseconds: 520));
          expect(opacity(half), 0, reason: id);
          expect(opacity(shut), 0, reason: id);
          await _render(tester, wallet(true), match: base);
          expect(half, findsNothing, reason: id);
          expect(shut, findsNothing, reason: id);
          continue;
        }
        final idle = 'assets/models/$id-tool-idle.webp';
        final idleWidget = find.byKey(ValueKey(idle));
        await _render(tester, wallet(false), match: idleWidget);
        if (id == 'doubao') {
          expect(tester.getSize(idleWidget), const Size.square(72));
        }
        if (id == 'grok') {
          expect(
            find.ancestor(of: idleWidget, matching: find.byType(ShaderMask)),
            findsOneWidget,
          );
        }
        await tester.runAsync(() async {
          final bytes = await rootBundle.load(idle);
          final codec = await ui.instantiateImageCodec(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
          try {
            expect(codec.frameCount, greaterThan(2), reason: id);
            final first = await codec.getNextFrame();
            first.image.dispose();
          } finally {
            codec.dispose();
          }
        });
        await _render(tester, wallet(true));
        expect(idleWidget, findsNothing, reason: id);
      }
    },
  );

  testWidgets(
    'the terminal shares the wallet cutout and respects reduced motion',
    (tester) async {
      const asset = 'assets/models/terminal-device-portrait.webp';
      final cutout = find.byWidgetPredicate(
        (widget) => widget is Image && _assetOf(widget) == asset,
      );
      await _render(
        tester,
        const ChineseTestApp(
          home: Center(
            child: SizedBox(
              width: 200,
              height: 130,
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: CloverToolBackdrop(
                  toolId: '',
                  animatePortrait: true,
                  fallbackToTerminal: true,
                  softenWalletCrop: true,
                ),
              ),
            ),
          ),
        ),
        match: cutout,
      );
      expect(tester.widget<Image>(cutout).alignment, Alignment.bottomRight);
      const animated = ValueKey('assets/models/terminal-tool-idle.webp');
      expect(find.byKey(animated), findsNothing);
      await tester.runAsync(() async {
        final bytes = await rootBundle.load(asset);
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        final frame = await codec.getNextFrame();
        try {
          final rgba = (await frame.image.toByteData())!;
          expect(rgba.getUint8(3), 0);
          expect(rgba.getUint8((frame.image.width - 1) * 4 + 3), 0);
        } finally {
          frame.image.dispose();
          codec.dispose();
        }
      });
      await _render(
        tester,
        const ChineseTestApp(
          home: Center(
            child: SizedBox(
              width: 200,
              height: 130,
              child: CloverToolBackdrop(
                toolId: '',
                animatePortrait: true,
                fallbackToTerminal: true,
                softenWalletCrop: true,
              ),
            ),
          ),
        ),
        match: find.byKey(animated),
      );
    },
  );

  testWidgets(
    'one portrait action handles taps and restarts the automatic wait',
    (tester) async {
      const movingKey = ValueKey('assets/models/gpt-tool-idle.webp');
      final portrait = find.byKey(movingKey);
      final tapTarget = find.bySemanticsLabel('播放角色动作');
      Widget app(int seconds, {bool suspended = false, bool onTap = true}) =>
          ChineseTestApp(
            home: Center(
              child: SizedBox(
                width: 200,
                height: 130,
                child: CloverToolBackdrop(
                  toolId: 'gpt',
                  animatePortrait: true,
                  portraitMotion: (seconds: seconds, onTap: onTap),
                  suspendPortraitMotion: suspended,
                ),
              ),
            ),
          );
      ui.Image frame() => tester.widget<RawImage>(portrait).image!;
      await _render(tester, app(0), match: portrait);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      final neutral = frame();
      await tester.pump(const Duration(seconds: 10));
      expect(frame(), same(neutral));

      await tester.pumpWidget(app(3));
      await tester.pump(const Duration(milliseconds: 2950));
      expect(frame(), same(neutral));
      await tester.tap(tapTarget);
      await tester.pump();
      final firstActionFrame = frame();
      expect(firstActionFrame, isNot(same(neutral)));
      await tester.tap(tapTarget);
      await tester.pump();
      expect(frame(), same(firstActionFrame));

      for (var i = 0; i < 140 && !identical(frame(), neutral); i++) {
        await tester.pump(const Duration(milliseconds: 300));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump();
      }
      expect(frame(), same(neutral));
      await tester.pump(const Duration(milliseconds: 2600));
      expect(frame(), same(neutral));
      await tester.pump(const Duration(milliseconds: 400));
      expect(frame(), isNot(same(neutral)));

      await tester.pumpWidget(app(3, suspended: true, onTap: false));
      final paused = frame();
      expect(tapTarget, findsNothing);
      await tester.pump(const Duration(seconds: 12));
      expect(frame(), same(paused));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Grok wallet softens only the fitted portrait left edge', (
    tester,
  ) async {
    for (final walletWidth in [320.0, 460.0]) {
      final viewport = Size(walletWidth * .66, walletWidth / 1.64 * .91);
      final fitted = applyBoxFit(
        BoxFit.contain,
        const Size(820, 698),
        viewport,
      ).destination;
      await _render(
        tester,
        ChineseTestApp(
          home: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final softened in [false, true])
                  RepaintBoundary(
                    key: ValueKey(softened),
                    child: SizedBox.fromSize(
                      size: viewport,
                      child: CloverToolBackdrop(
                        toolId: 'grok',
                        softenWalletCrop: softened,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        match: find.descendant(
          of: find.byKey(const ValueKey(false)),
          matching: _decoded,
        ),
      );
      expect(_decoded, findsNWidgets(2));
      Future<(int, int)> countOpaque(bool softened) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(ValueKey(softened)),
        );
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final bytes = (await image.toByteData())!;
            int count(double position) {
              final x =
                  (viewport.width - fitted.width + fitted.width * position)
                      .round();
              return Iterable<int>.generate(image.height)
                  .where(
                    (y) => bytes.getUint8(4 * (y * image.width + x) + 3) > 128,
                  )
                  .length;
            }

            return (count(.02), count(.70));
          } finally {
            image.dispose();
          }
        }))!;
      }

      final before = await countOpaque(false);
      final after = await countOpaque(true);
      expect(before.$1, greaterThan(30));
      expect(after.$1, 0);
      expect(before.$2, greaterThan(30));
      expect(after.$2, closeTo(before.$2, 2));
    }
  });

  test(
    'HD full artwork and transparent crops match the bundled manifest',
    () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final data = jsonDecode(
        await rootBundle.loadString('assets/models/model-art.json'),
      ) as Map<String, dynamic>;
      final models =
          (data['models'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final id in ['gpt', 'claude']) {
        final model = models.singleWhere((work) => work['id'] == id);
        expect(model['toolPortraitAsset'], '$id-tool-portrait.png');
        expect((model['originalWidth'], model['originalHeight']), (3072, 5504));
        expect(model['image'], endsWith(id == 'gpt' ? 'p03.jpg' : 'p02.jpg'));
      }
      const expected = {
        _gpt: (1536, 2752),
        _claude: (1536, 2752),
        _deepseek: (1152, 2048),
        _gptPortrait: (1120, 885),
        _claudePortrait: (1080, 980),
        _deepseekPortrait: (1152, 825),
        _openCodePortrait: (960, 829),
        _geminiPortrait: (880, 683),
        _kimiPortrait: (720, 678),
        _qwenPortrait: (840, 694),
        '$_opencode.jpg': (768, 1365),
        'assets/models/grok-tool-portrait.webp': (820, 698),
        'assets/models/glm-tool-portrait.webp': (820, 649),
        'assets/models/minimax-tool-portrait.webp': (820, 622),
        'assets/models/mistral-tool-portrait.webp': (755, 596),
        'assets/models/llama-tool-portrait.webp': (820, 643),
        'assets/models/hunyuan-tool-portrait.webp': (800, 627),
        'assets/models/mimo-tool-portrait.webp': (809, 634),
        'assets/models/seed-tool-portrait.webp': (820, 641),
      };
      expect(manifest.listAssets(), containsAll(expected.keys));

      for (final entry in expected.entries) {
        final bytes = await rootBundle.load(entry.key);
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(bytes),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            expect((frame.image.width, frame.image.height), entry.value);
            if (entry.key.endsWith('.png') || entry.key.endsWith('.webp')) {
              final rgba = (await frame.image.toByteData())!;
              expect(rgba.getUint8(3), 0);
              final center = frame.image.width * (frame.image.height ~/ 2) +
                  frame.image.width ~/ 2;
              final centerAlpha = rgba.getUint8(center * 4 + 3);
              if (entry.key.endsWith('/mimo-tool-portrait.webp')) {
                // Source pixel (512, 293) in mimo.png has alpha 253.
                expect(centerAlpha, 253);
              } else {
                expect(centerAlpha, 255, reason: entry.key);
              }
              if (entry.key.endsWith('.webp')) {
                final topMargin = 24 * frame.image.width * 4;
                for (var i = 3; i < topMargin; i += 4) {
                  if (rgba.getUint8(i) != 0)
                    fail('Lost headroom in ${entry.key}');
                }
              }
              if (entry.key == _deepseekPortrait) {
                final width = frame.image.width;
                for (var y = 0; y < frame.image.height; y++) {
                  expect(rgba.getUint8(y * width * 4 + 3), lessThan(16));
                  expect(
                    rgba.getUint8((y * width + width - 1) * 4 + 3),
                    lessThan(16),
                  );
                }
              }
              if ([
                _geminiPortrait,
                _kimiPortrait,
                _qwenPortrait,
                _deepseekPortrait,
              ].contains(entry.key)) {
                final lastPaddingRow = 27 * frame.image.width * 4;
                for (var x = 0; x < frame.image.width; x++) {
                  expect(rgba.getUint8(lastPaddingRow + x * 4 + 3), 0);
                }
              }
            }
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      }
    },
  );
}

class _ToolTestBundle extends CachingAssetBundle {
  _ToolTestBundle(this.manifest);

  final String manifest;

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      key == 'assets/models/model-art.json'
          ? manifest
          : rootBundle.loadString(key, cache: cache);
}

String _assetOf(Image image) {
  final provider = image.image;
  return ((provider is ResizeImage ? provider.imageProvider : provider)
          as AssetImage)
      .assetName;
}

void _expectWholePortrait(WidgetTester tester, Size expected) {
  final card = tester.getRect(find.byType(CloverToolArtwork));
  final target = tester.getRect(_decoded);
  final image = tester.widget<RawImage>(_decoded);
  expect(card.size, expected);
  expect(target.top - card.top, greaterThanOrEqualTo(7));
  expect(target.bottom, card.bottom);
  expect(image.fit, BoxFit.contain);
  final dimensions = Size(
    image.image!.width.toDouble(),
    image.image!.height.toDouble(),
  );
  final fitted = applyBoxFit(BoxFit.contain, dimensions, target.size);
  expect(fitted.source, dimensions);
  expect(fitted.destination.height, target.height);
}

Widget _toolCard({
  required String toolId,
  required String? modelId,
  Size size = const Size(168, 94),
}) =>
    ChineseTestApp(
      home: Scaffold(
        body: Column(
          children: [
            SizedBox(
              width: size.width,
              height: size.height,
              child: CloverToolArtwork(toolId: toolId, compact: true),
            ),
            Text(modelId ?? '模型未报告'),
          ],
        ),
      ),
    );

Finder get _decoded => find.byWidgetPredicate(
      (widget) => widget is RawImage && widget.image != null,
      description: 'decoded tool artwork',
    );

Finder _imageAsset(String asset) => find.byWidgetPredicate(
      (widget) => widget is Image && _assetOf(widget) == asset,
      description: asset,
    );

Future<void> _render(WidgetTester tester, Widget app, {Finder? match}) async {
  final artwork = match ?? _decoded;
  await tester.runAsync(() async {
    await tester.pumpWidget(app);
    final timer = Stopwatch()..start();
    while (artwork.evaluate().isEmpty &&
        timer.elapsed < const Duration(seconds: 3)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  expect(artwork, findsOneWidget);
}
