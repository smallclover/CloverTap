import '../chinese_test_app.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:agent_monitor/model_art/model_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (brightness, size, pixelRatio) in [
    (Brightness.light, const Size(360, 720), 1.0),
    (Brightness.dark, const Size(720, 360), 2.625),
  ]) {
    testWidgets('art frame and viewer controls work in ${brightness.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = pixelRatio;
      tester.view.physicalSize = size * pixelRatio;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final surface = GlobalKey();
      final open = find.byTooltip('查看大图');
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ChineseTestApp(
            theme: ThemeData(brightness: brightness),
            home: const CloverGallery(initialFamily: 'gpt'),
            builder: (context, child) => RepaintBoundary(
              key: surface,
              child: child!,
            ),
          ),
        );
        final timer = Stopwatch()..start();
        while (open.evaluate().isEmpty && timer.elapsed.inSeconds < 3) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();

      final viewer = find.byType(InteractiveViewer);
      final frame = find.ancestor(
        of: viewer,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.foregroundDecoration != null,
        ),
      );
      final container = tester.widget<Container>(frame);
      final shadow = container.decoration! as BoxDecoration;
      final rim = container.foregroundDecoration! as BoxDecoration;
      final clip = container.child! as ClipRRect;
      expect(shadow.boxShadow, isNotEmpty);
      expect(rim.borderRadius, clip.borderRadius);
      expect(rim.borderRadius, shadow.borderRadius);
      final border = rim.border! as Border;
      expect(border.isUniform, isTrue);
      expect(border.top.width, greaterThanOrEqualTo(1));
      expect(container.clipBehavior, Clip.none);

      final details = find.text('作品资料');
      final frameRect = tester.getRect(frame);
      final detailRect = tester.getRect(details);
      if (size.width > size.height) {
        expect(frameRect.right, lessThan(detailRect.left));
      } else {
        expect(frameRect.bottom, lessThan(detailRect.top));
      }
      await _expectPaintedCorners(tester, surface, frameRect, clip, border);

      final controller =
          tester.widget<InteractiveViewer>(viewer).transformationController!;
      final zoomLocation = tester.getCenter(viewer);
      await tester.tapAt(zoomLocation);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(zoomLocation);
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(2, .01));

      await tester.tap(find.byTooltip('只看原图'));
      await tester.pumpAndSettle();
      expect(frame, findsNothing);
      expect(details, findsNothing);
      expect(controller.value.getMaxScaleOnAxis(), 1);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) => widget is IconButton && widget.tooltip == '显示作品信息',
              ),
            )
            .color,
        Colors.black87,
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.white,
      );

      await tester.tap(find.byTooltip('显示作品信息'));
      await tester.pumpAndSettle();
      expect(frame, findsOneWidget);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('人物设定'), findsOneWidget);
      expect(find.text('原作'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _expectPaintedCorners(
  WidgetTester tester,
  GlobalKey surface,
  Rect rect,
  ClipRRect clip,
  Border border,
) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(surface),
  );
  final ratio = tester.view.devicePixelRatio;
  final radius = (clip.borderRadius as BorderRadius).topLeft.x;
  final expected = border.top.color.toARGB32();

  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    try {
      final data =
          (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      for (final (corner, x, y) in [
        (rect.topLeft, 1, 1),
        (rect.topRight, -1, 1),
        (rect.bottomLeft, 1, -1),
        (rect.bottomRight, -1, -1),
      ]) {
        for (final angle in [15, 30, 45, 60, 75]) {
          final radians = angle * math.pi / 180;
          final arcRadius = radius - border.top.width / 2;
          final sample = corner +
              Offset(
                x * (radius - math.cos(radians) * arcRadius),
                y * (radius - math.sin(radians) * arcRadius),
              );
          final column = (sample.dx * ratio).floor();
          final row = (sample.dy * ratio).floor();
          var distance = 255 * 3;
          // Subpixel curves can put the strongest sample in a neighboring pixel.
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final offset = ((row + dy) * image.width + column + dx) * 4;
              final red =
                  (data.getUint8(offset) - (expected >> 16 & 255)).abs();
              final green =
                  (data.getUint8(offset + 1) - (expected >> 8 & 255)).abs();
              final blue = (data.getUint8(offset + 2) - (expected & 255)).abs();
              distance = math.min(distance, red + green + blue);
            }
          }
          expect(distance, lessThan(ratio == 1 ? 48 : 18),
              reason: 'stroke near $corner at $angle degrees');
        }
      }
    } finally {
      image.dispose();
    }
  });
}
