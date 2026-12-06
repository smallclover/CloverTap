import 'package:clover_tap/bridge.dart';
import 'package:clover_tap/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

class FixtureBridge extends DesktopBridge {
  final entries = <Json>[
    {'id': 'codex', 'enabled': true},
  ];
  final requests = <String>[];
  final phones = <Json>[];
  final readPaths = <String>[];
  bool minimal = false;
  Json? pairingRequest;
  String relayUrl = '';
  Json get state => {
    'host': '示例电脑',
    'running': true,
    'started': true,
    'iroh': true,
    'lanUrls': ['https://192.168.1.20:39999'],
    'remoteState': 'ready',
    'relay': true,
    'relayUrl': relayUrl,
    'valid': true,
    'foreign': false,
    'roots': [],
    'tools': entries,
    'ip': '127.0.0.1',
    'port': 39999,
    'minimal': minimal,
    'revision': 'first',
    'adapters': [
      {'ip': '127.0.0.1', 'kind': 'wifi', 'name': '测试网络'},
    ],
  };
  @override
  Future<void> open(List<String> args) async {}
  @override
  Future<dynamic> call(String op, [Json values = const {}]) async {
    requests.add(op);
    switch (op) {
      case 'relay':
        relayUrl = values['url'] as String;
        return state;
      case 'testRelay':
        return {'ok': true, 'host': 'relay.example.test'};
      case 'pair':
        pairingRequest = values;
        return true;
      case 'discover':
        return {
          'tools': [
            {
              'id': 'codex',
              'kind': 'directory',
              'name': 'Codex',
              'status': 'found',
            },
            {
              'id': 'opencode',
              'kind': 'api',
              'name': 'OpenCode',
              'status': 'manual',
            },
            {
              'id': 'deepseek-harness',
              'kind': 'directory',
              'name': 'DeepSeek Harness',
              'status': 'found',
              'home': r'C:\demo\.dsh',
            },
          ],
        };
      case 'preview':
        return {
          'status': 'ready',
          'sessionCount': 1,
          'sharedProjects': [
            {
              'id': 'bbbbbbbbbbbbbbbbbbbbbbbb',
              'name': '原有项目',
              'root': r'C:\existing',
            },
          ],
          'projects': [
            {
              'id': 'aaaaaaaaaaaaaaaaaaaaaaaa',
              'name': 'DSH 示例',
              'root': r'C:\example',
            },
          ],
          'sessions': [
            {'title': '来源预览', 'projectId': 'aaaaaaaaaaaaaaaaaaaaaaaa'},
          ],
        };
      case 'configureTool':
        entries.add(values['tool']);
        return state;
      case 'listPhones':
        return {'phones': phones};
      case 'setPhonePermission':
        final phone = phones.firstWhere((p) => p['id'] == values['phoneId']);
        (phone['permissions'] as Json)[values['channel'] as String] =
            values['permission'];
        return {'phones': phones};
      case 'renamePhone':
        phones.firstWhere((p) => p['id'] == values['phoneId'])['name'] =
            values['name'];
        return {'phones': phones};
      case 'removePhone':
        phones.removeWhere((p) => p['id'] == values['phoneId']);
        return {'phones': phones};
      case 'revokePhones':
        for (final phone in phones) {
          phone['permissions'] = {'lan': 'none', 'remote': 'none'};
        }
        return {'phones': phones};
      case 'unbindPhones':
        phones.clear();
        return {'phones': phones};
      case 'theme':
        minimal = values['minimal'] == true;
        return state;
      case 'test':
        return 'empty';
      case 'tools':
        entries
          ..clear()
          ..addAll(rows(values['tools']));
        return state;
      case 'read':
        readPaths.add(values['path'] as String);
        return {
          'device': {
            'sourceStatus': {'codex': 'ready', 'deepseek-harness': 'ready'},
          },
        };
      default:
        return state;
    }
  }
}

class WorkspaceBridge extends FixtureBridge {
  @override
  Future<dynamic> call(String op, [Json values = const {}]) async {
    if (op != 'preview') return super.call(op, values);
    const first = 'aaaaaaaaaaaaaaaaaaaaaaaa',
        loose = 'd5a000000000000000000001';
    final group = values['projectId'] ?? first;
    final ids = group == first
        ? ['笔记一', '笔记二']
        : values['offset'] == null
        ? ['独立记录一', '独立记录二']
        : ['独立记录三'];
    return {
      'status': 'ready',
      'projectMode': 'workspaces',
      'sessionCount': 5,
      'sampleProjectId': group,
      'nextOffset': group == loose && values['offset'] == null ? 2 : null,
      'projects': [
        {
          'id': first,
          'name': '笔记工作区',
          'kind': 'workspace',
          'root': r'X:\offline',
          'sessionCount': 2,
        },
        {
          'id': loose,
          'name': '未分组',
          'kind': 'ungrouped',
          'root': '',
          'sessionCount': 3,
        },
      ],
      'sharedProjects': [
        {
          'id': 'bbbbbbbbbbbbbbbbbbbbbbbb',
          'name': '其他工具目录',
          'root': r'Y:\elsewhere',
        },
      ],
      'sessions': [
        for (final id in ids) {'id': id, 'title': id, 'projectId': group},
      ],
    };
  }
}

