import 'chinese_test_app.dart';
import 'dart:async';
import 'dart:convert';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:clovertap_about/clovertap_about.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, invite;

void main() {
  testWidgets('card deck groups two independent settings', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('zh', 'CN')
    ];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    await _openSettings(tester);

    final deck = find.text('卡包动效');
    final interval = find.text('自动播放间隔');
    final tapSetting = find.widgetWithText(SwitchListTile, '点击角色播放');
    expect(deck, findsOneWidget);
    expect(interval, findsNothing);
    expect(tapSetting, findsNothing);
    await tester.tap(deck);
    await tester.pumpAndSettle();
    expect(interval, findsOneWidget);
    expect(find.text('3 秒'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tapSetting).value, isTrue);
    await tester.tap(interval);
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭自动播放'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tapSetting).value, isTrue);
    await tester.tap(tapSetting);
    await tester.pumpAndSettle();
    expect(find.text('关闭自动播放'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tapSetting).value, isFalse);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(deck);
    await tester.pumpAndSettle();
    expect(find.text('关闭自动播放'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tapSetting).value, isFalse);

    final restored = DeviceBook();
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.portraitMotion, (seconds: 0, onTap: false));
  });

  testWidgets('background settings read Android state again on return',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('clovertap/notifications');
    final messenger = tester.binding.defaultBinaryMessenger;
    bool exempt = false, watching = false, launched = false;
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'capabilities':
          return {'enabled': true, 'runningEnabled': true};
        case 'backgroundStatus':
          reads++;
          return {'watching': watching, 'batteryExempt': exempt};
        case 'openBatterySettings':
          if (launched) return false;
          launched = true;
          return true;
        case 'requestPermission':
          fail('Opening background settings must not request permission');
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('zh', 'CN')
    ];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    await _openSettings(tester);
    await tester.scrollUntilVisible(find.text('后台连接与通知').hitTestable(), 100);
    await tester.tap(find.text('后台连接与通知'));
    await tester.pumpAndSettle();
    expect(find.text('当前未监看'), findsOneWidget);
    expect(find.text('系统优化生效中'), findsOneWidget);
    await tester.tap(find.text('打开系统电池设置'));
    await tester.pumpAndSettle();
    expect(launched, true);
    exempt = watching = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(reads, greaterThan(1));
    expect(find.text('正在监看'), findsOneWidget);
    expect(find.text('应用已获豁免'), findsOneWidget);
    await tester.tap(find.text('打开系统电池设置'));
    await tester.pumpAndSettle();
    expect(find.textContaining('查找电池或后台用量'), findsOneWidget);
  });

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
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('zh', 'CN')
    ];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    await _openSettings(tester);
    final iconRow = find.widgetWithText(ListTile, '应用图标');
    Finder iconValue(String label) =>
        find.descendant(of: iconRow, matching: find.text(label));
    expect(iconValue('白色'), findsOneWidget);
    expect(
        find.descendant(
            of: iconRow, matching: find.byIcon(Icons.grid_view_outlined)),
        findsOneWidget);
    expect(find.descendant(of: iconRow, matching: find.byType(Image)),
        findsNothing);
    Future<void> choose(String label) async {
      await tester.tap(find.text('应用图标'));
      await tester.pumpAndSettle();
      final previews = [
        for (final image in tester.widgetList<Image>(find.byType(Image)))
          if (image.image case AssetImage(:final assetName)) assetName,
      ];
      expect(
          previews,
          containsAll([
            'assets/branding/launcher_white.png',
            'assets/branding/launcher_black.png',
          ]));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('黑底');
    expect(dark, isTrue);
    expect(_settingsBrightness(tester), Brightness.light);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _openSettings(tester);
    expect(iconValue('黑色'), findsOneWidget);
    fail = true;
    await choose('白底');
    expect(dark, isTrue);
    expect(find.text('图标切换失败，请重试'), findsOneWidget);
    fail = false;
    await choose('白底');
    expect(iconValue('白色'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(dark, isFalse);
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

    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('zh', 'CN')
    ];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    final book = tester.widget<MonitorHome>(find.byType(MonitorHome)).book;
    expect(book.theme, CloverTheme.minimal);
    await _openSettings(tester);
    await tester.scrollUntilVisible(find.text('系统通知').hitTestable(), 100);
    expect(find.text('通知'), findsOneWidget);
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

    final cacheTile = find.text('本机会话缓存');
    await tester.scrollUntilVisible(cacheTile.hitTestable(), 80);
    expect(find.text('数据与版本'), findsOneWidget);
    await tester.tap(cacheTile);
    await tester.pumpAndSettle();
    expect(find.text('清除本机会话缓存'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final aboutTile = find.widgetWithText(ListTile, '关于 CloverTap');
    await tester.scrollUntilVisible(aboutTile.hitTestable(), 80);
    final aboutRow = tester
        .widgetList<Text>(
          find.descendant(of: aboutTile, matching: find.byType(Text)),
        )
        .map((text) => text.data)
        .toList();
    await tester.tap(aboutTile);
    await tester.pumpAndSettle();
    final aboutPage =
        tester.widget<CloverAboutPage>(find.byType(CloverAboutPage));
    expect(aboutRow, contains(aboutPage.version));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final mode = find.widgetWithText(SwitchListTile, '极简布局');
    await tester.scrollUntilVisible(mode.hitTestable(), 100);
    await tester.tap(mode);
    await tester.pumpAndSettle();
    expect(book.theme, CloverTheme.moe);
  });

  testWidgets(
      'appearance upgrades independently of legacy layout and launcher icon',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      DeviceBook.storageKey: jsonEncode({
        'devices': [],
        'theme': 'minimal',
        'language': 'zh',
        'portraitMotionSeconds': 10,
        'portraitMotionOnTap': false,
      }),
    });
    const channel = MethodChannel('clovertap/app_icon');
    final messenger = tester.binding.defaultBinaryMessenger;
    final iconWrites = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getDarkIcon') return false;
      iconWrites.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    await _openSettings(tester);
    final light = find.byKey(const ValueKey('appearance-light'));
    final dark = find.byKey(const ValueKey('appearance-dark'));
    expect(_settingsBrightness(tester), Brightness.light);
    expect(find.descendant(of: light, matching: find.byIcon(Icons.check)),
        findsOneWidget);
    await tester.tap(dark);
    await tester.pumpAndSettle();
    expect(_settingsBrightness(tester), Brightness.dark);
    expect(find.descendant(of: dark, matching: find.byIcon(Icons.check)),
        findsOneWidget);
    expect(iconWrites, isEmpty);

    final restored = DeviceBook();
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.appearance, CloverAppearance.dark);
    expect(restored.theme, CloverTheme.minimal);
    expect(restored.language, 'zh');
    expect(restored.portraitMotion, (seconds: 10, onTap: false));
  });

  testWidgets('cache sheet fills a short phone and confirms before clearing',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FlutterSecureStorage.setMockInitialValues({});
    final cache = _SettingsCache();
    final book = DeviceBook(cache: cache)..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await tester.pumpWidget(ChineseTestApp(
      theme: cloverThemeData(book.theme),
      home: MonitorHome(book: book),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
        ),
        child: child!,
      ),
    ));
    await tester.pumpAndSettle();
    await _openSettings(tester);
    final tile = find.widgetWithText(ListTile, '本机会话缓存');
    final clear = find.widgetWithText(OutlinedButton, '清除本机会话缓存');

    Future<void> openCache() async {
      await tester.scrollUntilVisible(tile.hitTestable(), 80);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(BottomSheet)).width, 320);
    }

    Future<void> confirmClear() async {
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    }

    await openCache();
    expect(find.text('正在统计占用'), findsOneWidget);
    cache.usage.complete(2048);
    await tester.pumpAndSettle();
    expect(find.text('已占用 2.0 KB'), findsOneWidget);
    await confirmClear();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(cache.clearCalls, 0);

    cache.usage = Completer<int>();
    await openCache();
    cache.usage.completeError(StateError('Cache unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法统计占用'), findsOneWidget);
    await confirmClear();
    cache.failClear = true;
    await tester.tap(find.text('清除缓存'));
    await tester.pumpAndSettle();
    expect(cache.clearCalls, 1);
    expect(find.text('本机会话缓存清除失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    cache.usage = Completer<int>();
    await openCache();
    cache.usage.complete(2048);
    await tester.pumpAndSettle();
    await confirmClear();
    cache.failClear = false;
    await tester.tap(find.text('清除缓存'));
    await tester.pumpAndSettle();
    expect(cache.clearCalls, 2);
    expect(find.text('本机会话缓存已清除'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings omits the startup preference even with a paired device',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = FakeHost('工作电脑');
    final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await (await book.pair(invite(a, '192.168.240.17'))).sync();
    await tester.pumpWidget(ChineseTestApp(
      theme: cloverThemeData(book.theme)
          .copyWith(platform: TargetPlatform.windows),
      home: MonitorHome(book: book),
    ));
    await tester.pumpAndSettle();
    await _openSettings(tester);

    expect(find.text('系统通知'), findsNothing);
    expect(find.text('启动页'), findsNothing);
    await tester.scrollUntilVisible(find.text('本机会话缓存'), 80);
    expect(find.text('本机会话缓存'), findsOneWidget);
    expect(find.text('关于 CloverTap'), findsOneWidget);
  });
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('nav-settings')));
  await tester.pumpAndSettle();
  expect(find.text('外观'), findsOneWidget);
}

Brightness _settingsBrightness(WidgetTester tester) =>
    Theme.of(tester.element(find.text('外观'))).brightness;

class _SettingsCache extends SessionCache {
  Completer<int> usage = Completer<int>();
  bool failClear = false;
  int clearCalls = 0;

  @override
  Future<int> usageBytes() => usage.future;

  @override
  Future<void> clear() async {
    clearCalls++;
    if (failClear) throw StateError('Cache unavailable');
  }
}
