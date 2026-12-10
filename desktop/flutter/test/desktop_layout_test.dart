import 'package:clover_tap/bridge.dart';
import 'package:clover_tap/desktop_strings.dart';
import 'package:clover_tap/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_test.dart' show FixtureBridge;

class DesktopLayoutFixture extends FixtureBridge {
  DesktopLayoutFixture({required int phoneCount, bool longNames = true}) {
    entries
      ..first['home'] = r'D:\Demo\Codex'
      ..addAll([
        {'id': 'opencode', 'enabled': true, 'url': 'http://127.0.0.1:4096'},
        {
          'id': 'deepseek-harness',
          'enabled': true,
          'home': r'D:\Demo\DeepSeekHarness',
        },
      ]);
    firstPhoneName = longNames
        ? '测试手机・長い端末名・Research and accessibility test phone'
        : 'Pixel 9';
    folderName = longNames
        ? 'Accessibility-and-localization-project-with-a-long-directory-name'
        : '界面演示';
    phones.addAll([
      {
        'id': firstPhoneId,
        'name': firstPhoneName,
        'permissions': {'lan': 'readWrite', 'remote': 'read'},
        'lastConnection': {'channel': 'lan', 'at': '2026-12-01T07:24:00Z'},
      },
      if (phoneCount > 1)
        {
          'id': 'b2c3d4e5',
          'name': 'OnePlus 12',
          'permissions': {'lan': 'read', 'remote': 'none'},
        },
    ]);
  }

  static const firstPhoneId = 'a1b2c3d4';
  late final String firstPhoneName;
  late final String folderName;

