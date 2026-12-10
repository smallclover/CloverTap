import 'dart:async';

import 'package:clover_tap/bridge.dart';
import 'package:clover_tap/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  bool running = true;
  bool failPhoneRead = false;
  bool failPermission = false;
  Completer<Json>? nextPhoneRead;
  final phoneActions = <(String, Json)>[];
  Json? pairingRequest;
  String relayUrl = '';
  Json get state => {
    'host': '示例电脑',
    'running': running,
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
              'status': 'found',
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
        final pending = nextPhoneRead;
        nextPhoneRead = null;
        if (pending != null) return pending.future;
        if (failPhoneRead) throw StateError('synthetic list failure');
        return {'phones': phones};
      case 'setPhonePermission':
        phoneActions.add((op, values));
        if (failPermission) throw StateError('synthetic permission failure');
        final phone = phones.firstWhere((p) => p['id'] == values['phoneId']);
        (phone['permissions'] as Json)[values['channel'] as String] =
            values['permission'];
        return {'phones': phones};
      case 'renamePhone':
        phones.firstWhere((p) => p['id'] == values['phoneId'])['name'] =
            values['name'];
        return {'phones': phones};
      case 'revokePhone':
        phoneActions.add((op, values));
        phones.firstWhere((p) => p['id'] == values['phoneId'])['permissions'] =
            {'lan': 'none', 'remote': 'none'};
        return {'phones': phones};
      case 'removePhone':
        phoneActions.add((op, values));
        phones.removeWhere((p) => p['id'] == values['phoneId']);
        return {'phones': phones};
      case 'revokePhones':
        phoneActions.add((op, values));
        for (final phone in phones) {
          phone['permissions'] = {'lan': 'none', 'remote': 'none'};
        }
        return {'phones': phones};
      case 'unbindPhones':
        phoneActions.add((op, values));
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

class QuickBindBridge extends FixtureBridge {
  bool fail = false, pending = false;
  final attempts = <Json>[];

  @override
  Future<dynamic> call(String op, [Json values = const {}]) async {
    if (op == 'discover') {
      return {
        'tools': [
          {
            'id': pending ? 'opencode' : 'workbuddy',
            'name': pending ? 'OpenCode' : 'WorkBuddy',
            'kind': pending ? 'api' : 'directory',
            'status': 'found',
          },
        ],
      };
    }
    if (op == 'configureTool') {
      attempts.add(values);
      if (fail) throw StateError('synthetic binding failure');
      return <String, dynamic>{
        'bindingPending': pending,
        'tools': [values['tool']],
      };
    }
    return super.call(op, values);
  }
}

class QoderScopeBridge extends FixtureBridge {
  final writes = <Json>[];
  final sharedOnly = List.generate(
    6,
    (index) => {
      'id': 'shared-$index',
      'name': 'Other tool $index',
      'root': r'C:\other' + '$index',
    },
  );
  final choices = List.generate(
    9,
    (index) => {
      'id': 'qoder-$index',
      'name': 'Qoder project $index',
      'root': r'C:\qoder' + '$index',
    },
  );
  Json? retained;

  @override
  Future<dynamic> call(String op, [Json values = const {}]) async {
    if (op == 'discover')
      return {
        'tools': [
          {
            'id': 'qoder',
            'name': 'Qoder',
            'kind': 'directory',
            'status': 'found',
          },
        ],
      };
    if (op == 'preview') {
      return {
        'status': 'ready',
        'previewToken': 'qoder-preview',
        'projects': choices,
        'sharedProjects': sharedOnly,
        'scopeMode': 'discovered',
        'scopeProjects': [...choices, if (retained != null) retained!],
        'sessionCount': 9,
      };
    }
    if (op == 'configureTool') {
      writes.add(values);
      return {
        'tools': [values['tool']],
      };
    }
    return super.call(op, values);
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
    'Qoder all-to-one submits only the chosen source project and retains explicit old grants',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = QoderScopeBridge();
      Json saved = {
        'id': 'qoder',
        'enabled': true,
        'projectMode': 'discovered',
      };
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<Json>(
                  context: context,
                  builder: (_) => ToolSetup(
                    bridge: bridge,
                    configured: [saved],
                    original: saved,
                    revision: 'first',
                  ),
                ),
                child: const Text('打开来源管理'),
              ),
            ),
          ),
        ),
      );
      Future<void> enter() async {
        await tester.tap(find.text('打开来源管理'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('选择共享项目'));
        await tester.pumpAndSettle();
      }

      await enter();
      expect(find.text('Other tool 0'), findsNothing);
      await tester.tap(find.text('Qoder project 0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.writes.single['tool']['projectIds'], ['qoder-0']);
      expect(bridge.writes.single['previewToken'], 'qoder-preview');
      bridge.retained = {'id': 'earlier-project', 'unavailable': true};
      saved = {
        ...saved,
        'projectIds': ['earlier-project', 'qoder-0'],
      };
      await enter();
      await tester.scrollUntilVisible(
        find.text('此前共享的项目'),
        220,
        scrollable: find.byType(Scrollable).last,
      );
      final tile = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, '此前共享的项目'),
      );
      expect(tile.value, true);
      await tester.tap(find.text('此前共享的项目'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.writes.last['tool']['projectIds'], ['qoder-0']);
    },
  );

  testWidgets(
    'catalog binds a zero-session tool with one tap and can retry a failed request',
    (tester) async {
      final bridge = QuickBindBridge();
      Json? binding;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  binding = await showDialog<Json>(
                    context: context,
                    builder: (_) => ToolSetup(
                      bridge: bridge,
                      configured: const [],
                      revision: 'first',
                    ),
                  );
                },
                child: const Text('打开绑定'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开绑定'));
      await tester.pumpAndSettle();
      expect(find.text('与有权限的配对手机共享当前和未来项目的会话。'), findsOneWidget);
      bridge.fail = true;
      await tester.tap(find.text('绑定并共享全部'));
      await tester.pumpAndSettle();
      expect(binding, isNull);
      expect(bridge.attempts, hasLength(1));
      expect(find.textContaining('synthetic binding failure'), findsOneWidget);
      bridge.fail = false;
      await tester.tap(find.text('绑定并共享全部'));
      await tester.pumpAndSettle();
      expect(bridge.attempts, hasLength(2));
      expect(bridge.attempts.last, {
        'tool': {
          'id': 'workbuddy',
          'enabled': true,
          'projectMode': 'discovered',
        },
        'revision': 'first',
        'autoPreview': true,
      });
      expect(binding?['tools'], isNotEmpty);
    },
  );

  testWidgets(
    'catalog binds OpenCode once and explains how to recover an unavailable service',
    (tester) async {
      final bridge = QuickBindBridge()..pending = true;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<Json>(
                  context: context,
                  builder: (_) => ToolSetup(
                    bridge: bridge,
                    configured: const [],
                    revision: 'first',
                  ),
                ),
                child: const Text('打开绑定'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开绑定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('绑定并共享全部'));
      await tester.pumpAndSettle();
      expect(bridge.attempts, hasLength(1));
      expect(find.textContaining('已绑定 OpenCode'), findsOneWidget);
    },
  );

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
      await tester.tap(find.byTooltip('Paired phones'));
      await tester.pumpAndSettle();
      expect(find.text('Phone · 002B'), findsOneWidget);
      final lan = find.byKey(const ValueKey(('0000002a', 'lan')));
      final remote = find.byKey(const ValueKey(('0000002a', 'remote')));
      expect(tester.getTopLeft(lan).dy, lessThan(tester.getTopLeft(remote).dy));
      await tester.tap(remote);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PopupMenuItem<String>, 'Read and write'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Allow reading and writing'), findsOneWidget);
      language = 'ja';
      dispatcher.localesTestValue = const [Locale('ja')];
      await tester.pumpAndSettle();
      expect(
        find.text('$userName · ID 002Aにリモート経由の読み書きを許可しますか？'),
        findsOneWidget,
      );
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
      tester.view.physicalSize = const Size(531.25, 1050);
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
      expect(find.text('2'), findsOneWidget);
      expect(find.text('配对手机'), findsOneWidget);
      await tester.tap(find.text('配对手机'));
      await tester.pumpAndSettle();
      expect(bridge.pairingRequest, isEmpty);
      expect(find.text('局域网扫码'), findsNothing);
      expect(find.text('远程扫码'), findsNothing);
      await tester.tap(find.byTooltip('已配对手机'));
      await tester.pumpAndSettle();
      expect(find.text('管理所有设备'), findsOneWidget);
      await tester.tap(
        find.byKey(
          const ValueKey(('00000000000000000000000000000001', 'remote')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, '读写'));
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
      await tester.tap(find.byTooltip('管理 乙手机 · 编号 0002'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('解除配对…'));
      await tester.pumpAndSettle();
      expect(bridge.phones, hasLength(2));
      await tester.tap(find.text('解除配对'));
      await tester.pumpAndSettle();
      expect(bridge.phones.single['name'], '甲手机');
      await tester.tap(find.text('管理所有设备'));
      await tester.pumpAndSettle();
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
      expect(bridge.phoneActions.map((request) => request.$1), [
        'setPhonePermission',
        'removePhone',
        'revokePhones',
        'unbindPhones',
      ]);
      expect(bridge.phoneActions.first.$2, {
        'phoneId': '00000000000000000000000000000001',
        'channel': 'remote',
        'permission': 'readWrite',
      });
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.text('管理所有设备'), findsNothing);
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
      await tester.tap(find.byTooltip('概览'));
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
    'phone permissions survive cancellation, failure and an older poll',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'getLanguages'
            ? {
                'preference': 'en',
                'locales': ['en-US'],
              }
            : false,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const name =
          'A long name shared by both synthetic phones on this computer';
      final bridge = FixtureBridge()
        ..phones.addAll([
          {
            'id': 'first',
            'shortId': 'A101',
            'name': name,
            'lastConnection': {
              'channel': 'remote',
              'at': '2026-12-06T08:15:00Z',
            },
            'permissions': {'lan': 'readWrite', 'remote': 'read'},
          },
          {
            'id': 'second',
            'shortId': 'B202',
            'name': name,
            'permissions': {'lan': 'none', 'remote': 'futurePermission'},
          },
        ]);
      final initialRead = Completer<Json>();
      bridge.nextPhoneRead = initialRead;
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Paired phones'));
      await tester.pumpAndSettle();
      expect(find.text('Loading paired phones…'), findsOneWidget);
      initialRead.complete({'phones': bridge.phones});
      await tester.pumpAndSettle();
      expect(find.text(name), findsNWidgets(2));
      expect(find.text('ID A101'), findsOneWidget);
      expect(find.text('ID B202'), findsOneWidget);
      expect(find.textContaining('Last connected via Remote'), findsOneWidget);
      expect(find.text('No successful connections yet'), findsOneWidget);

      final lan = find.byKey(const ValueKey(('first', 'lan')));
      final remote = find.byKey(const ValueKey(('first', 'remote')));
      final secondRemote = find.byKey(const ValueKey(('second', 'remote')));
      Finder valueIn(Finder menu, String value) =>
          find.descendant(of: menu, matching: find.text(value));
      expect(valueIn(lan, 'Read and write'), findsOneWidget);
      expect(valueIn(remote, 'Read only'), findsOneWidget);
      expect(valueIn(secondRemote, 'Unknown'), findsOneWidget);
      expect(tester.getTopLeft(lan).dy, tester.getTopLeft(remote).dy);
      final semantics = tester.ensureSemantics();
      try {
        expect(
          find.bySemanticsLabel(
            '$name · ID A101 · Remote permissions · Read only',
          ),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }

      final remoteValue = tester.element(valueIn(remote, 'Read only'));
      for (var i = 0; i < 18 && !Focus.of(remoteValue).hasPrimaryFocus; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(Focus.of(remoteValue).hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Current · Read only'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(bridge.phoneActions, isEmpty);

      Future<void> select(Finder menu, String text) async {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<String>, text));
        await tester.pumpAndSettle();
      }

      await select(remote, 'Read and write');
      expect(
        find.textContaining('ID A101 to read and write via Remote?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(bridge.phoneActions, isEmpty);
      expect(valueIn(remote, 'Read only'), findsOneWidget);

      bridge.failPermission = true;
      await select(remote, 'No access');
      expect(find.text('synthetic permission failure'), findsOneWidget);
      expect(valueIn(remote, 'Read only'), findsOneWidget);
      bridge.failPermission = false;
      final stale = Completer<Json>();
      bridge.nextPhoneRead = stale;
      await tester.pump(const Duration(seconds: 2));
      await select(remote, 'No access');
      expect(valueIn(remote, 'No access'), findsOneWidget);
      stale.complete({
        'phones': [
          {
            ...bridge.phones.first,
            'permissions': {'lan': 'readWrite', 'remote': 'read'},
          },
          bridge.phones.last,
        ],
      });
      await tester.pumpAndSettle();
      expect(valueIn(remote, 'No access'), findsOneWidget);
      expect(valueIn(lan, 'Read and write'), findsOneWidget);
      expect(valueIn(secondRemote, 'Unknown'), findsOneWidget);
      expect(find.textContaining('Last connected via Remote'), findsOneWidget);
      expect(
        bridge.phoneActions.every(
          (request) =>
              request.$2['phoneId'] == 'first' &&
              request.$2['channel'] == 'remote',
        ),
        isTrue,
      );

      await tester.tap(find.byTooltip('Manage $name · ID B202'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Rename on this computer'),
        findsOneWidget,
      );
      expect(find.byType(PopupMenuItem<String>), findsNWidgets(3));
      await tester.tap(find.text('Revoke access…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revoke access'));
      await tester.pumpAndSettle();
      expect(bridge.phoneActions.last.$1, 'revokePhone');
      expect(bridge.phoneActions.last.$2, {'phoneId': 'second'});
      expect(bridge.phones, hasLength(2));
      expect(valueIn(secondRemote, 'No access'), findsOneWidget);
      expect(valueIn(lan, 'Read and write'), findsOneWidget);

      bridge.failPhoneRead = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('synthetic list failure'), findsOneWidget);
      expect(remote, findsNothing);
      bridge.failPhoneRead = false;
      bridge.running = false;
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Start the service to manage paired phones'),
        findsOneWidget,
      );
      expect(find.text('Manage all devices'), findsNothing);
      expect(
        tester
            .widgetList<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>),
            )
            .where((menu) => menu.tooltip?.startsWith('Manage ') == true)
            .every((menu) => !menu.enabled),
        isTrue,
      );
      bridge.running = true;
      bridge.phones.clear();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('No paired phones yet'), findsOneWidget);
      await tester.tap(find.text('Manage all devices'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpair all phones'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Pending QR codes will expire immediately'),
        findsOneWidget,
      );
      await tester.tap(find.text('Unpair'));
      await tester.pumpAndSettle();
      expect(bridge.phoneActions.last.$1, 'unbindPhones');
      expect(bridge.phoneActions.last.$2, isEmpty);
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
      expect(find.text('笔记一'), findsNothing);
      expect(find.text('绑定并共享全部'), findsOneWidget);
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
    await tester.tap(find.text('更改来源'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://example.test/',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('检测来源'));
    await tester.tap(find.text('检测来源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入本机回环'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).first,
      'http://127.0.0.1:4096',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('检测来源'));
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
    expect(bridge.entries.last['projectMode'], 'discovered');
    expect(bridge.entries.last['projectIds'], ['aaaaaaaaaaaaaaaaaaaaaaaa']);
    await tester.pumpWidget(const SizedBox());
  });
}