void main() {
  final dispatcher =
      TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
  setUp(() {
    dispatcher.localesTestValue = const [Locale('zh', 'CN')];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguages')
            return {
              'preference': 'system',
              'locales': ['zh-CN'],
            };
          if (call.method == 'ready' || call.method == 'getDarkIcon')
            return false;
          return null;
        });
  });
  tearDown(dispatcher.clearLocalesTestValue);

  testWidgets(
    'language preference survives restart and follows ordered system changes',
    (tester) async {
      String preference = 'system';
      var order = ['fr-FR', 'ja-JP', 'en-US'];
      List<dynamic> tray = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getLanguages':
            return {'preference': preference, 'locales': order};
          case 'saveLanguage':
            preference = call.arguments as String;
            return null;
          case 'setLabels':
            tray = call.arguments as List;
            return null;
          case 'getDarkIcon':
          case 'ready':
            return false;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bridge = FixtureBridge();
      Future<void> start() async {
        await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
        await tester.pumpAndSettle();
      }

      Future<void> select(String choice) async {
        await tester.tap(find.byKey(const ValueKey('desktopLanguage')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(SimpleDialog),
            matching: find.text(choice),
          ),
        );
        await tester.pumpAndSettle();
      }

      await start();
      expect(find.text('サービスは実行中です'), findsOneWidget);
      expect(tray, contains('スマートフォンをペアリング'));
      await tester.tap(find.text('設定').last);
      await tester.pumpAndSettle();
      await select('English');
      expect(preference, 'en');
      expect(tray, contains('Quit CloverTap'));
      expect(find.text('Language'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await start();
      expect(find.text('Service running'), findsOneWidget);
      await tester.tap(find.text('Pair a phone'));
      await tester.pumpAndSettle();
      expect(bridge.requests, contains('pair'));
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      await select('简体中文');
      expect(find.text('语言'), findsOneWidget);
      await select('跟随系统');
      expect(preference, 'system');
      expect(find.text('言語'), findsOneWidget);
      order = ['de-DE', 'zh-Hant-TW'];
      dispatcher.localesTestValue = const [Locale('de'), Locale('zh', 'TW')];
      await tester.pumpAndSettle();
      expect(find.text('语言'), findsOneWidget);
      order = ['de-DE'];
      dispatcher.localesTestValue = const [Locale('de')];
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'an open permission confirmation follows system language and keeps phone names and grants',
    (tester) async {
      tester.view.physicalSize = const Size(425, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var language = 'en';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getLanguages')
              return {
                'preference': 'system',
                'locales': [language],
              };
            if (call.method == 'ready' || call.method == 'getDarkIcon')
              return false;
            return null;
          });
      const userName = '手机 · 002A';
      final bridge = FixtureBridge()
        ..phones.addAll([
          {
            'id': '0000002a',
            'name': userName,
            'permissions': {'lan': 'read', 'remote': 'none'},
          },
          {
            'id': '0000002b',
            'name': '手机 · 002B',
            'nameKind': 'generated',
            'permissions': {'lan': 'read', 'remote': 'none'},
          },
        ]);
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Phone · 002B'), findsOneWidget);
      await tester.tap(find.byTooltip('Manage $userName'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remote permissions…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read and write'));
      await tester.pumpAndSettle();
      expect(find.text('Allow reading and writing'), findsOneWidget);
      language = 'ja';
      dispatcher.localesTestValue = const [Locale('ja')];
      await tester.pumpAndSettle();
      expect(find.text('${userName}にリモート経由の読み書きを許可しますか？'), findsOneWidget);
      await tester.tap(find.text('読み書きを許可'));
      await tester.pumpAndSettle();
      expect(bridge.phones.first['name'], userName);
      expect(bridge.phones.first['permissions']['remote'], 'readWrite');
      expect(bridge.phones.last['permissions']['remote'], 'none');
      expect(find.text('端末 · 002B'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'tests and saves Iroh relay settings with automatic connection status',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = FixtureBridge();
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Iroh 中继设置').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iroh 中继设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自建 Iroh'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'http://relay.example.test',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.requests, isNot(contains('relay')));
      await tester.enterText(
        find.byType(TextFormField),
        'https://relay.example.test',
      );
      await tester.tap(find.text('测试连接'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('relayTestResult')), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.relayUrl, 'https://relay.example.test');
      await tester.scrollUntilVisible(
        find.text('Iroh 中继设置').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iroh 中继设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iroh 官方'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.relayUrl, isEmpty);
      expect(find.text('局域网网卡'), findsNothing);
      expect(find.text('远程连接与中继'), findsNothing);
      expect(find.text('Iroh 中继设置'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'narrow desktop shows the icon preference, manages two phones and polls tool status only',
    (tester) async {
      tester.view.physicalSize = const Size(580, 800);
      tester.view.devicePixelRatio = 1.25;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var dark = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getLanguages')
          return {
            'preference': 'system',
            'locales': ['zh-CN'],
          };
        if (call.method == 'getDarkIcon') return dark;
        if (call.method == 'setDarkIcon') {
          dark = call.arguments as bool;
          return null;
        }
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bridge = FixtureBridge()
        ..phones.addAll([
          {
            'id': '00000000000000000000000000000001',
            'name': '甲手机',
            'permissions': {'lan': 'readWrite', 'remote': 'read'},
          },
          {
            'id': '00000000000000000000000000000002',
            'name': '乙手机',
            'permissions': {'lan': 'readWrite', 'remote': 'read'},
          },
        ]);
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();
      expect(find.text('CloverTap'), findsNothing);
      expect(find.text('已配对 2 台'), findsOneWidget);
      expect(find.text('配对手机'), findsOneWidget);
      await tester.tap(find.text('配对手机'));
      await tester.pumpAndSettle();
      expect(bridge.pairingRequest, isEmpty);
      expect(find.text('局域网扫码'), findsNothing);
      expect(find.text('远程扫码'), findsNothing);
      await tester.tap(find.text('已配对手机'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('管理 甲手机'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('远程权限…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('读写'));
      await tester.pumpAndSettle();
      expect((bridge.phones.first['permissions'] as Json)['remote'], 'read');
      await tester.tap(find.text('允许读写'));
      await tester.pumpAndSettle();
      expect(bridge.phones.first['permissions'], {
        'lan': 'readWrite',
        'remote': 'readWrite',
      });
      expect(bridge.phones.last['permissions'], {
        'lan': 'readWrite',
        'remote': 'read',
      });
      await tester.tap(find.byTooltip('管理 乙手机'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('解除配对…'));
      await tester.pumpAndSettle();
      expect(bridge.phones, hasLength(2));
      await tester.tap(find.text('解除配对'));
      await tester.pumpAndSettle();
      expect(bridge.phones.single['name'], '甲手机');
      final revoke = find.text('撤销全部手机授权');
      await tester.scrollUntilVisible(
        revoke,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(revoke);
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤销授权'));
      await tester.pumpAndSettle();
      expect(bridge.phones.single['permissions'], {
        'lan': 'none',
        'remote': 'none',
      });
      final unbind = find.text('解除全部手机配对');
      await tester.scrollUntilVisible(
        unbind,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(unbind);
      await tester.pumpAndSettle();
      await tester.tap(find.text('解除配对'));
      await tester.pumpAndSettle();
      expect(bridge.phones, isEmpty);
      final icon = find.text('应用图标');
      await tester.scrollUntilVisible(
        icon,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(icon);
      await tester.pumpAndSettle();
      await tester.tap(find.text('黑底'));
      await tester.pumpAndSettle();
      expect(dark, isTrue);
      final minimal = find.text('极简黑白');
      await tester.scrollUntilVisible(
        minimal,
        -70,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(minimal), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(minimal);
      await tester.pumpAndSettle();
      expect(bridge.minimal, isTrue);
      await tester.tap(find.text('概览').last);
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName == 'assets/icons/black.png',
        ),
        findsOneWidget,
      );
      expect(bridge.readPaths.toSet(), {'/v2/tool-status'});
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'desktop detects workspaces and shares only explicitly checked groups',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = WorkspaceBridge();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: ToolSetup(
              bridge: bridge,
              configured: const [],
              revision: 'first',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('DeepSeek Harness'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('检测来源'));
      await tester.pumpAndSettle();
      expect(find.text('笔记一'), findsNothing);
      await tester.tap(find.text('选择共享项目'));
      await tester.pumpAndSettle();
      expect(find.text('其他工具目录'), findsNothing);
      expect(find.text('已选择 0 个项目'), findsOneWidget);
      await tester.tap(find.text('未分组'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.entries.last['projectIds'], ['d5a000000000000000000001']);
    },
  );
  testWidgets('desktop configures a loopback tool and omits session content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bridge = FixtureBridge();
    await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
    await tester.pumpAndSettle();
    expect(find.text('电脑服务运行中'), findsOneWidget);
    expect(find.text('示例会话'), findsNothing);
    expect(find.text('查看会话'), findsNothing);
    await tester.tap(find.text('管理工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加工具'));
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek Harness'), findsOneWidget);
    await tester.tap(find.text('OpenCode'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://example.test/',
    );
    await tester.tap(find.text('检测来源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入本机回环'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).first,
      'http://127.0.0.1:4096',
    );
    await tester.tap(find.text('检测来源'));
    await tester.pumpAndSettle();
    expect(find.text('来源预览'), findsNothing);
    await tester.tap(find.text('选择共享项目'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 0 个项目'), findsOneWidget);
    await tester.tap(find.text('DSH 示例'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(bridge.entries.any((e) => e['id'] == 'opencode'), isTrue);
    expect(bridge.entries.last['projectIds'], ['aaaaaaaaaaaaaaaaaaaaaaaa']);
    await tester.pumpWidget(const SizedBox());
  });
}
