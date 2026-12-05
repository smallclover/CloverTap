import 'dart:convert';
import 'dart:ui' as ui;

import 'package:agent_monitor/model_art/model_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _assetDirectory = 'assets/models/';
const _manifestPath = '${_assetDirectory}model-art.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all 15 bundled model illustrations decode at their declared size',
      () async {
    final models = await _loadModels();
    expect(models, hasLength(15));
    expect(models.map((model) => model['id']).toSet(), hasLength(15));
    for (final model in models) {
      final bytes = await rootBundle.load('$_assetDirectory${model['asset']}');
      final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
      final frame = await codec.getNextFrame();
      expect((frame.image.width, frame.image.height),
          (model['assetWidth'], model['assetHeight']));
      expect(codec.frameCount, 1);
      frame.image.dispose();
      codec.dispose();
      expect(model['source'], isNull);
    }
  });
  testWidgets(
    'embedded album syncs swipes, filmstrip and directory selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var returns = 0;
      await _mountWithImages(
        tester,
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('CloverTap')),
            body: CloverGalleryContent(
              initialFamily: 'claude',
              backLabel: '返回 Claude Code',
              onBack: () => returns++,
            ),
            bottomNavigationBar: const Text('设备和图鉴导航'),
          ),
        ),
        match: _decodedFor('Claude全身立绘'),
      );
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.text('CloverTap'), findsOneWidget);
      expect(find.text('设备和图鉴导航'), findsOneWidget);
      expect(find.text('02 / 15'), findsNothing);
      final pages = find.byKey(const ValueKey('gallery-art-pages'));
      final strip = find.byKey(const ValueKey('gallery-filmstrip'));
      final art = tester.getRect(_decodedFor('Claude全身立绘'));
      expect(art.height, greaterThan(250));
      expect(tester.getRect(find.text('Claude')).top, greaterThan(art.bottom));
      expect(tester.getRect(strip).top, greaterThan(art.bottom));
      expect(
        tester.widget<Image>(_imageWithLabel('Claude全身立绘')).fit,
        BoxFit.contain,
      );

      await tester.drag(pages, const Offset(-245, 0));
      await tester.pumpAndSettle();
      expect(find.text('Grok'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);
      await tester.drag(pages, const Offset(245, 0));
      await tester.pumpAndSettle();
      expect(find.text('Claude'), findsOneWidget);

      final stripController = tester.widget<ListView>(strip).controller!;
      final initialOffset = stripController.offset;
      await tester.drag(strip, const Offset(-126, 0));
      await tester.pumpAndSettle();
      expect(stripController.offset, greaterThan(initialOffset));
      expect(find.text('Claude'), findsOneWidget);

      await tester.tap(find.text('角色目录'));
      await tester.pumpAndSettle();
      final gpt = tester.getRect(
        find.byKey(const ValueKey('gallery-entry-gpt')),
      );
      final claude = tester.getRect(
        find.byKey(const ValueKey('gallery-entry-claude')),
      );
      final grok = tester.getRect(
        find.byKey(const ValueKey('gallery-entry-grok')),
      );
      final gemini = tester.getRect(
        find.byKey(const ValueKey('gallery-entry-gemini')),
      );
      expect([claude.top, grok.top], [gpt.top, gpt.top]);
      expect([
        claude.left,
        grok.left,
      ], orderedEquals([gpt.right + 6, claude.right + 6]));
      expect(gemini.top, gpt.bottom + 6);

      await tester.tap(find.byKey(const ValueKey('gallery-group-更多模型')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gallery-entry-qwen')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gallery-group-常见模型')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('gallery-entry-glm')));
      await tester.pumpAndSettle();
      expect(find.text('GLM'), findsOneWidget);

      await tester.drag(pages, const Offset(-245, 0));
      await tester.pumpAndSettle();
      expect(find.text('Kimi'), findsOneWidget);
      final qwen = find.byKey(const ValueKey('gallery-thumb-qwen'));
      expect(qwen.hitTestable(), findsOneWidget);
      await tester.tap(qwen);
      await tester.runAsync(
        () => _pumpUntil(tester, _decodedFor('Qwen全身立绘'), 1),
      );
      await tester.pumpAndSettle();
      expect(find.text('Qwen'), findsOneWidget);
      expect(_decodedFor('Qwen全身立绘'), findsOneWidget);

      final zoom = find.byTooltip('查看大图');
      expect(zoom.hitTestable(), findsOneWidget);
      await tester.tap(zoom);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      final zoomedArt = tester.widget<Image>(_imageWithLabel('Qwen大图'));
      expect(
        (zoomedArt.image as AssetImage).assetName,
        'assets/models/terminal-qwen.png',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_imageWithLabel('Qwen全身立绘'), findsOneWidget);

      expect(find.text('人物设定'), findsNothing);
      expect(find.text('趣闻'), findsNothing);
      expect(find.text('大图与资料'), findsNothing);
      expect(find.text('原作'), findsNothing);
      await tester.tap(_imageWithLabel('Qwen全身立绘'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      final details = find.text('作品资料');
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('人物设定').hitTestable(), findsOneWidget);
      expect(find.text('趣闻'), findsOneWidget);

      expect(find.text('随应用提供的中性图示'), findsOneWidget);
      expect(find.text('原作'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_imageWithLabel('Qwen全身立绘'), findsOneWidget);
      expect(find.text('人物设定'), findsNothing);
      final back = find.text('返回 Claude Code');
      await tester.ensureVisible(back);
      await tester.tap(back);
      expect(returns, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
      'unknown and missing reports stay distinct and the terminal artwork opens',
      (
    tester,
  ) async {
    const unknown = 'future/Model-X@preview';
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CloverModelAvatar(family: unknown, size: 32),
                CloverModelProfile(family: unknown),
                CloverModelAvatar(family: '', size: 28),
                CloverModelProfile(),
              ],
            ),
          ),
        ),
      );
      await _pumpUntil(tester, find.text(unknown), 1);
    });
    expect(find.text(unknown), findsOneWidget);
    expect(find.text('代班终端'), findsOneWidget);
    expect(find.text('模型未报告'), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    const robotAsset = '${_assetDirectory}terminal-default.png';
    await _mountWithImages(
      tester,
      const MaterialApp(home: CloverGallery(initialFamily: unknown)),
      match: _decodedFor('代班终端立绘'),
    );
    expect(find.text(unknown), findsOneWidget);
    expect(find.text('未收录时使用'), findsOneWidget);
    expect(find.text('代班终端'), findsOneWidget);
    expect(_assetAt(tester, _imageWithLabel('代班终端立绘')), robotAsset);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('gallery-thumb-unknown')),
        matching: find.text('>_'),
      ),
      findsOneWidget,
    );
    expect(find.text('16 / 16'), findsNothing);
    await tester.tap(find.text('角色目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gallery-entry-unknown')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('查看大图'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => _pumpUntil(tester, _decodedFor('代班终端大图'), 1));
    expect(_assetAt(tester, _imageWithLabel('代班终端大图')), robotAsset);
    expect(find.text(unknown), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('只看原图'));
    await tester.pumpAndSettle();
    expect(_decodedFor('代班终端大图'), findsOneWidget);
    await tester.tap(find.byTooltip('显示作品信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('作品资料'));
    await tester.pumpAndSettle();
    expect(find.text('人物设定'), findsOneWidget);
    expect(find.text('原作'), findsNothing);
  });

  testWidgets('a missing image keeps attribution and retry reads the asset', (
    tester,
  ) async {
    final bundle = _FailOnceBundle();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: bundle,
          child: const MaterialApp(
            home: Scaffold(body: CloverModelProfile(family: 'gpt')),
          ),
        ),
      );
      await _pumpUntil(tester, find.text('图片暂不可用'), 1);
    });
    expect(find.text('图片暂不可用'), findsOneWidget);
    expect(find.text('作者 · CloverTap'), findsOneWidget);
    expect(find.text('原作'), findsNothing);
    expect(find.text('代班终端'), findsNothing);
    expect(bundle.attempts, 1);

    await tester.runAsync(() async {
      await tester.tap(find.text('重试图片'));
      await _pumpUntil(tester, _decodedArtwork, 1);
    });
    expect(find.text('图片暂不可用'), findsNothing);
    expect(_decodedArtwork, findsOneWidget);
    expect(bundle.attempts, 2);
  });
}

