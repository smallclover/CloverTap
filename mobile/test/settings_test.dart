import 'chinese_test_app.dart';
import 'dart:convert';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:clovertap_about/clovertap_about.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart' show FakeApi, FakeHost, fixturePairingBody, a, invite;

void main() {
  testWidgets(
      'launcher icon choices persist across settings visits and retry a failed switch',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('clovertap/app_icon');
    final messenger = tester.binding.defaultBinaryMessenger;
    var dark = false;
    var fail = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getDarkIcon') return dark;
      expect(call.method, 'setDarkIcon');
      if (fail) throw PlatformException(code: 'icon_preference');
      dark = call.arguments as bool;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Finder headerIcon(String color) => find.image(
        AssetImage('assets/icons/$color.png', package: 'clovertap_about'));
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    expect(headerIcon('white'), findsOneWidget);
    await _openSettings(tester);
    expect(find.text('白底 · 手机桌面'), findsOneWidget);
    Future<void> choose(String label) async {
      await tester.tap(find.text('应用图标'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('黑底');
    expect(dark, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(headerIcon('black'), findsOneWidget);
    await _openSettings(tester);
    expect(find.text('黑底 · 手机桌面'), findsOneWidget);
    fail = true;
    await choose('白底');
    expect(dark, isTrue);
    expect(find.text('图标切换失败，请重试'), findsOneWidget);
    fail = false;
    await choose('白底');
    expect(find.text('白底 · 手机桌面'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(headerIcon('white'), findsOneWidget);
  });

  testWidgets(
      'Android settings uses one system notification entry and keeps local data and version',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      DeviceBook.storageKey: jsonEncode({'devices': [], 'theme': 'minimal'}),
    });
    const channel = MethodChannel('clovertap/notifications');
    final launches = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'capabilities') {
        return {
          'enabled': true,
          'runningEnabled': false,
          'completedEnabled': true
        };
      }
      if (call.method == 'openSettings') launches.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    final book = tester.widget<MonitorHome>(find.byType(MonitorHome)).book;
    expect(book.theme, CloverTheme.minimal);
    await _openSettings(tester);
    expect(find.text('通知'), findsOneWidget);
    expect(find.text('数据与版本'), findsOneWidget);
    expect(find.text('启动页'), findsNothing);
    expect(find.text('主题'), findsNothing);
    expect(find.text('系统通知'), findsOneWidget);
    expect(find.text('已允许 · 有类别关闭'), findsOneWidget);
    for (final label in ['系统通知设置', '实时关注通知', '轮次完成通知', '后台会话提醒']) {
      expect(find.text(label), findsNothing);
    }

    await tester.tap(find.text('系统通知'));
    await tester.pumpAndSettle();
    expect(launches.single.arguments, isNull);

    await tester.tap(find.text('本机会话缓存'));
    await tester.pumpAndSettle();
    expect(find.text('清除本机会话缓存'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final aboutTile = find.widgetWithText(ListTile, '关于三叶窗');
    final versionLabel =
        (tester.widget<ListTile>(aboutTile).subtitle! as Text).data;
    await tester.tap(aboutTile);
    await tester.pumpAndSettle();
    final aboutPage =
        tester.widget<CloverAboutPage>(find.byType(CloverAboutPage));
    expect(versionLabel, '${aboutPage.version} · 版本号 ${aboutPage.buildNumber}');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('萌主题'));
    await tester.pumpAndSettle();
    expect(book.theme, CloverTheme.moe);
  });

  testWidgets('settings omits the startup preference even with a paired device',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = FakeHost('工作电脑');
    final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await (await book.pair(invite(a, '192.168.31.161'))).sync();
    await tester.pumpWidget(ChineseTestApp(
      theme: cloverThemeData(book.theme)
          .copyWith(platform: TargetPlatform.windows),
      home: MonitorHome(book: book),
    ));
    await tester.pumpAndSettle();
    await _openSettings(tester);

    expect(find.text('系统通知'), findsNothing);
    expect(find.text('启动页'), findsNothing);
    expect(find.text('本机会话缓存'), findsOneWidget);
    expect(find.text('关于三叶窗'), findsOneWidget);
  });
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('设置'));
  await tester.pumpAndSettle();
  expect(find.text('设置'), findsOneWidget);
}