  @override
  Json get state => {
    ...super.state,
    'host': '工作室电脑',
    'roots': [r'D:\Demo\' + folderName, r'D:\Demo\资料归档'],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DesktopLayoutFixture bridge;
  late DesktopStrings strings;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> start(
    WidgetTester tester,
    Size size,
    String locale,
    int phones,
    double scale,
  ) async {
    strings = DesktopStrings(Locale(locale));
    bridge = DesktopLayoutFixture(phoneCount: phones);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'getLanguages' => {
          'preference': locale,
          'locales': [locale],
        },
        'getDarkIcon' || 'ready' || 'getReduceMotion' => false,
        _ => null,
      };
    });
    await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
    await tester.pumpAndSettle();
  }

  final rail = find.byKey(const ValueKey('desktop-sidebar'));
  final header = find.byKey(const ValueKey('desktop-page-heading'));
  final headerActions = find.byKey(const ValueKey('desktop-page-actions'));
  final serviceCard = find.byKey(const ValueKey('desktop-service-card'));
  final overviewTools = find.byKey(const ValueKey('desktop-overview-tools'));
  final overviewPhones = find.byKey(const ValueKey('desktop-overview-phones'));
  final toolList = find.byKey(const ValueKey('desktop-tools-list'));
  final firstTool = find.byKey(const ValueKey(('desktop-tool', 'codex')));
  final firstPhone = find.byKey(
    const ValueKey(DesktopLayoutFixture.firstPhoneId),
  );
  final managedMark = find.byKey(const ValueKey('desktop-managed-mark'));

  Finder inWidget(Finder parent, Finder child) =>
      find.descendant(of: parent, matching: child);

  Future<void> visit(WidgetTester tester, String label) async {
    await tester.tap(inWidget(rail, find.byTooltip(label)));
    await tester.pumpAndSettle();
    expect(inWidget(header, find.text(label)), findsOneWidget);
  }

  void sameEdge(double value, double expected) =>
      expect(value, closeTo(expected, 1));

  void withinEdges(Rect outer, Rect inner) {
    expect(inner.left, greaterThanOrEqualTo(outer.left - 1));
    expect(inner.right, lessThanOrEqualTo(outer.right + 1));
  }

  void confirmHeader(WidgetTester tester, Rect card) {
    final heading = tester.getRect(header);
    final actions = tester.getRect(headerActions);
    sameEdge(heading.left, card.left);
    sameEdge(actions.right, card.right);
    withinEdges(card, actions);
    expect(actions.bottom, lessThan(card.top));
    expect(heading.overlaps(actions), isFalse);
    final children = [
      tester.getRect(inWidget(headerActions, find.byType(IconButton))),
      tester.getRect(
        inWidget(
          headerActions,
          find.byWidgetPredicate((widget) => widget is FilledButton),
        ),
      ),
    ];
    for (final child in children) {
      withinEdges(card, child);
    }
    expect(children.first.overlaps(children.last), isFalse);
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'dashboard, tools and phones keep shared edges through resize and zoom',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final (width, height, locale, scale, phoneCount, columns) in const [
        (1440.0, 900.0, 'zh', 1.0, 2, true),
        (1104.0, 755.0, 'zh', 1.0, 1, true),
        (780.0, 470.0, 'en', 1.0, 2, true),
        (760.0, 650.0, 'ja', 1.0, 2, false),
        (560.0, 710.0, 'zh', 1.0, 1, false),
        (780.0, 650.0, 'en', 2.0, 2, false),
        (416.0, 317.0, 'ja', 1.75, 1, false),
      ]) {
        await start(tester, Size(width, height), locale, phoneCount, scale);
        final iconsOnly = width <= 760;
        final sidebar = tester.getRect(rail);
        sameEdge(sidebar.left, 0);
        if (iconsOnly) sameEdge(sidebar.width, 62);
        expect(
          inWidget(rail, find.byType(PopupMenuButton<String>)),
          findsNothing,
        );
        expect(
          inWidget(rail, find.text(strings.overview)),
          iconsOnly ? findsNothing : findsOneWidget,
        );
        final trayButton = iconsOnly
            ? find.byTooltip(strings.hideToTray)
            : find.text(strings.hideToTray);
        expect(inWidget(rail, trayButton).hitTestable(), findsOneWidget);

        final hero = tester.getRect(serviceCard);
        if (width == 1104) {
          sameEdge(hero.left, 218);
          sameEdge(hero.width, 856);
        }
        if (width == 760 || width == 560) sameEdge(hero.left, 84);
        confirmHeader(tester, hero);
        final tools = tester.getRect(overviewTools);
        final phones = tester.getRect(overviewPhones);
        sameEdge(tools.left, hero.left);
        sameEdge(phones.right, hero.right);
        final manageTools = tester.getRect(
          inWidget(overviewTools, find.text(strings.manageTools)),
        );
        final managePhones = tester.getRect(
          inWidget(overviewPhones, find.text(strings.manageDevices)),
        );
        withinEdges(tools, manageTools);
        withinEdges(phones, managePhones);
        if (columns) {
          sameEdge(tools.top, phones.top);
          sameEdge(tools.width, phones.width);
          if (width == 1104) sameEdge(tools.width, 419.5);
          if (width == 780) sameEdge(tools.width, 278.5);
          expect(phones.left, greaterThan(tools.right));
        } else {
          sameEdge(phones.left, hero.left);
          sameEdge(tools.right, hero.right);
          expect(phones.top, greaterThanOrEqualTo(tools.bottom));
        }
        expect(
          tester.takeException(),
          isNull,
          reason: 'overview $width $locale $scale',
        );

        await visit(tester, strings.tools);
        final toolsCard = tester.getRect(toolList);
        sameEdge(toolsCard.left, hero.left);
        sameEdge(toolsCard.right, hero.right);
        confirmHeader(tester, toolsCard);
        final toolName = tester.getRect(
          inWidget(firstTool, find.text('Codex')),
        );
        final toolMark = tester.getRect(inWidget(firstTool, managedMark));
        final rowButtons = [
          inWidget(
            firstTool,
            find.widgetWithText(OutlinedButton, strings.configure),
          ),
          inWidget(
            firstTool,
            find.widgetWithText(TextButton, strings.testConnection),
          ),
          inWidget(firstTool, find.widgetWithText(TextButton, strings.disable)),
          inWidget(firstTool, find.byTooltip(strings.removeTool('Codex'))),
        ].map(tester.getRect).toList();
        sameEdge(
          rowButtons.first.left,
          iconsOnly ? toolsCard.left + 16 : toolName.left,
        );
        for (final (index, current) in rowButtons.indexed) {
          withinEdges(toolsCard, current);
          expect(current.top, greaterThan(toolName.bottom));
          expect(rowButtons.take(index).any(current.overlaps), isFalse);
        }
        final projectName = find.text(bridge.folderName);
        final projectList = find.byKey(
          const ValueKey('desktop-shared-projects-list'),
        );
        final projectRows = inWidget(projectList, find.byType(ListTile));
        final projectDivider = inWidget(projectList, find.byType(Divider));
        expect(inWidget(projectList, find.byType(Card)), findsOneWidget);
        expect(projectRows, findsNWidgets(2));
        expect(projectDivider, findsOneWidget);
        sameEdge(tester.getRect(projectList).left, hero.left);
        sameEdge(tester.getRect(projectList).right, hero.right);
        sameEdge(
          tester.getRect(projectRows.first).bottom,
          tester.getRect(projectDivider).top,
        );
        sameEdge(
          tester.getRect(projectRows.last).top,
          tester.getRect(projectDivider).bottom,
        );
        await tester.ensureVisible(projectName);
        await tester.pumpAndSettle();
        withinEdges(hero, tester.getRect(projectName));
        expect(projectName.hitTestable(), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'tools $width $locale $scale',
        );

        await visit(tester, strings.pairedPhones);
        final phoneCard = tester.getRect(firstPhone);
        confirmHeader(tester, phoneCard);
        sameEdge(phoneCard.left, hero.left);
        sameEdge(phoneCard.right, hero.right);
        final phoneName = tester.getRect(
          inWidget(firstPhone, find.text(bridge.firstPhoneName)),
        );
        final phoneMark = tester.getRect(inWidget(firstPhone, managedMark));
        final menu = tester.getRect(
          inWidget(firstPhone, find.byType(PopupMenuButton<String>)).first,
        );
        final lan = tester.getRect(
          find.byKey(
            const ValueKey((DesktopLayoutFixture.firstPhoneId, 'lan')),
          ),
        );
        final remote = tester.getRect(
          find.byKey(
            const ValueKey((DesktopLayoutFixture.firstPhoneId, 'remote')),
          ),
        );
        sameEdge(lan.left, iconsOnly ? phoneCard.left + 16 : phoneName.left);
        sameEdge(lan.left, rowButtons.first.left);
        sameEdge(phoneMark.left, toolMark.left);
        sameEdge(phoneName.left, toolName.left);
        sameEdge(remote.right, phoneCard.right - 16);
        expect(menu.left, greaterThanOrEqualTo(phoneName.right));
        expect(lan.top, greaterThan(phoneName.bottom));
        expect(lan.overlaps(remote), isFalse);
        withinEdges(phoneCard, lan);
        withinEdges(phoneCard, remote);
        expect(
          find.text('OnePlus 12'),
          phoneCount > 1 ? findsOneWidget : findsNothing,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'phones $width $locale $scale',
        );
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'compact management controls and the settings palette still work',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await start(tester, const Size(560, 700), 'zh', 1, 1);
      await visit(tester, strings.pairedPhones);
      final lan = find.byKey(
        const ValueKey((DesktopLayoutFixture.firstPhoneId, 'lan')),
      );
      await tester.ensureVisible(lan);
      await tester.tap(lan);
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.noAccess));
      await tester.pumpAndSettle();
      expect(bridge.phoneActions.single.$2['permission'], 'none');
      final menu = inWidget(
        firstPhone,
        find.byType(PopupMenuButton<String>),
      ).first;
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text(strings.renameLocally), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await visit(tester, strings.tools);
      final testButton = inWidget(
        firstTool,
        find.widgetWithText(TextButton, strings.testConnection),
      );
      await tester.ensureVisible(testButton);
      await tester.tap(testButton);
      await tester.pumpAndSettle();
      expect(bridge.requests, contains('test'));
      await visit(tester, strings.settings);
      final palette = inWidget(
        find.byKey(const ValueKey('desktop-appearance-card')),
        find.byTooltip(strings.palette),
      );
      await tester.ensureVisible(palette);
      await tester.tap(palette);
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.paletteName('mist')));
      await tester.pumpAndSettle();
      expect(bridge.requests, contains('appearance'));
      expect(tester.takeException(), isNull);
    },
  );
}
