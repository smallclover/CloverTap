import 'package:clover_tap/bridge.dart';
import 'package:clover_tap/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FixtureBridge extends DesktopBridge {
  final entries = <Json>[
    {'id': 'codex', 'enabled': true},
  ];
  final requests = <String>[];
  final phones = <Json>[];
  final readPaths = <String>[];
  String? targetedPhone;
  bool minimal = false;
  Json followupPairing = {'error': 'no_paired_device'};
  String relayUrl = '';
  Json get state => {
    'host': '示例电脑',
    'running': true,
    'started': true,
    'iroh': true,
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
        phones.firstWhere((p) => p['id'] == values['phoneId'])['permission'] =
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
        phones.clear();
        return state;
      case 'theme':
        minimal = values['minimal'] == true;
        return state;
      case 'createFollowupPairingCode':
        targetedPhone = values['phoneId'] as String;
        return followupPairing;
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
  testWidgets(
    'sets a custom relay, restores the default, and confirms revocation',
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
      await tester.ensureVisible(find.text('高级连接设置'));
      await tester.tap(find.text('高级连接设置'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('远程中继'));
      await tester.tap(find.text('远程中继'));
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
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('https://relay.example.test'), findsOneWidget);
      await tester.ensureVisible(find.text('远程中继'));
      await tester.tap(find.text('远程中继'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iroh 官方'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(bridge.relayUrl, isEmpty);
      await tester.ensureVisible(find.text('撤销全部手机授权'));
      await tester.tap(find.text('撤销全部手机授权'));
      await tester.pumpAndSettle();
      expect(bridge.requests, isNot(contains('revokePhones')));
      await tester.tap(find.text('撤销授权'));
      await tester.pumpAndSettle();
      expect(bridge.requests.where((op) => op == 'revokePhones'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'follow-up authorization reports pairing errors and hides expired codes',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bridge = FixtureBridge()
        ..phones.add({
          'id': '00000000000000000000000000000001',
          'name': '演示手机',
          'permission': 'read',
        });
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('管理 演示手机'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('高级权限…'));
      await tester.pumpAndSettle();
      expect(bridge.requests, isNot(contains('createFollowupPairingCode')));
      await tester.tap(find.text('生成授权码'));
      await tester.pumpAndSettle();
      expect(find.text('这份手机绑定已不存在。'), findsOneWidget);
      expect(bridge.targetedPhone, bridge.phones.single['id']);

      bridge.followupPairing = {
        'code': '012345',
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(seconds: 5))
            .toIso8601String(),
      };
      await tester.tap(find.text('生成授权码'));
      await tester.pumpAndSettle();
      expect(find.text('012345'), findsOneWidget);
      expect(find.textContaining('有效至'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('012345'), findsNothing);
      expect(find.text('授权码已过期，请重新生成。'), findsOneWidget);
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
            'permission': 'read',
          },
          {
            'id': '00000000000000000000000000000002',
            'name': '乙手机',
            'permission': 'read',
          },
        ]);
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();
      expect(find.text('CloverTap'), findsNothing);
      expect(find.text('已配对 2 台'), findsOneWidget);
      await tester.tap(find.text('已配对手机'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('管理 甲手机'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('可追问（纯文字）'),
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(bridge.phones.map((p) => p['permission']), ['text', 'read']);
      await tester.tap(find.byTooltip('管理 乙手机'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('解除配对…'));
      await tester.pumpAndSettle();
      expect(bridge.phones, hasLength(2));
      await tester.tap(find.text('解除配对'));
      await tester.pumpAndSettle();
      expect(bridge.phones.single['name'], '甲手机');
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => false);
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
