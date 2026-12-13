import 'dart:math' as math;

import 'package:agent_monitor/model_art/model_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chinese_test_app.dart';

// Landmarks measured in the original portrait and full artwork assets.
const _works = [
  (
    'gpt',
    'GPT',
    Size(1536, 2752),
    Rect.fromLTRB(41, 15, 1527, 2732),
  ),
  (
    'qwen',
    '千问 Qwen',
    Size(1228, 2200),
    Rect.fromLTRB(70, 58, 1174, 2177),
  ),
  (
    'claude',
    'Claude',
    Size(1536, 2752),
    Rect.fromLTRB(46, 21, 1533, 2752),
  ),
  (
    'gemini',
    'Gemini',
    Size(1228, 2200),
    Rect.fromLTRB(11, 82, 1217, 2104),
  ),
  (
    'glm',
    'GLM',
    Size(1152, 2048),
    Rect.fromLTRB(82, 69, 1117, 2002),
  ),
  (
    'deepseek',
    'DeepSeek',
    Size(1152, 2048),
    Rect.fromLTRB(34, 33, 1150, 2047),
  ),
];

final _profile = find.byKey(const ValueKey('gallery-profile'));
final _full = find.byKey(const ValueKey('gallery-lens-full'));
final _open = find.byKey(const ValueKey('gallery-open-artwork'));