Future<List<Map<String, dynamic>>> _loadModels() async {
  final manifest = jsonDecode(await rootBundle.loadString(_manifestPath))
      as Map<String, dynamic>;
  return (manifest['models'] as List<dynamic>).cast<Map<String, dynamic>>();
}

Finder get _decodedArtwork => find.byWidgetPredicate(
      (widget) => widget is RawImage && widget.image != null,
      description: 'decoded model artwork',
    );

Finder _imageWithLabel(String label) => find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == label,
      description: label,
    );

Finder _decodedFor(String label) =>
    find.descendant(of: _imageWithLabel(label), matching: _decodedArtwork);

String _assetAt(WidgetTester tester, Finder finder) {
  final image = tester.widget<Image>(finder).image;
  final provider = image is ResizeImage ? image.imageProvider : image;
  return (provider as AssetImage).assetName;
}

Future<void> _mountWithImages(
  WidgetTester tester,
  Widget app, {
  int count = 1,
  Finder? match,
}) async {
  final artwork = match ?? _decodedArtwork;
  await tester.runAsync(() async {
    await tester.pumpWidget(app);
    await _pumpUntil(tester, artwork, count);
  });
  expect(artwork, findsNWidgets(count));
  expect(find.text('图片暂不可用'), findsNothing);
}

// The real asset bundle and platform decoder complete outside the fake clock.
Future<void> _pumpUntil(WidgetTester tester, Finder finder, int count) async {
  final timer = Stopwatch()..start();
  do {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump();
  } while (finder.evaluate().length != count &&
      timer.elapsed < const Duration(seconds: 3));
}

class _FailOnceBundle extends CachingAssetBundle {
  int attempts = 0;

  @override
  Future<ByteData> load(String key) async {
    if (key == '${_assetDirectory}terminal-gpt.png' && ++attempts == 1) {
      throw FlutterError('Simulated missing model asset');
    }
    return rootBundle.load(key);
  }
}
