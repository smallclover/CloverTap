import 'package:clover_tap/bridge.dart';
import 'package:clover_tap/desktop_strings.dart';
import 'package:clover_tap/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_test.dart' show FixtureBridge;

class _AppearanceBridge extends FixtureBridge {
  Json appearance = {};

  @override
  Json get state => {...super.state, 'appearance': appearance};

  @override
  Future<dynamic> call(String op, [Json values = const {}]) async {
    if (op == 'appearance') {
      appearance = Map.of(values);
      return true;
    }
    return super.call(op, values);
  }
}

void main() {
  late _AppearanceBridge bridge;
  late List<String> titles;
  late String language;
  late bool windowsReduce;
  late bool? titleDark;

  setUp(() {
    bridge = _AppearanceBridge();
    language = 'zh';
    windowsReduce = false;
    titleDark = null;
    titles = ['概览', '本机工具', '已配对手机', '设置'];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return switch (call.method) {
            'getLanguages' => {
              'preference': language,
              'locales': [language],
            },
            'getDarkIcon' || 'ready' => false,
            'getReduceMotion' => windowsReduce,
            'setTitleDark' => titleDark = call.arguments as bool,
            _ => null,
          };
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
    await tester.pumpAndSettle();
  }

  const keys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
  ];

  Future<void> visit(WidgetTester tester, int section) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(keys[section]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('desktop-page-heading')),
        matching: find.text(titles[section]),
      ),
      findsOneWidget,
    );
  }

  testWidgets(
    'all four palettes and both brightnesses fit the four desktop pages',
    (tester) async {
      for (final languageId in ['zh', 'en', 'ja']) {
        language = languageId;
        titles = switch (language) {
          'en' => ['Overview', 'Local tools', 'Paired phones', 'Settings'],
          'ja' => ['概要', 'ローカルツール', 'ペアリング済みの端末', '設定'],
          _ => ['概览', '本机工具', '已配对手机', '设置'],
        };
        for (final size in const [
          Size(1440, 900),
          Size(780, 470),
          Size(425, 590),
        ]) {
          for (final palette in ['mobile', 'apricot', 'mist', 'lilac']) {
            for (final brightness in ['light', 'dark']) {
              bridge.appearance = {
                'palette': palette,
                'brightness': brightness,
              };
              await start(tester, size);
              expect(titleDark, brightness == 'dark');
              for (var section = 0; section < keys.length; section++) {
                await visit(tester, section);
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '$language $size $palette $brightness $section',
                );
              }
              await tester.pumpWidget(const SizedBox());
            }
          }
        }
      }
    },
  );

  testWidgets(
    'appearance labels and controls align at desktop and compact widths',
    (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final (width, locale, scale, stacked) in const [
        (1104.0, 'zh', 1.0, false),
        (1440.0, 'en', 1.4, false),
        (560.0, 'zh', 1.0, true),
        (425.0, 'ja', 1.75, true),
        (780.0, 'en', 2.0, true),
      ]) {
        language = locale;
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        final strings = DesktopStrings(Locale(language));
        titles = [
          strings.overview,
          strings.tools,
          strings.pairedPhones,
          strings.settings,
        ];
        await start(tester, Size(width, 900));
        await visit(tester, 3);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();

        final card = find.byKey(const ValueKey('desktop-appearance-card'));
        Finder within(Finder child) =>
            find.descendant(of: card, matching: child);
        final cardRect = tester.getRect(card);
        if (width == 1104) expect(cardRect.width, closeTo(856, 1));
        final scaler = MediaQuery.textScalerOf(tester.element(card));
        expect(scaler.scale(14), closeTo(14 * scale, .01));
        final left = tester
            .getTopLeft(within(find.text(strings.reduceMotion)))
            .dx;
        final labels = [
          for (final title in [
            strings.theme,
            strings.colorMode,
            strings.palette,
          ])
            tester.getRect(within(find.text(title))),
        ];
        final controls = [
          tester.getRect(within(find.byType(SegmentedButton<bool>))),
          tester.getRect(within(find.byType(ChoiceChip)).first),
          tester.getRect(within(find.byType(PopupMenuButton<String>))),
        ];
        final choiceLeft = controls.first.left;
        for (final (index, label) in labels.indexed) {
          final control = controls[index];
          expect(label.left, closeTo(left, 1));
          expect(control.left, closeTo(choiceLeft, 1));
          expect(control.right, lessThanOrEqualTo(cardRect.right - 15));
          if (stacked) {
            expect(control.left, closeTo(left, 1));
            expect(control.top, greaterThan(label.bottom));
          } else {
            expect(control.left, greaterThan(label.right));
            expect(control.center.dy, closeTo(label.center.dy, 1));
          }
        }
        for (final element in within(find.byType(RichText)).evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse);
        }
        expect(tester.takeException(), isNull, reason: '$width $locale $scale');
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'refresh greets once and honors saved and Windows motion preferences',
    (tester) async {
      await start(tester, const Size(1120, 760));
      final art = find.byKey(const ValueKey('xiaoye-response'));
      Matrix4 pose() => tester.widget<Transform>(art).transform.clone();
      final rest = pose();

      Future<void> refresh() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 145));
      }

      await refresh();
      expect(pose(), isNot(rest));
      await tester.pump(const Duration(milliseconds: 350));
      expect(pose(), rest);

      await visit(tester, 3);
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(bridge.appearance['brightness'], 'dark');
      expect(titleDark, true);
      await tester.tap(find.widgetWithText(SwitchListTile, '减少动态效果'));
      await tester.pumpAndSettle();
      expect(bridge.appearance['reduce'], true);
      await tester.pumpWidget(const SizedBox());
      await start(tester, const Size(1120, 760));
      await refresh();
      expect(pose(), rest);

      await tester.pumpWidget(const SizedBox());
      bridge.appearance['reduce'] = false;
      windowsReduce = true;
      await start(tester, const Size(1120, 760));
      await refresh();
      expect(pose(), rest);
      expect(bridge.requests.where((op) => op == 'refresh'), hasLength(3));
    },
  );
}