void main() {
  for (final size in [const Size(390, 844), const Size(320, 640)]) {
    testWidgets('six gallery portraits and figures align at ${size.width} dp', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _mountGallery(tester);

      double? gptFigureHeight;
      final hero = find.byKey(const ValueKey('gallery-hero'));
      final catalog = find.byKey(const ValueKey('gallery-catalog'));
      final heroRect = tester.getRect(hero);
      expect(tester.getRect(catalog).right, lessThanOrEqualTo(heroRect.left));
      await _resolveTap(tester, _full);
      await tester.ensureVisible(catalog);
      await tester.pumpAndSettle();
      for (final (id, name, sheet, figure) in _works) {
        final tile = find.byKey(ValueKey('gallery-thumb-$id'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        final thumbImage = find.byKey(ValueKey('gallery-thumb-portrait-$id'));
        final asset = tester.widget<Image>(thumbImage).image as AssetImage;
        expect(asset.assetName, 'assets/character_art/$id-avatar.webp');
        expect(tester.getSize(thumbImage), const Size.square(34));
        await _resolveTap(tester, tile);
        final heroImage = find.byKey(ValueKey('gallery-hero-artwork-$id'));
        final heroSheet = tester.getRect(heroImage);
        final heroScale = heroSheet.width / sheet.width;
        final heroFigure = Rect.fromLTRB(
          heroSheet.left + figure.left * heroScale,
          heroSheet.top + figure.top * heroScale,
          heroSheet.left + figure.right * heroScale,
          heroSheet.top + figure.bottom * heroScale,
        );
        final available = tester.getRect(hero);
        expect(available.topLeft, heroRect.topLeft, reason: id);
        expect(available.inflate(.5).contains(heroFigure.topLeft), isTrue,
            reason: id);
        expect(available.inflate(.5).contains(heroFigure.bottomRight), isTrue,
            reason: id);

        await _openOriginal(tester);
        final artwork = _artwork(name);
        final image = tester.getRect(artwork);
        final artworkScale = image.width / sheet.width;
        final fitted = Rect.fromLTRB(
          image.left + figure.left * artworkScale,
          image.top + figure.top * artworkScale,
          image.left + figure.right * artworkScale,
          image.top + figure.bottom * artworkScale,
        );
        final stage = tester.getRect(
          find.ancestor(of: artwork, matching: find.byType(ClipRect)).first,
        );
        gptFigureHeight ??= fitted.height;
        expect(
          image.height / sheet.height,
          closeTo(artworkScale, .001),
          reason: id,
        );
        expect(fitted.height, closeTo(gptFigureHeight, 1), reason: id);
        if (size.width == 390) {
          expect(fitted.height, closeTo(640.45, 1), reason: id);
        } else {
          expect(fitted.height, greaterThan(460), reason: id);
        }
        expect(stage.inflate(.5).contains(fitted.topLeft), isTrue, reason: id);
        expect(
          stage.inflate(.5).contains(fitted.bottomRight),
          isTrue,
          reason: id,
        );
        expect(
          (fitted.center - stage.center).distance,
          lessThan(.5),
          reason: id,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(heroImage, findsOneWidget);
        expect(tester.getRect(hero), available);
      }
    });
  }

  for (final (brightness, size) in [
    (Brightness.light, const Size(360, 720)),
    (Brightness.dark, const Size(720, 360)),
  ]) {
    testWidgets(
      'fullscreen viewer gestures and system bars in ${brightness.name}',
      (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const channel = MethodChannel('clovertap/gallery_fullscreen');
        final messenger = tester.binding.defaultBinaryMessenger;
        final barChanges = <bool>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'setFullscreen');
          barChanges.add(call.arguments as bool);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _mountGallery(tester, brightness: brightness);
        await _openOriginal(tester);

        final fullscreen = find.byTooltip('全屏');
        final exit = find.byTooltip('退出全屏');
        final artwork = _artwork('GPT');
        final toolbar = find.byType(AppBar);
        final profile = find.text('个人资料');
        expect(
          find.descendant(of: toolbar, matching: fullscreen),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.zoom_in_rounded), findsNothing);
        expect(profile, findsOneWidget);

        await tester.tap(fullscreen);
        await tester.pumpAndSettle();
        expect(toolbar, findsNothing);
        expect(profile, findsNothing);
        expect(exit, findsOneWidget);
        expect(barChanges, [true]);
        final stage =
            find.ancestor(of: artwork, matching: find.byType(ClipRect)).first;
        expect(tester.getRect(stage), Offset.zero & size);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(barChanges, [true]);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await tester.pump();
        expect(barChanges, [true, false]);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(barChanges, [true, false, true]);

        final artworkBox = tester.renderObject<RenderBox>(artwork);
        double paintedWidth() =>
            (artworkBox.localToGlobal(Offset(artworkBox.size.width, 0)) -
                    artworkBox.localToGlobal(Offset.zero))
                .dx;

        final fittedWidth = paintedWidth();
        final fittedOrigin = artworkBox.localToGlobal(Offset.zero);
        final center = tester.getCenter(stage);
        final (_, _, _, figure) = _works.first;
        final fittedFigureHeight = math.min(
          size.height,
          size.width * figure.height / figure.width,
        );

        Future<void> doubleTapArtwork() async {
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 70));
          await tester.tapAt(center);
          await tester.pumpAndSettle();
        }

        await doubleTapArtwork();
        expect(paintedWidth(), closeTo(fittedWidth * 2, .01));

        final zoomedOrigin = artworkBox.localToGlobal(Offset.zero);
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(0, 60));
        await gesture.moveBy(const Offset(0, 2000));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          artworkBox.localToGlobal(Offset.zero).dy,
          closeTo(zoomedOrigin.dy + fittedFigureHeight - size.height / 2, .01),
        );

        await doubleTapArtwork();
        expect(paintedWidth(), closeTo(fittedWidth, .01));
        expect(artworkBox.localToGlobal(Offset.zero), fittedOrigin);

        final left = await tester.startGesture(center - const Offset(30, 0));
        final right = await tester.startGesture(center + const Offset(30, 0));
        await left.moveBy(const Offset(-30, 0));
        await right.moveBy(const Offset(30, 0));
        await left.moveBy(const Offset(-30, 0));
        await right.moveBy(const Offset(30, 0));
        await left.up();
        await right.up();
        await tester.pumpAndSettle();
        expect(paintedWidth(), greaterThan(fittedWidth * 1.25));
        expect(paintedWidth(), lessThanOrEqualTo(fittedWidth * 4 + .01));

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(artwork, findsOneWidget);
        expect(fullscreen, findsOneWidget);
        expect(profile, findsOneWidget);
        expect(exit, findsNothing);
        expect(barChanges, [true, false, true, false]);

        await tester.tap(fullscreen);
        await tester.pumpAndSettle();
        await tester.tap(exit);
        await tester.pumpAndSettle();
        expect(fullscreen, findsOneWidget);
        expect(barChanges, [true, false, true, false, true, false]);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_profile, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Finder _artwork(String name) => find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == '${name}大图',
    );

Future<void> _mountGallery(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ChineseTestApp(
        theme: ThemeData(
          brightness: brightness,
          platform: TargetPlatform.android,
        ),
        home: const CloverGallery(initialFamily: 'gpt'),
      ),
    );
    final timer = Stopwatch()..start();
    while (_profile.evaluate().isEmpty && timer.elapsed.inSeconds < 3) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  expect(_profile, findsOneWidget);
}

Future<void> _resolveTap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(target);
    await tester.pump();
    final time = Stopwatch()..start();
    final selected = find.ancestor(
      of: target,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.selected == true,
      ),
    );
    while (selected.evaluate().isEmpty && time.elapsed.inSeconds < 3) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  await tester.pumpAndSettle();
}

Future<void> _openOriginal(WidgetTester tester) async {
  await tester.ensureVisible(_profile);
  await tester.pumpAndSettle();
  await tester.tap(_profile);
  await tester.pumpAndSettle();
  await tester.ensureVisible(_open);
  await tester.tap(_open);
  await tester.pumpAndSettle();
}
