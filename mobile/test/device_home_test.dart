import 'dart:async';
import 'dart:convert';
import 'dart:ui' show SemanticsAction;

import 'chinese_test_app.dart';

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodChannel, PlatformAssetBundle, rootBundle;

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/follows.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/model_art/model_art.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/notifications.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, access, b, invite, session;

class _ToolHost extends FakeHost {
  _ToolHost(this.toolId, this.toolName) : super('$toolName desktop');

  final String toolId;
  final String toolName;
  bool reportsModels = false;
  String primaryModel = 'gpt-current';
  String primaryFamily = 'gpt';
  Json? capabilities;

  Json get _tool => {
        'id': toolId,
        'name': toolName,
        if (capabilities != null) 'capabilities': capabilities,
      };

  @override
  Json get device => {
        ...super.device,
        'tools': [_tool],
      };

  @override
  List<Json> get sessions => [
        {
          ...session(
            id: reportsModels ? primaryModel : null,
            family: reportsModels ? primaryFamily : null,
          ),
          'source': toolId,
          'tool': _tool,
        },
        if (reportsModels)
          {
            ...session(id: 'qwen-earlier', family: 'qwen'),
            'id': 'another-thread',
            'source': toolId,
            'tool': _tool,
            'status': 'completed',
          },
      ];
}

class _FilterHost extends FakeHost {
  _FilterHost([String name = 'Filter desktop']) : super(name);
  final rows = <Json>[];
  Json? toolModels;
  Json? sourceStatus;
  List<String>? allowedProjects;
  bool includeOtherTool = false;
  @override
  List<Json> get sessions => rows;
  @override
  Json get device => {
        ...super.device,
        if (toolModels != null) 'toolModels': toolModels,
        if (sourceStatus != null) 'sourceStatus': sourceStatus,
        'tools': [
          {
            'id': 'codex',
            'name': 'Codex',
            'defaultModelFamily': 'gpt',
            if (allowedProjects case final ids?) 'projectIds': ids,
          },
          if (includeOtherTool) {'id': 'opencode', 'name': 'OpenCode'},
        ],
        'projects': [
          {'id': 'p-one', 'name': 'First project'},
          {'id': 'p-two', 'name': 'Second project'},
        ],
      };
  Json row(String title, String project, [String? model, String? family]) => {
        ...session(id: model, family: family),
        'id': title,
        'title': title,
        'projectId': project,
        'project': project == 'p-one' ? 'First project' : 'Second project',
        'source': 'codex-local',
        'tool': {'id': 'codex', 'name': 'Codex'},
      };
}

class _GridHost extends FakeHost {
  _GridHost(super.name, this.toolName);
  final String toolName;
  Json get tool => {'id': toolName.toLowerCase(), 'name': toolName};
  @override
  Json get device => {
        ...super.device,
        'tools': [tool]
      };
  @override
  List<Json> get sessions => [
        {...session(), 'tool': tool, 'title': '$name 的记录'},
      ];
}

class _BannerCache extends SessionCache {
  _BannerCache()
      : super(directory: () async => throw StateError('Widget test cache'));

  final _rows = <String, List<Json>>{};
  Completer<List<Json>>? listGate;

  @override
  Future<List<Json>> list(String host) async {
    if (listGate case final gate?) return gate.future;
    return _rows[host] ?? [];
  }

  @override
  Future<void> saveList(
      String host, (int, int) ticket, List<Json> sessions) async {
    if (stamp(host) == ticket) _rows[host] = sessions;
  }
}

class _BlockedNotices extends AndroidFollowNotices {
  @override
  Future<NoticeCapabilities> capabilities() async => const NoticeCapabilities();
  @override
  Future<NoticeCapabilities> requestPermission() => capabilities();
}

const _walletTools = {
  'codex': 'Codex',
  'deepseek-harness': 'DeepSeek Harness',
  'antigravity': 'Google Antigravity',
  'qoder': 'Qoder',
};

class _MixedToolsHost extends FakeHost {
  _MixedToolsHost([super.name = '工具卡测试电脑']);

  Json? sourceStatus;

  @override
  Json get device => {
        ...super.device,
        if (sourceStatus != null) 'sourceStatus': sourceStatus,
        'tools': [
          for (final tool in _walletTools.entries)
            {
              'id': tool.key,
              'name': tool.value,
              'projectIds': ['same-project'],
            },
        ],
        'toolModels': {
          'codex': {
            'modelId': 'gpt-6.2-sol',
            'modelFamily': 'gpt',
            'source': 'active',
            'modelSource': 'selected',
          },
          'deepseek-harness': {
            'modelId': 'deepseek-flash',
            'modelFamily': 'deepseek',
            'source': 'recent',
            'modelSource': 'reported',
          },
          'antigravity': {
            'modelId': 'gemini-pro-with-a-very-long-preview-model-identifier',
            'modelFamily': 'gemini',
            'source': 'configured',
          },
          'qoder': {
            'modelId': 'Auto',
            'source': 'recent',
            'modelSource': 'selected',
          },
        },
      };

  @override
  List<Json> get sessions => [
        for (final (index, tool) in _walletTools.entries.indexed)
          for (var i = 1; i <= index + 1; i++)
            {
              ...session(),
              'id': 'qa-$i',
              'title': '$name / ${tool.value} / $i',
              'tool': {'id': tool.key, 'name': tool.value},
            },
        {
          ...session(),
          'id': 'unshared',
          'title': 'Unshared conversation',
          'projectId': 'private',
          'tool': {'id': 'codex', 'name': 'Codex'},
        },
      ];
}

const _brandedTools = {
  'qoder': 'Qoder',
  'workbuddy': 'WorkBuddy',
  'antigravity': 'Google Antigravity',
};

class _BrandedToolsHost extends FakeHost {
  _BrandedToolsHost() : super('Brand test');

  String qoderModel = 'claude-sonnet-4-6';
  Map<String, Json>? toolModels;
  final rows = <Json>[];

  @override
  Json get device => {
        ...super.device,
        'tools': [
          for (final tool in _brandedTools.entries)
            {'id': tool.key, 'name': tool.value},
        ],
        'toolModels': toolModels ??
            {
              'qoder': {'modelId': qoderModel, 'source': 'configured'},
            },
      };

  @override
  List<Json> get sessions => rows;
}

void main() {
  testWidgets(
      'wallet bundles the four tool marks listed in the asset credits',
      (tester) async {
    for (final id in ['codex', 'opencode', 'deepseek-harness', 'claude-code']) {
      final data = await rootBundle.load('assets/tools/$id.png');
      expect(data.lengthInBytes, greaterThan(0));
    }
  });

  testWidgets('empty home offers pairing and opens gallery from More',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final book = DeviceBook(pairingBody: fixturePairingBody)..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await tester.pumpWidget(_themedHome(book, textScale: 1.35));
    await tester.pumpAndSettle();
    expect(find.text('还没有配对的电脑'), findsOneWidget);
    expect(find.text('工具卡包'), findsNothing);
    expect(find.text('角色图鉴'), findsNothing);
    expect(find.byKey(const ValueKey('nav-settings')), findsOneWidget);
    await _openHomeMenu(tester);
    final items = ['角色图鉴', '收藏卡册', '刷新设备'];
    final itemCenters = [
      for (final item in items) tester.getCenter(find.text(item)).dy
    ];
    expect(itemCenters, orderedEquals([...itemCenters]..sort()));
    await tester.tap(find.text('角色图鉴'));
    await tester.pumpAndSettle();
    expect(find.byType(CloverGalleryContent), findsOneWidget);
    expect(find.text('收藏卡册'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('还没有配对的电脑'), findsOneWidget);
    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    await _openHomeMenu(tester);
    expect(find.text('角色图鉴'), findsNothing);
    expect(find.text('收藏卡册'), findsNothing);
    expect(find.text('刷新设备'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final large in [false, true]) {
    testWidgets('home album keeps editions and wall position (large: $large)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          large ? const Size(320, 700) : const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 26, bottom: 8);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      FlutterSecureStorage.setMockInitialValues({});
      final book = DeviceBook(pairingBody: fixturePairingBody)
        ..foreground(false);
      addTearDown(book.dispose);
      final reduceMotion = ValueNotifier(true);
      addTearDown(reduceMotion.dispose);
      await book.restore();
      if (large) await book.setAppearance(CloverAppearance.dark);
      await tester.pumpWidget(DefaultAssetBundle(
        bundle: PlatformAssetBundle(),
        child: _themedHome(book,
            textScale: large ? 2 : 1, reducedMotion: reduceMotion),
      ));
      await tester.pumpAndSettle();

      Finder entry(String key) => find.byKey(ValueKey(key));
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await _openHomeMenu(tester);
      final entrance = entry('home-card-album');
      final gpt = entry('album-card-gpt');
      await tester.runAsync(() async {
        // Load the actual catalog through the independent home entry.
        await tap(entrance);
        final deadline = Stopwatch()..start();
        while (gpt.evaluate().isEmpty &&
            deadline.elapsed < const Duration(seconds: 3)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(find.byType(CloverGalleryContent), findsNothing);
      expect(find.text('17 位角色 · 20 张卡面'), findsOneWidget);
      final claude = entry('album-card-claude');
      final gemini = entry('album-card-gemini');
      final deepseek = entry('album-card-deepseek');
      expect(tester.getTopLeft(gpt).dy, tester.getTopLeft(claude).dy);
      if (!large) {
        expect(tester.getTopLeft(gemini).dy, tester.getTopLeft(deepseek).dy);
        expect(
            tester.getTopLeft(gpt).dy, lessThan(tester.getTopLeft(gemini).dy));
      }

      final stage = entry('album-stage');
      final creditRow = entry('album-credits');
      if (!large) {
        await tap(gpt);
        expect(tester.getSize(stage).height, closeTo(583, 22));
        expect(tester.getBottomLeft(creditRow).dy, closeTo(844 - 12, .1));
        expect(
            tester.getSize(entry('album-card-drag')).width, closeTo(351, .1));
        await tap(entry('album-preview-back'));
      }

      final wall = entry('album-wall');
      await tester.drag(wall, const Offset(0, -120));
      await tester.pumpAndSettle();
      final location = tester.getTopLeft(claude);
      await tap(claude);
      if (large) {
        tester.view.physicalSize = const Size(320, 600);
        await tester.pumpAndSettle();
      }
      expect(find.text('赏卡'), findsOneWidget);
      expect(find.byType(AndroidView), findsNothing);
      if (!large) {
        reduceMotion.value = false;
        await tester.pumpAndSettle();
        final card = entry('album-card-drag');
        final transform =
            find.descendant(of: card, matching: find.byType(Transform));
        List<double> matrix() =>
            tester.widget<Transform>(transform).transform.storage.toList();
        final resting = matrix();
        final gesture = await tester.startGesture(tester.getCenter(card));
        await gesture.moveBy(const Offset(0, 55));
        await tester.pumpAndSettle();
        expect(matrix(), isNot(resting));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(matrix(), resting);
        reduceMotion.value = true;
        await tester.pumpAndSettle();
      }
      final special = entry('album-edition-special');
      final previewScroll = find.descendant(
          of: entry('album-preview'), matching: find.byType(Scrollable));
      if (large) {
        expect(
            tester
                .state<ScrollableState>(previewScroll)
                .position
                .maxScrollExtent,
            greaterThan(0));
      }
      await tester.scrollUntilVisible(special, 130, scrollable: previewScroll);
      await tester.pumpAndSettle();
      await tap(special);
      expect(find.text('秋日太阳女神'), findsWidgets);
      expect(find.text('已按系统偏好显示静态卡面'), findsOneWidget);
      expect(find.byType(AndroidView), findsNothing);
      if (!large) {
        expect(tester.getBottomLeft(creditRow).dy, closeTo(844 - 12, .1));
        expect(tester.getSize(stage).height, greaterThan(400));
      }
      final credit = find.text('插画与出处');
      await tester.scrollUntilVisible(credit, 130, scrollable: previewScroll);
      await tester.pumpAndSettle();
      final stageBeforeCredits = tester.getRect(stage);
      await tap(credit);
      expect(tester.getRect(stage), stageBeforeCredits);
      expect(find.textContaining('holo-card-3d contributors'), findsOneWidget);
      if (large) {
        tester.view.physicalSize = const Size(320, 700);
        await tester.pumpAndSettle();
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(claude), location);
      expect(find.text('秋日太阳女神'), findsOneWidget);

      final filter = entry('album-filter-special');
      await tester.ensureVisible(filter);
      await tester.pumpAndSettle();
      await tap(filter);
      expect(gpt, findsNothing);
      expect([claude, gemini], everyElement(findsOneWidget));
      expect(find.text('SP'), findsOneWidget);
      expect(find.text('UR'), findsOneWidget);
      final wallScroll =
          find.descendant(of: wall, matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(deepseek, 100, scrollable: wallScroll);
      expect(find.text('SAR'), findsOneWidget);
      await tester.scrollUntilVisible(entry('album-filter-all'), -100,
          scrollable: wallScroll);
      await tap(entry('album-filter-all'));
      expect(gpt, findsOneWidget);
      expect(find.text('秋日太阳女神'), findsOneWidget);
      final wallBack = entry('album-wall-back');
      await tester.ensureVisible(wallBack);
      await tester.pumpAndSettle();
      await tap(wallBack);
      expect(entry('home-more').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('pasting a valid pairing code opens the newly paired wallet',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = FakeHost('New workstation');
    const scanMethod =
        MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
    const scanEvent =
        MethodChannel('dev.steenbakker.mobile_scanner/scanner/event');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(scanMethod, (call) async {
      return switch (call.method) {
        'state' => 0,
        'request' => false,
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(scanEvent, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(scanMethod, null);
      messenger.setMockMethodCallHandler(scanEvent, null);
    });
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('device-pair')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('nav-devices')).hitTestable(), findsNothing);
    expect(find.byType(TextField), findsNothing);
    final camera = find.byKey(const ValueKey('pair-open-camera'));
    expect(camera, findsOneWidget);
    await tester.tap(camera);
    await tester.pumpAndSettle();
    expect(find.textContaining('相机权限已关闭'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pair-method-paste')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pair-open-camera')), findsNothing);
    expect(find.text('粘贴电脑端生成的配对码'), findsOneWidget);
    await tester.enterText(find.byType(TextField), invite(a, '192.0.2.1'));
    await tester.pump();
    await tester.tap(find.text('连接'));
    await tester.pumpAndSettle();

    expect(book.device(a), isNotNull);
    expect(find.byType(PairScreen), findsNothing);
    expect(find.text('工具卡包'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'tool cards show the active model and prefer scoped server reports',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost();
    host.rows.addAll([
      {
        ...host.row('Active', 'p-one', 'gpt-6.2-sol', 'gpt'),
        'modelSource': 'reported',
        'status': 'running',
        'updatedAt': '2026-11-01T01:00:00Z',
      },
      {
        ...host.row('Newer', 'p-two', 'claude-sonnet-4-6', 'claude'),
        'status': 'completed',
        'updatedAt': '2026-11-01T02:00:00Z',
      },
    ]);
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();

    final card = _walletCard('codex');
    Finder textOnCard(String label) =>
        find.descendant(of: card, matching: find.text(label));
    String portrait() => tester
        .widget<CloverToolBackdrop>(
          find.descendant(of: card, matching: find.byType(CloverToolBackdrop)),
        )
        .toolId;
    expect(textOnCard('Codex'), findsOneWidget);
    expect(textOnCard('进行中会话使用的模型'), findsOneWidget);
    expect(textOnCard('GPT-6.2 Sol'), findsOneWidget);
    expect(portrait(), 'gpt');

    host.allowedProjects = ['p-one'];
    await monitor.sync();
    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('缓存会话 · 进行中会话使用的模型'), findsOneWidget);
    expect(textOnCard('GPT-6.2 Sol'), findsOneWidget);
    expect(textOnCard('Claude Sonnet 4.6'), findsNothing);
    host.offline = false;
    host.allowedProjects = null;

    host.toolModels = {
      'codex': {
        'modelId': 'auto',
        'actualModelId': 'google/gemini-3-pro',
        'source': 'active',
        'modelSource': 'selected',
      },
    };
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('Codex'), findsOneWidget);
    expect(textOnCard('活动会话选中'), findsOneWidget);
    expect(textOnCard('Auto'), findsOneWidget);
    expect(textOnCard('实际回复模型 · google/gemini-3-pro'), findsOneWidget);
    expect(portrait(), 'gemini');

    host.toolModels = {
      'codex': {
        'modelId': 'deepseek-v4-flash',
        'source': 'configured',
        'modelSource': 'selected',
      },
    };
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('新会话默认'), findsOneWidget);
    expect(textOnCard('DeepSeek V4 Flash'), findsOneWidget);
    expect(portrait(), 'deepseek');
    final restoredDevice = DeviceInfo.fromSaved(monitor.device!.toJson());
    expect(restoredDevice.toolModels?['codex']?.modelId, 'deepseek-v4-flash');
    expect(restoredDevice.toolModels?['codex']?.source.name, 'configured');

    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('缓存会话 · 新会话默认'), findsOneWidget);
    expect(textOnCard('DeepSeek V4 Flash'), findsOneWidget);
    expect(portrait(), 'deepseek');
    host.offline = false;

    host.toolModels = {};
    host.sourceStatus = {'codex': 'indexing'};
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('缓存会话 · 新会话默认'), findsOneWidget);
    expect(portrait(), 'deepseek');

    host.allowedProjects = ['p-two'];
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('模型未报告'), findsOneWidget);
    expect(portrait(), '');

    host.sourceStatus = {'codex': 'empty'};
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(textOnCard('模型未报告'), findsOneWidget);
    expect(textOnCard('暂无共享会话'), findsOneWidget);
    expect(portrait(), '');

    host.accessDenied = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(monitor.cardModels(monitor.sessions), isEmpty);
    expect(card, findsNothing);
  });

  testWidgets('new tool marks persist through a model switch and both themes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _BrandedToolsHost();
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();

    Finder mark(String id) => find.descendant(
          of: _walletHeader(id),
          matching: find.byKey(ValueKey('tool-brand-$id')),
        );
    void expectMarks() {
      for (final tool in _brandedTools.entries) {
        expect(mark(tool.key), findsOneWidget);
        expect(tester.widget<Icon>(mark(tool.key)).icon, Icons.terminal_rounded);
        expect(
            find.descendant(
                of: _walletHeader(tool.key), matching: find.text(tool.value)),
            findsOneWidget);
      }
    }

    String portrait() => tester
        .widget<CloverToolBackdrop>(
          find.descendant(
              of: _walletCard('qoder'),
              matching: find.byType(CloverToolBackdrop)),
        )
        .toolId;
    expectMarks();
    expect(portrait(), 'claude');
    host.qoderModel = 'gemini-3-pro';
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'gemini');
    expectMarks();

    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    expect(find.byType(CloverToolBackdrop), findsNothing);
    expectMarks();
    await tester.tap(_walletOpen('qoder'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tool-brand-qoder')), findsOneWidget);
  });

  testWidgets(
      'Qoder Flash model keeps its portrait and name live and from cache',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    Json evidence(String id, [String? reply]) => {
          'modelId': id,
          'modelSource': 'selected',
          'source': 'recent',
          if (reply != null) 'actualModelId': reply,
        };
    final reports = {
      'qoder': evidence('qfmodel'),
      'workbuddy': evidence('qfmodel'),
    };
    final qoder = evidence('qfmodel');
    final host = _BrandedToolsHost()
      ..toolModels = reports
      ..rows.add({
        ...session(),
        ...qoder,
        'source': 'qoder',
        'tool': {'id': 'qoder', 'name': 'Qoder'},
        'title': 'Qoder conversation',
      })
      ..turnFixture = {
        'epoch': 'qoder-fixture',
        'revision': 1,
        'reset': true,
        'turns': [
          {
            ...qoder,
            'id': 'qoder-turn',
            'order': 0,
            'status': 'completed',
            'messages': [
              {
                'id': 'qoder-reply',
                'role': 'assistant',
                'phase': 'final',
                'text': 'Qwen reply',
                'modelId': 'qfmodel',
                'modelSource': 'reported',
              },
            ],
          },
        ],
      };
    final cache = _BannerCache();
    DeviceBook buildBook() => DeviceBook(
          pairingBody: fixturePairingBody,
          buildApi: (pair) => FakeApi(pair, host),
          cache: cache,
        )..foreground(false);
    final live = buildBook();
    addTearDown(live.dispose);
    await live.restore();
    final monitor = await live.pair(invite(a, '192.168.240.17'));
    await monitor.sync();

    Future<void> openWallet(DeviceBook book) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_themedHome(book));
      await tester.pumpAndSettle();
      await tester.tap(_banner(a));
      await tester.pumpAndSettle();
    }

    void expectCard(String tool, String label, String family) {
      final card = _walletCard(tool);
      expect(find.descendant(of: card, matching: find.text(label)),
          findsOneWidget);
      final backdrop = find.descendant(
        of: card,
        matching: find.byType(CloverToolBackdrop),
      );
      expect(tester.widget<CloverToolBackdrop>(backdrop).toolId, family);
    }

    Future<void> syncQoder(String id, [String? actual]) async {
      reports['qoder'] = evidence(id, actual);
      await monitor.sync();
      await tester.pumpAndSettle();
    }

    await openWallet(live);
    expectCard('qoder', 'Qwen Flash', 'qwen');
    expectCard('workbuddy', 'qfmodel', '');
    expect(monitor.device!.toolModels!['qoder']!.modelId, 'qfmodel');

    await syncQoder('qfmodel-preview');
    expectCard('qoder', 'qfmodel-preview', '');
    await syncQoder('Auto');
    expectCard('qoder', 'Auto', '');
    await syncQoder('Auto', 'qfmodel');
    expectCard('qoder', 'Auto', 'qwen');
    expect(find.text('实际回复模型 · Qwen Flash'), findsOneWidget);
    await syncQoder('qfmodel');

    await tester.ensureVisible(_walletOpen('qoder'));
    await tester.tap(_walletOpen('qoder'));
    await tester.pumpAndSettle();
    await _openToolInfo(tester);
    expect(find.text('Qwen Flash'), findsOneWidget);
    await tester.tap(find.text('Qoder conversation'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Qwen Flash'), findsWidgets);
    final reply = find.byKey(const ValueKey('qoder-turn/qoder-reply'));
    expect(
        tester
            .widget<CloverModelAvatar>(find.descendant(
              of: reply,
              matching: find.byType(CloverModelAvatar),
            ))
            .family,
        'qwen');

    host.offline = true;
    final cold = buildBook();
    addTearDown(cold.dispose);
    await cold.restore();
    await openWallet(cold);
    await cold.device(a)!.sync();
    await tester.pumpAndSettle();
    expectCard('qoder', 'Qwen Flash', 'qwen');
    expectCard('workbuddy', 'qfmodel', '');
  });

  for (final (locale, label) in const [
    (Locale('zh', 'CN'), '实际回复模型未报告'),
    (Locale('en', 'US'), 'Reply model not reported'),
    (Locale('ja', 'JP'), '実際の応答モデルは未報告'),
  ]) {
    testWidgets(
        'unknown Auto reply fits the live and cached tool card ($locale)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      FlutterSecureStorage.setMockInitialValues({});
      final host = _FilterHost()
        ..rows.add({
          'id': 'same-thread',
          'source': 'codex-local',
          'tool': {'id': 'codex', 'name': 'Codex'},
          'project': 'First project',
          'projectId': 'p-one',
          'title': 'Automatic choice',
          'modelId': 'Auto',
          'modelSource': 'selected',
          'status': 'completed',
        })
        ..toolModels = {
          'codex': {
            'modelId': 'Auto',
            'modelSource': 'selected',
            'source': 'recent'
          },
        };
      final cache = _BannerCache();
      DeviceBook buildBook() => DeviceBook(
            pairingBody: fixturePairingBody,
            buildApi: (pair) => FakeApi(pair, host),
            cache: cache,
          )..foreground(false);
      final live = buildBook();
      addTearDown(live.dispose);
      await live.restore();
      final monitor = await live.pair(invite(a, '192.168.240.17'));
      await monitor.sync();

      Future<void> verifyCard(DeviceBook book) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(MaterialApp(
          locale: locale,
          supportedLocales: [locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: cloverThemeData(book.theme, appearance: book.appearance),
          home: MonitorHome(book: book),
        ));
        await tester.pumpAndSettle();
        await tester.tap(_banner(a));
        await tester.pumpAndSettle();
        final text = find.descendant(
            of: _walletCard('codex'), matching: find.text(label));
        expect(text, findsOneWidget);
        expect(
            find.descendant(
                of: _walletCard('codex'), matching: find.text('Auto')),
            findsOneWidget);
        expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
            isFalse);
      }

      await verifyCard(live);
      host.offline = true;
      final cold = buildBook();
      addTearDown(cold.dispose);
      await cold.restore();
      await verifyCard(cold);
      await cold.device(a)!.sync();
      await tester.pumpAndSettle();
      expect(
          find.descendant(of: _walletCard('codex'), matching: find.text(label)),
          findsOneWidget);
    });
  }

  testWidgets(
      'Auto filtering and reply evidence remain separate through reconnect',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost();
    void selectModel(String id, [String? actual]) {
      final evidence = {
        'modelId': id,
        'modelSource': 'selected',
        if (actual != null) 'actualModelId': actual,
      };
      host.rows
        ..clear()
        ..add({
          ...host.row('Model progression', 'p-one'),
          ...evidence,
          'id': 'same-thread',
          'status': 'running',
        });
      host.toolModels = {
        'codex': {...evidence, 'source': 'active'}
      };
    }

    selectModel('claude-first');
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();

    String portrait() => tester
        .widget<CloverToolBackdrop>(
          find.byType(CloverToolBackdrop),
        )
        .toolId;
    expect(portrait(), 'claude');
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();
    expect(portrait(), 'claude');
    selectModel('Auto');
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(portrait(), '');
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('实际回复模型未报告'), findsOneWidget);
    selectModel('Auto', 'gemini-last');
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'gemini');

    await tester.tap(_walletOpen());
    await tester.pumpAndSettle();
    await _openToolInfo(tester);
    expect(find.text('Auto（实际回复 gemini-last）'), findsOneWidget);
    await _openToolInfo(tester);
    await _openFilter(tester);
    await _selectFilterOption(tester, 'gemini-last');
    await _applyFilters(tester, 1);
    expect(find.text('Model progression'), findsOneWidget);

    Json turn(int order, String selection,
            {String? reply, bool running = false}) =>
        {
          'id': 'turn-$order',
          'order': order,
          'modelId': selection,
          'modelSource': 'selected',
          if (reply != null) 'actualModelId': reply,
          'status': running ? 'running' : 'completed',
          'messages': [
            {
              'id': 'reply',
              'role': 'assistant',
              'text': 'Fixture reply $order',
              if (reply != null) ...{
                'modelId': reply,
                'modelSource': 'reported'
              },
            },
          ],
        };
    host.turnFixture = {
      'epoch': 'fixture',
      'revision': 1,
      'reset': true,
      'turns': [
        turn(0, 'claude-first', reply: 'claude-first'),
        turn(1, 'Auto'),
        turn(2, 'Auto', reply: 'gemini-last', running: true),
      ],
    };
    await tester.tap(find.text('Model progression'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('实际回复模型 · gemini-last'), findsOneWidget);
    await tester.tap(find.textContaining('第 2 轮'));
    await tester.pumpAndSettle();
    final unknownReply = find.byKey(const ValueKey('turn-1/reply'));
    expect(
        tester
            .widget<CloverModelAvatar>(find.descendant(
              of: unknownReply,
              matching: find.byType(CloverModelAvatar),
            ))
            .family,
        isNull);
    expect(
        find.descendant(
            of: unknownReply, matching: find.textContaining('实际模型未报告')),
        findsNothing);
    await tester.tap(find.textContaining('第 1 轮'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('实际回复模型 · claude-first'), findsOneWidget);

    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.byTooltip('实际回复模型 · claude-first'), findsOneWidget);
    expect(find.text('离线缓存'), findsWidgets);
    host.offline = false;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('离线缓存'), findsNothing);
    expect(find.byTooltip('实际回复模型 · gemini-last'), findsOneWidget);
  });

  testWidgets('tool following is available from the list and in minimal layout',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _MixedToolsHost();
    final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await (await book.pair(invite(a, '192.168.240.17'))).sync();
    final follows = SessionFollows(book, _BlockedNotices());
    addTearDown(follows.dispose);
    await follows.restore();
    await tester.pumpWidget(
      SessionFollowsScope(follows: follows, child: _themedHome(book)),
    );
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();

    expect(find.byType(ToolWatchButton), findsNothing);
    await tester.tap(_walletOpen('codex'));
    await tester.pumpAndSettle();
    await _openToolInfo(tester);
    await tester.tap(find.byTooltip('关注Codex的全部会话'));
    await tester.pumpAndSettle();
    expect(follows.watchesTool(a, 'codex'), isTrue);
    await tester.tap(find.byTooltip('取消关注Codex的全部会话'));
    await tester.pumpAndSettle();
    expect(follows.watchesTool(a, 'codex'), isFalse);

    await tester.tap(_toolBack());
    await tester.pumpAndSettle();
    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    expect(find.byType(CloverToolBackdrop), findsNothing);
    expect(tester.getSize(_walletCard('codex')).height, 187);
    final watch = find.descendant(
        of: _walletCard('codex'), matching: find.byType(ToolWatchButton));
    await tester.tap(watch);
    await tester.pumpAndSettle();
    expect(follows.watchesTool(a, 'codex'), isTrue);
    expect(find.text('工具卡包'), findsOneWidget);
    follows.foreground(false);
  });

  for (final (width, textScale, dark, reduced) in const [
    (390.0, 1.0, false, false),
    (340.0, 1.0, false, true),
    (320.0, 2.0, true, true),
  ]) {
    testWidgets(
        'wallet entry, geometry and accessibility at $width dp and $textScale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      FlutterSecureStorage.setMockInitialValues({});
      final first = _MixedToolsHost();
      final second = _MixedToolsHost('另一台测试电脑');
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, pair.pin == a ? first : second),
        cache: _BannerCache(),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(invite(a, '192.168.240.17'));
      await monitor.sync();
      await (await book.pair(invite(b, '192.168.31.162'))).sync();
      if (dark) await book.setAppearance(CloverAppearance.dark);
      final reducedMotion = ValueNotifier(reduced);
      addTearDown(reducedMotion.dispose);
      await tester.pumpWidget(_themedHome(book,
          textScale: textScale, reducedMotion: reducedMotion));
      await tester.pumpAndSettle();
      await tester.tap(_banner(a));
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('wallet-stack-toggle'));
      final art = find.byKey(const ValueKey('wallet-portrait-codex'));
      final cards = _walletTools.keys.map(_walletCard).toList();
      final artRect =
          tester.getRect(art).shift(-tester.getTopLeft(cards.first));

      void expectGeometry({required bool stacked}) {
        for (final (index, card) in cards.indexed) {
          expect(tester.getSize(card).height, 187);
          final offset =
              tester.getTopLeft(card) - tester.getTopLeft(cards.first);
          expect(offset, Offset(0, index * (stacked ? -34.0 : 201.0)));
        }
        expect(tester.getRect(art).shift(-tester.getTopLeft(cards.first)),
            artRect);
        expect(find.byKey(const ValueKey('wallet-open-tool')).hitTestable(),
            findsNWidgets(stacked ? 1 : 4));
        expect(find.text(stacked ? '展开卡包' : '叠起卡包'), findsOneWidget);
      }

      Future<void> tapToggle() async {
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }

      Future<void> enterTool(String id, String host) async {
        await tester.ensureVisible(_walletOpen(id));
        await tester.tap(_walletOpen(id));
        await tester.pumpAndSettle();
        expect(_toolBack(), findsOneWidget);
        expect(find.text('$host / ${_walletTools[id]} / 1'), findsOneWidget);
        for (final other
            in _walletTools.entries.where((tool) => tool.key != id)) {
          expect(find.text('$host / ${other.value} / 1'), findsNothing);
        }
        expect(find.text('Unshared conversation'), findsNothing);
        await tester.tap(_toolBack());
        await tester.pumpAndSettle();
      }

      expectGeometry(stacked: false);
      for (final (index, entry) in _walletTools.entries.indexed) {
        final header = _walletHeader(entry.key);
        final data = tester.getSemantics(header).getSemanticsData();
        expect(data.label, '${entry.value} · ${index + 1} 个会话');
        expect(data.flagsCollection.isButton, isFalse);
        expect(data.flagsCollection.isFocusable, isFalse);
        expect(data.flagsCollection.hasExpandedState, isFalse);
        expect(data.hasAction(SemanticsAction.tap), isFalse);
        expect(data.hasAction(SemanticsAction.longPress), isFalse);
        expect(
            find.descendant(
                of: header,
                matching: find.byKey(ValueKey('tool-brand-${entry.key}'))),
            findsOneWidget);
      }
      expect(find.text('查看会话'), findsNWidgets(4));
      final qoder = _walletCard('qoder');
      final model = find.descendant(of: qoder, matching: find.text('Auto'));
      final source =
          find.descendant(of: qoder, matching: find.text('最近会话所选模型'));
      final detail =
          find.descendant(of: qoder, matching: find.text('实际回复模型未报告'));
      expect(
          find.descendant(
              of: _walletCard('deepseek-harness'),
              matching: find.text('最近使用的模型')),
          findsOneWidget);
      expect(tester.getBottomLeft(model).dy,
          lessThan(tester.getTopLeft(source).dy));
      expect(tester.getBottomLeft(source).dy,
          lessThanOrEqualTo(tester.getTopLeft(detail).dy));
      expect(tester.getBottomLeft(detail).dy,
          lessThan(tester.getTopLeft(_walletOpen('qoder')).dy));
      expect(tester.renderObject<RenderParagraph>(detail).didExceedMaxLines,
          isFalse);
      if (dark) {
        expect(
            Theme.of(tester.element(cards.first)).brightness, Brightness.dark);
      }

      final firstHeader = _walletHeader('codex');
      await tester.tap(firstHeader);
      await tester.longPress(firstHeader);
      await tester
          .tapAt(tester.getTopLeft(cards.first) + const Offset(10, 100));
      await tester.pumpAndSettle();
      expectGeometry(stacked: false);

      await tester.tap(toggle);
      await tester.pump();
      if (!reduced) {
        await tester.pump(const Duration(milliseconds: 100));
        final displacement = tester.getTopLeft(cards.first).dy -
            tester.getTopLeft(cards.last).dy;
        expect(displacement, allOf(greaterThan(-603), lessThan(102)));
        for (final card in cards) {
          expect(tester.getSize(card).height, 187);
        }
      }
      await tester.pumpAndSettle();
      expectGeometry(stacked: true);

      final rearStrip = tester.getTopLeft(cards.last) + const Offset(52, 23);
      await tester.tapAt(rearStrip);
      await tester.longPressAt(rearStrip);
      await tester.tap(firstHeader);
      await tester
          .tapAt(tester.getTopLeft(cards.first) + const Offset(10, 100));
      await tester
          .tapAt(tester.getTopLeft(cards.first) + Offset(width * .70, 110));
      await tester.pumpAndSettle();
      expectGeometry(stacked: true);
      expect(_walletOpen('qoder'), findsNothing);

      await enterTool('codex', first.name);
      expectGeometry(stacked: true);

      // Traverse to the front button and activate it from the keyboard.
      final frontButton = _walletOpen('codex');
      bool frontFocused() => tester
          .getSemantics(frontButton)
          .getSemanticsData()
          .flagsCollection
          .isFocused;
      for (var step = 0; step < 8 && !frontFocused(); step++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(frontFocused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('${first.name} / Codex / 1'), findsOneWidget);
      await tester.tap(_toolBack());
      await tester.pumpAndSettle();
      expectGeometry(stacked: true);
      for (var repeat = 0; repeat < 2; repeat++) {
        await tapToggle();
        expectGeometry(stacked: false);
        await tapToggle();
        expectGeometry(stacked: true);
      }
      await tapToggle();
      for (final id in _walletTools.keys) {
        await enterTool(id, first.name);
      }
      await tester.ensureVisible(toggle);
      await tapToggle();
      await tester.tap(find.text('我的设备'));
      await tester.pumpAndSettle();
      await tester.tap(_banner(b));
      await tester.pumpAndSettle();
      expectGeometry(stacked: false);
      await enterTool('codex', second.name);
      await tester.tap(find.text('我的设备'));
      await tester.pumpAndSettle();
      await tester.tap(_banner(a));
      await tester.pumpAndSettle();
      expectGeometry(stacked: true);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('wallet distinguishes live source states and cached lists',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _MixedToolsHost()
      ..sourceStatus = {
        'codex': 'indexing',
        'deepseek-harness': 'unavailable',
        'antigravity': 'empty',
      };
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();

    Finder inCard(String id, String text) =>
        find.descendant(of: _walletCard(id), matching: find.text(text));
    expect(inCard('codex', '正在索引'), findsOneWidget);
    expect(inCard('codex', '查看 1 个会话'), findsOneWidget);
    expect(inCard('deepseek-harness', '来源不可用'), findsOneWidget);
    expect(inCard('antigravity', '暂无共享会话'), findsOneWidget);
    expect(inCard('qoder', '4 个会话'), findsOneWidget);
    expect(inCard('qoder', '查看会话'), findsOneWidget);

    monitor.connection = Connection.connecting;
    // Rebuild under an appearance change without restoring the list.
    await book.setAppearance(CloverAppearance.dark);
    await tester.pumpAndSettle();
    expect(inCard('codex', '缓存'), findsOneWidget);
    expect(find.text('离线缓存'), findsNothing);

    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(inCard('codex', '离线缓存'), findsOneWidget);
    expect(inCard('codex', '查看 1 个会话'), findsOneWidget);
  });

  testWidgets(
      'tools group and lazily expose 43 sessions without mixing devices',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost();
    final now = DateTime.now();
    for (var i = 1; i <= 43; i++) {
      final day = i >= 40
          ? now.day
          : i >= 36
              ? now.day - 1
              : now.day - 3;
      host.rows.add({
        ...host.row('记录 $i', i.isEven ? 'p-one' : 'p-two', 'model-${i % 3}'),
        if (i == 1) 'id': 'same-thread',
        'updatedAt': DateTime(now.year, now.month, day, 7, i).toIso8601String(),
      });
    }
    final other = _GridHost('另一台电脑', 'OpenCode');
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, pair.pin == a ? host : other),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await (await book.pair(invite(a, '192.168.240.17'))).sync();
    await (await book.pair(invite(b, '192.168.31.162'))).sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    expect(find.text('记录 43'), findsNothing);
    await _enterTool(tester, a);
    expect(find.text('43 个会话'), findsOneWidget);
    await _openToolInfo(tester);
    expect(find.text('最近会话记录'), findsOneWidget);
    expect(find.text('model-1'), findsOneWidget);
    await _openToolInfo(tester);
    expect(find.text('07:43'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(tester.getTopLeft(find.text('记录 43')).dy,
        lessThan(tester.getTopLeft(find.text('记录 42')).dy));
    expect(find.textContaining('查看全部'), findsNothing);
    final oldest = find.text('记录 1');
    expect(oldest, findsNothing);
    await tester.dragUntilVisible(
        oldest, find.byType(CustomScrollView), const Offset(0, -490));
    await tester.pumpAndSettle();
    expect(oldest.hitTestable(), findsOneWidget);
    await tester.tap(oldest);
    await tester.pumpAndSettle();
    expect(find.textContaining('Reply from Filter desktop'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(oldest.hitTestable(), findsOneWidget);
    await _returnToDevices(tester);
    await _enterTool(tester, b);
    expect(find.text('另一台电脑 的记录'), findsOneWidget);
    await _returnToDevices(tester);

    expect(find.text('已固定的会话'), findsNothing);
    expect(find.text('记录 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final theme in CloverTheme.values) {
    testWidgets(
        'tool filters intersect and restore model and project (${theme.name})',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 930);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      final host = _FilterHost()..includeOtherTool = true;
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, host),
        cache: _BannerCache(),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      await book.setTheme(theme);
      final monitor = await book.pair(invite(a, '192.168.240.17'));
      await monitor.sync();
      await tester.pumpWidget(_themedHome(book, textScale: 1.4));
      await tester.pumpAndSettle();
      await _enterTool(tester, a, tool: 'codex');
      expect(find.text('暂无已同步会话'), findsOneWidget);
      final expressive = theme == CloverTheme.moe;
      if (expressive) await _openToolInfo(tester);
      expect(find.text('模型未报告'), findsOneWidget);
      if (expressive) await _openToolInfo(tester);

      host.rows.addAll([
        host.row('Matching conversation', 'p-one', 'gpt-6.2-sol', 'gpt'),
        host.row('Different model', 'p-one', 'other-model'),
        host.row('Different project', 'p-two', 'gpt-6.2-sol', 'gpt'),
        host.row('Unreported model', 'p-one'),
        {
          ...host.row('Different tool', 'p-one', 'gpt-6.2-sol', 'gpt'),
          'source': 'opencode',
          'tool': {'id': 'opencode', 'name': 'OpenCode'},
        },
      ]);
      await monitor.sync();
      await tester.pumpAndSettle();
      expect(find.text('4 个会话'), findsOneWidget);
      expect(find.text('Different tool'), findsNothing);
      await _openFilter(tester);
      expect(find.text('筛选会话'), findsOneWidget);
      await _selectFilterOption(tester, 'GPT-6.2 Sol');
      expect(find.text('查看 2 个会话'), findsOneWidget);
      await _selectFilterOption(tester, 'First project');
      await _applyFilters(tester, 1);
      if (expressive) await _openToolInfo(tester);
      expect(find.text('筛选模型'), findsOneWidget);
      if (expressive) await _openToolInfo(tester);
      expect(find.text('Matching conversation').hitTestable(), findsOneWidget);
      expect(find.text('Different project'), findsNothing);
      expect(find.text('Different model'), findsNothing);
      expect(find.byType(CloverToolBackdrop), findsNothing);
      const activeLabel = '筛选 · 2';

      await tester.tap(find.text('Matching conversation'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetail), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(activeLabel), findsOneWidget);
      await tester.tap(_toolBack());
      await tester.pumpAndSettle();
      await tester.tap(_walletOpen('codex'));
      await tester.pumpAndSettle();
      expect(find.text(activeLabel), findsOneWidget);

      await _openFilter(tester);
      await _selectFilterOption(tester, '所有项目');
      expect(find.text('查看 2 个会话'), findsOneWidget);
      await tester.tap(find.text('重置'));
      await tester.pumpAndSettle();
      expect(find.text('查看 4 个会话'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭筛选'));
      await tester.pumpAndSettle();
      expect(find.text('1 个会话'), findsOneWidget);
      if (!expressive) {
        await tester.tap(find.byTooltip('清除 First project 筛选'));
        await tester.pumpAndSettle();
        expect(find.text('2 个会话'), findsOneWidget);
      }
      await _openFilter(tester);
      await tester.tap(find.text('重置'));
      await tester.pumpAndSettle();
      await _applyFilters(tester, 4);
      if (!expressive) expect(find.text('最近会话记录'), findsOneWidget);
      expect(find.text(activeLabel), findsNothing);
      expect(find.text('4 个会话'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'a tool bell toggles once without opening the card and offers system notification settings',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = FakeHost('电脑');
    final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    final follows = SessionFollows(book, _BlockedNotices());
    addTearDown(follows.dispose);
    int opens = 0;
    await tester.pumpWidget(ChineseTestApp(
        home: Scaffold(
            body: InkWell(
      onTap: () => opens++,
      child: ToolWatchButton(
          follows: follows, monitor: monitor, tool: monitor.tools.single),
    ))));
    expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);
    await tester.tap(find.byType(IconButton));
    expect(opens, 0);
    await follows.restore();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关注OpenCode的全部会话'));
    await tester.pumpAndSettle();
    expect(follows.watchesTool(a, 'opencode'), isTrue);
    expect(find.textContaining('现有及后续新增的会话'), findsOneWidget);
    expect(find.text('通知设置'), findsOneWidget);
    await tester.tap(find.byTooltip('取消关注OpenCode的全部会话'));
    await tester.pumpAndSettle();
    expect(follows.watchesTool(a, 'opencode'), isFalse);
    expect(find.textContaining('单独关注的会话'), findsOneWidget);
    expect(opens, 0);
    expect(tester.takeException(), isNull);
  });

  test('light and dark appearances preserve the character palette semantics',
      () {
    final moe = cloverThemeData(CloverTheme.moe);
    expect(moe.scaffoldBackgroundColor, Colors.white);
    expect(moe.colorScheme.surface, const Color(0xfff6f6f6));
    expect(moe.colorScheme.primary, const Color(0xff086b52));
    expect(moe.colorScheme.primaryContainer, const Color(0xffe9e9ea));
    expect(moe.colorScheme.error, const Color(0xffa03b46));
    final action = moe.filledButtonTheme.style!;
    expect(action.backgroundColor!.resolve({}), const Color(0xff086b52));
    expect(action.backgroundColor!.resolve({WidgetState.pressed}),
        const Color(0xff08674f));
    expect(action.backgroundColor!.resolve({WidgetState.disabled}),
        const Color(0xffe9e9ea));
    expect(action.side!.resolve({WidgetState.focused})!.color,
        moe.colorScheme.primary);
    final dark =
        cloverThemeData(CloverTheme.moe, appearance: CloverAppearance.dark);
    expect(dark.scaffoldBackgroundColor, const Color(0xff181818));
    expect(dark.colorScheme.surface, const Color(0xff252525));
    final mono = cloverThemeData(CloverTheme.minimal);
    expect(mono.scaffoldBackgroundColor, Colors.white);
    expect(mono.colorScheme.primary, const Color(0xff151515));
    expect(mono.colorScheme.error, moe.colorScheme.error);
    for (final color in [
      mono.colorScheme.primaryContainer,
      mono.colorScheme.outlineVariant,
      mono.popupMenuTheme.color!,
      mono.dialogTheme.backgroundColor!,
    ]) {
      expect(color.r, color.g);
      expect(color.g, color.b);
    }
  });

  for (final (toolId, toolName, family) in [
    ('codex', 'Codex', 'gpt'),
    ('claude-code', 'Claude Code', 'claude'),
    ('deepseek-harness', 'DeepSeek Harness', 'deepseek'),
    ('glm', 'GLM', 'glm'),
  ]) {
    testWidgets(
      '$toolName uses neutral card art until a model is reported and keeps its tool gallery',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        FlutterSecureStorage.setMockInitialValues({});
        final host = _ToolHost(toolId, toolName);
        final book = DeviceBook(
            pairingBody: fixturePairingBody,
            buildApi: (pair) => FakeApi(pair, host))
          ..foreground(false);
        addTearDown(book.dispose);
        await book.restore();
        final monitor = await book.pair(invite(a, '192.168.240.17'));
        await monitor.sync();
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: PlatformAssetBundle(),
            child: _themedHome(book),
          ),
        );
        await tester.pumpAndSettle();

        final artwork = find.byType(CloverToolArtwork);
        expect(find.byKey(const ValueKey('home-more')), findsOneWidget);

        expect(find.text('设备工具'), findsNothing);
        expect(tester.getSize(_banner(a)).width, greaterThan(320));
        expect(artwork, findsNothing);
        final backdrop = find.byType(CloverToolBackdrop);
        await tester.tap(_banner(a));
        await tester.pumpAndSettle();
        expect(artwork, findsNothing);
        expect(tester.widget<CloverToolBackdrop>(backdrop).toolId, '');
        expect(find.text('$toolName 的会话'), findsNothing);
        expect(
          find.text(toolId == 'codex' ? 'Claude Code' : 'Codex'),
          findsNothing,
        );
        await tester.tap(_walletOpen());
        await tester.pumpAndSettle();
        expect(_toolBack(), findsOneWidget);
        await _openToolInfo(tester);
        expect(tester.widget<CloverToolBackdrop>(backdrop).toolId, '');
        expect(find.text('模型未报告'), findsOneWidget);
        expect(find.text('会话').hitTestable(), findsOneWidget);
        expect(find.byType(CloverModelProfile), findsNothing);

        final galleryArt = find.byKey(ValueKey('gallery-hero-artwork-$family'));
        await tester.runAsync(() async {
          // Open the route in the real async zone so its asset load starts there.
          await tester.tap(find.byTooltip('立绘与出处'));
          await tester.pump();
          final timeout = Stopwatch()..start();
          while (galleryArt.evaluate().isEmpty &&
              timeout.elapsed < const Duration(seconds: 3)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<CloverGalleryContent>(find.byType(CloverGalleryContent))
              .initialFamily,
          family,
        );

        expect(
          galleryArt,
          findsOneWidget,
          reason: find
              .descendant(
                of: find.byType(CloverGalleryContent),
                matching: find.byType(Text),
              )
              .evaluate()
              .map((element) => (element.widget as Text).data)
              .join(' | '),
        );
        expect(find.byKey(ValueKey('gallery-thumb-$family')).hitTestable(),
            findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
        expect(_toolBack(), findsOneWidget);

        host.reportsModels = true;
        await monitor.sync();
        await tester.pumpAndSettle();
        expect(find.text('gpt-current'), findsOneWidget);
        host.primaryModel = 'gemini-reported-later';
        host.primaryFamily = 'gemini';
        await monitor.sync();
        await tester.pumpAndSettle();
        expect(find.text('gemini-reported-later'), findsOneWidget);
        expect(tester.widget<CloverToolBackdrop>(backdrop).toolId, 'gemini');

        await book.setTheme(CloverTheme.minimal);
        await tester.pumpAndSettle();
        expect(backdrop, findsNothing);
        expect(find.byTooltip('立绘与出处'), findsNothing);
        expect(find.text('gemini-reported-later'), findsOneWidget);
        expect(find.text('设备'), findsNothing);
        expect(find.text('会话').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
      'an unknown registered source uses its generic artwork and declared reader capabilities',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _ToolHost('antigravity', 'Future tool')
      ..capabilities = {
        'history': true,
        'images': false,
        'activity': false,
        'completion': false,
      };
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: SessionCache(
        directory: () async => throw StateError('Test has no cache directory'),
      ),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();
    await tester.tap(_walletOpen());
    await tester.pumpAndSettle();
    await _openToolInfo(tester);
    expect(
        tester
            .widget<CloverToolBackdrop>(find.byType(CloverToolBackdrop))
            .toolId,
        '');
    expect(find.text('模型未报告'), findsOneWidget);
    expect(find.byTooltip('立绘与出处'), findsNothing);
    await _openToolInfo(tester);
    await tester.tap(find.text('Saved conversation'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Reply from Future tool desktop'), findsOneWidget);
    expect(find.text('关注与通知'), findsNothing);
  });

  testWidgets(
      'legacy shortcuts open the device home and tool filters preserve exact model identity',
      (tester) async {
    final storage = const FlutterSecureStorage();
    FlutterSecureStorage.setMockInitialValues({
      DeviceBook.storageKey: jsonEncode({
        'devices': [SavedDevice(access(a, '192.168.240.17')).toJson()],
        'theme': 'moe',
        'startup': {'host': a, 'tool': 'codex'},
        'pinned': [
          {'host': a, 'session': 'an unreadable old snapshot'},
        ],
      }),
    });
    final host = _FilterHost();
    host.rows.addAll([
      host.row('Standard', 'p-one', 'gpt-6.2-sol', 'gpt'),
      host.row('Alternate provider', 'p-two', 'vendor/gpt-6.2-sol', 'gpt'),
      host.row('Vision', 'p-one', 'qwen/qwen3-vl'),
      host.row('Unreported', 'p-one'),
    ]);
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = book.device(a)!;
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    expect(find.text('我的设备'), findsOneWidget);
    expect(_toolBack(), findsNothing);
    expect(find.text('已固定的会话'), findsNothing);
    await book.setTheme(CloverTheme.minimal);
    final saved =
        jsonDecode((await storage.read(key: DeviceBook.storageKey))!) as Json;
    expect(saved.keys,
        unorderedEquals(['theme', 'devices', 'language', 'appearance']));
    expect(saved['theme'], 'minimal');
    expect(book.device(a)?.pairing?.key, access(a, '192.168.240.17').key);
    await book.setTheme(CloverTheme.moe);
    await tester.pumpAndSettle();
    await _enterTool(tester, a);
    expect(find.text('4 个会话'), findsOneWidget);
    await _openFilter(tester);
    await _selectFilterOption(tester, 'vendor/gpt-6.2-sol');
    await _applyFilters(tester, 1);
    expect(find.text('Alternate provider'), findsOneWidget);
    expect(find.text('Standard'), findsNothing);
    await _openToolInfo(tester);
    expect(
        tester
            .widget<CloverToolBackdrop>(find.byType(CloverToolBackdrop))
            .toolId,
        'gpt');

    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 1'), findsOneWidget);
    expect(find.text('Alternate provider'), findsOneWidget);
    host.offline = false;
    final removed = host.rows.removeAt(1);
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 1'), findsNothing);
    host.rows.add(removed);
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 1'), findsNothing);
    expect(find.text('4 个会话'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'device portrait follows the latest model across tools and offline cold starts',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost()..includeOtherTool = true;
    Json row(String title, String? model, String? family, int day,
            {bool openCode = false}) =>
        {
          ...host.row(title, 'p-one', model, family),
          if (openCode) 'tool': {'id': 'opencode', 'name': 'OpenCode'},
          'updatedAt': DateTime.utc(2026, 12, day).toIso8601String(),
        };
    host.rows.addAll([
      row('newest', 'anthropic/claude-sonnet-5-5', null, 4, openCode: true),
      row('older', 'gpt-6.2-sol', 'gpt', 2),
    ]);

    final cache = _BannerCache();
    DeviceBook book() => DeviceBook(
          pairingBody: fixturePairingBody,
          buildApi: (pair) => FakeApi(pair, host),
          cache: cache,
        )..foreground(false);
    final original = book();
    addTearDown(original.dispose);
    await original.restore();
    final monitor = await original.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(original));
    await tester.pumpAndSettle();
    final backdrop = find.descendant(
      of: _banner(a),
      matching: find.byType(CloverToolBackdrop),
    );
    String portrait() => tester.widget<CloverToolBackdrop>(backdrop).toolId;
    String portraitAsset() {
      final image = tester.widget<Image>(
        find.descendant(of: backdrop, matching: find.byType(Image)),
      );
      return (image.image as AssetImage).assetName;
    }

    expect(portrait(), 'claude');
    expect(find.text('Claude Sonnet 5.5'), findsOneWidget);

    host.rows.add(row('latest', 'deepseek-v4-flash', 'deepseek', 5));
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'deepseek');
    expect(find.text('DeepSeek V4 Flash'), findsOneWidget);

    host.offline = true;
    final restored = book();
    addTearDown(restored.dispose);
    await restored.restore();
    await restored.device(a)!.sync();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_themedHome(restored));
    await tester.pumpAndSettle();
    expect(portrait(), 'deepseek');
    expect(find.text('DeepSeek V4 Flash'), findsOneWidget);

    host.offline = false;
    final live = restored.device(a)!;
    host.rows.add(row('unknown', 'private/model-z', null, 6));
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), isEmpty);
    expect(find.text('private/model-z'), findsOneWidget);
    expect(portraitAsset(), 'assets/models/terminal-device-portrait.webp');

    host.rows.add(row('doubao', 'doubao-current', 'doubao', 7));
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'doubao');
    expect(portraitAsset(), 'assets/models/doubao-device-portrait.webp');

    host.rows.add(row('unreported', null, null, 8, openCode: true));
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), isEmpty);
    expect(find.text('模型未报告'), findsOneWidget);

    host.rows.clear();
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), isEmpty);
    expect(find.text('模型未报告'), findsOneWidget);
  });

  for (final known in [true, false]) {
    testWidgets(
        'cold banner keeps its chosen tool before the index loads, known=$known',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final cache = _BannerCache();
      final host = _FilterHost()
        ..includeOtherTool = true
        ..toolModels = {
          'codex': {'modelId': 'gpt-6.2-sol', 'source': 'recent'},
          if (known)
            'opencode': {'modelId': 'claude-sonnet-4-6', 'source': 'recent'},
        };
      host.rows.addAll([
        host.row('older', 'p-one', 'gpt-6.2-sol'),
        {
          ...host.row('newer', 'p-two'),
          'source': 'opencode',
          'tool': {'id': 'opencode', 'name': 'OpenCode'},
          'updatedAt': '2026-12-03T00:00:00Z',
        },
      ]);
      DeviceBook create() => DeviceBook(
            pairingBody: fixturePairingBody,
            buildApi: (pair) => FakeApi(pair, host),
            cache: cache,
          )..foreground(false);
      final original = create();
      await original.restore();
      final paired = await original.pair(invite(a, '192.168.240.17'));
      await paired.sync();
      await original.setLanguage('zh');
      original.dispose();

      final gate = cache.listGate = Completer<List<Json>>();
      final restored = create();
      addTearDown(restored.dispose);
      await restored.restore();
      final monitor = restored.device(a)!;
      expect(monitor.sessions, isEmpty);
      await tester.pumpWidget(_themedHome(restored));
      await tester.pumpAndSettle();
      String portrait() => tester
          .widget<CloverToolBackdrop>(find.descendant(
            of: _banner(a),
            matching: find.byType(CloverToolBackdrop),
          ))
          .toolId;
      expect(portrait(), known ? 'claude' : '');
      expect(find.text('模型未报告'), known ? findsNothing : findsOneWidget);

      host.includeOtherTool = false;
      await monitor.sync();
      gate.complete(cache._rows[a]!);
      await tester.pumpAndSettle();
      expect(monitor.bannerTool, 'codex');
      expect(portrait(), 'gpt');
    });
  }

  testWidgets(
      'cold home keeps proven devices in place and counts only live probes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 920);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final first = _GridHost('刚才在线', 'Codex');
    final second = _GridHost('还未探测', 'OpenCode');
    final cache = _BannerCache();
    DeviceBook create() => DeviceBook(
          pairingBody: fixturePairingBody,
          buildApi: (pair) => FakeApi(pair, pair.pin == a ? first : second),
          cache: cache,
        )..foreground(false);
    final original = create();
    await original.restore();
    await (await original.pair(invite(a, '192.168.240.17'))).sync();
    await original.pair(invite(b, '192.168.31.162'));
    await original.setTheme(CloverTheme.moe);
    original.dispose();

    final restored = create();
    addTearDown(restored.dispose);
    await restored.restore();
    final reachable = restored.device(a)!;
    final pending = restored.device(b)!;
    await tester.pumpWidget(_themedHome(restored));
    await tester.pumpAndSettle();
    expect(reachable.online, false);
    expect(reachable.lastConfirmedConnection, Connection.online);
    expect(pending.lastConfirmedConnection, isNull);
    expect(find.text('全部设备 · 2'), findsOneWidget);
    expect(_deviceCount(tester, 'online'), '—');
    expect(_deviceCount(tester, 'offline'), '0');
    expect(find.textContaining('正在确认 · 上次在线'), findsOneWidget);
    final initialTop = tester.getTopLeft(_banner(a)).dy;

    await tester.tap(_deviceFilter('在线'));
    await tester.pumpAndSettle();
    expect(_banner(a), findsOneWidget);
    expect(_banner(b), findsNothing);
    expect(find.byKey(const ValueKey('device-filter-check-online')),
        findsOneWidget);
    await tester.tap(_deviceFilter('在线'));
    await tester.pumpAndSettle();
    expect(_banner(b), findsOneWidget);
    expect(
        find.byKey(const ValueKey('device-filter-check-online')), findsNothing);
    await tester.tap(_deviceFilter('离线'));
    await tester.pumpAndSettle();
    expect(find.text('暂无离线设备'), findsOneWidget);
    await tester.tap(_deviceFilter('全部设备'));
    await tester.pumpAndSettle();

    await reachable.sync();
    second.offline = true;
    await pending.sync();
    await tester.pumpAndSettle();
    expect(_deviceCount(tester, 'online'), '1');
    expect(_deviceCount(tester, 'offline'), '1');
    expect(reachable.online, true);
    expect(tester.getTopLeft(_banner(a)).dy, initialTop);
    expect(tester.getTopLeft(_banner(b)).dy,
        greaterThan(tester.getTopLeft(_banner(a)).dy));

    first.offline = true;
    restored.networkChanged();
    await tester.pumpAndSettle();
    expect(_deviceCount(tester, 'online'), '—');
    expect(tester.getTopLeft(_banner(a)).dy, initialTop);
    await reachable.sync();
    await tester.pumpAndSettle();
    expect(reachable.connection, Connection.offline);
    await tester.tap(_deviceFilter('离线'));
    await tester.pumpAndSettle();
    expect(_banner(a), findsOneWidget);
    expect(_banner(b), findsOneWidget);
    expect(reachable.sessions.single.title, '刚才在线 的记录');
  });

  testWidgets(
      '320dp keeps an offline banner in place and exposes local pairing management',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 940);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    const longName = '研发工作室的便携式演示电脑 CloverTap-Workshop-Workstation';
    final hosts = {
      a: _GridHost(longName, 'Codex'),
      b: _GridHost('书房电脑', 'OpenCode'),
    };
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, hosts[pair.pin]!),
      cache: SessionCache(
          directory: () async =>
              throw StateError('No native cache in this fixture')),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    for (final entry in hosts.entries) {
      final device = await book
          .pair(invite(entry.key, '192.168.1.${entry.key == a ? 1 : 2}'));
      await device.sync();
    }
    final workstation = book.device(a)!;
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    String character() => tester
        .widget<CloverToolBackdrop>(
          find.descendant(
              of: _banner(a), matching: find.byType(CloverToolBackdrop)),
        )
        .toolId;
    final portrait = character();
    expect(tester.getTopLeft(_banner(a)).dy,
        lessThan(tester.getTopLeft(_banner(b)).dy));
    expect(tester.getSize(_banner(a)).width, 292);
    final bannerSize = tester.getSize(_banner(a));
    final art = find.byKey(ValueKey('device-art-$a'));
    final info = find.byKey(ValueKey('device-info-$a'));
    final artRect = tester.getRect(art);
    final infoRect = tester.getRect(info);
    expect(artRect.width, 82);
    expect(artRect.left - tester.getTopLeft(_banner(a)).dx, 7);
    expect(
        tester.getTopLeft(_banner(b)).dy - tester.getBottomLeft(_banner(a)).dy,
        4);
    expect(artRect.left, lessThan(tester.getTopLeft(find.text(longName)).dx));
    await book.setAppearance(CloverAppearance.dark);
    await tester.pumpAndSettle();
    expect(character(), portrait);
    expect(tester.getRect(art), artRect);
    expect(tester.getRect(info), infoRect);
    await book.setAppearance(CloverAppearance.light);
    await tester.pumpAndSettle();
    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    expect(tester.getSize(_banner(a)), bannerSize);
    expect(_deviceFilter('在线'), findsOneWidget);
    expect(_deviceFilter('离线'), findsOneWidget);
    expect(
        find.descendant(
            of: _banner(a),
            matching: find.byIcon(Icons.desktop_windows_outlined)),
        findsOneWidget);
    expect(find.byType(CloverToolBackdrop), findsNothing);
    await book.setAppearance(CloverAppearance.dark);
    book.networkChanged(available: false);
    await tester.pumpAndSettle();
    expect(find.text('手机当前无网络'), findsOneWidget);
    expect(workstation.canOpenTools, isTrue);
    expect(_deviceCount(tester, 'online'), '—');
    book.networkChanged();
    await Future.wait(book.devices.map((device) => device.refreshDevice()));
    await book.setAppearance(CloverAppearance.light);
    await book.setTheme(CloverTheme.moe);
    await tester.pumpAndSettle();
    final name = find.text(longName);
    expect(name, findsOneWidget);
    expect(tester.widget<Text>(name).overflow, TextOverflow.ellipsis);
    expect(tester.renderObject<RenderParagraph>(name).didExceedMaxLines, true);
    expect(find.text('最近会话'), findsNothing);
    hosts[a]!.offline = true;
    await _openHomeMenu(tester);
    await tester.tap(find.text('刷新设备'));
    await tester.pumpAndSettle();
    await workstation.refreshDevice();
    await tester.pumpAndSettle();
    expect(character(), portrait);
    expect(tester.getTopLeft(_banner(a)).dy,
        lessThan(tester.getTopLeft(_banner(b)).dy));
    expect(find.textContaining('上次在线'), findsOneWidget);
    await tester.tap(_deviceFilter('在线'));
    await tester.pumpAndSettle();
    expect(_banner(b), findsOneWidget);
    expect(_banner(a), findsNothing);
    await tester.tap(_deviceFilter('离线'));
    await tester.pumpAndSettle();
    expect(_banner(a), findsOneWidget);
    expect(_banner(b), findsNothing);
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    final card = find.bySemanticsLabel(RegExp('$longName · 离线'));
    expect(
        tester
            .getSemantics(card)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isFalse);
    expect(_walletCard('codex'), findsNothing);
    final manage = find.byKey(ValueKey('device-manage-$a'));
    bool manageFocused() => tester
        .getSemantics(manage)
        .getSemanticsData()
        .flagsCollection
        .isFocused;
    for (var i = 0; i < 12 && !manageFocused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(manageFocused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    semantics.dispose();
    expect(find.text('共享范围与绑定'), findsOneWidget);
    await tester.tap(find.text('仅从此手机移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '移除'));
    await tester.pumpAndSettle();
    expect(book.device(a), isNull);
    expect(hosts[a]!.removals, 0);
    expect(_banner(b), findsNothing);
    await tester.tap(_deviceFilter('在线'));
    await tester.pumpAndSettle();
    expect(_banner(b), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'minimal home keeps online and offline devices and routes a tool session',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 840);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      final host1 = FakeHost('First host');
      final host2 = FakeHost('Second host');
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, pair.pin == a ? host1 : host2),
        cache: SessionCache(
            directory: () async =>
                throw StateError('Fixture has no native cache directory')),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final first = await book.pair(invite(a, '192.168.240.17'));
      final second = await book.pair(invite(b, '192.168.31.162'));
      await first.sync();
      await second.sync();
      host1.offline = true;
      await first.sync();
      first.sessions = [
        ...first.sessions,
        first.sessions.single,
        Session.from({
          ...session(),
          'title': 'Distinct conversation',
          'id': 'distinct-thread',
        }, host: a),
      ];
      await book.setTheme(CloverTheme.minimal);
      await tester.pumpWidget(_themedHome(book));
      await tester.pumpAndSettle();
      expect(find.text('我的设备'), findsOneWidget);
      expect(find.text('最近会话'), findsNothing);
      expect(find.byKey(const ValueKey('nav-devices')), findsOneWidget);
      expect(find.text('角色图鉴'), findsNothing);
      expect(_deviceFilter('离线'), findsOneWidget);
      expect(_deviceFilter('在线'), findsOneWidget);
      expect(find.text('Saved conversation'), findsNothing);

      await tester.tap(_deviceFilter('离线'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      expect(find.text('外观'), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_banner(a), findsOneWidget);
      expect(_banner(b), findsNothing);
      await tester.tap(_deviceFilter('全部设备'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('device-pair')));
      await tester.pumpAndSettle();
      expect(find.text('配对电脑'), findsOneWidget);
      expect(find.text('扫二维码'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      await tester.tap(_banner(a));
      await tester.pumpAndSettle();
      expect(find.textContaining('上次在线'), findsOneWidget);

      expect(find.text('Distinct conversation'), findsNothing);
      expect(_toolFilter(), findsNothing);
      await tester.tap(find.byKey(ValueKey('device-manage-$a')));
      await tester.pumpAndSettle();
      expect(find.text('共享范围与绑定'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('Distinct conversation'), findsNothing);

      await _enterTool(tester, b);
      await tester.tap(find.text('Saved conversation'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetail), findsOneWidget);
      expect(find.textContaining('Reply from Second host'), findsOneWidget);
      expect(find.textContaining('本轮模型 · qwen-early'), findsOneWidget);
      expect(find.byType(CloverModelAvatar), findsNothing);
      await tester.tap(find.text('Saved conversation'));
      await tester.pumpAndSettle();
      expect(
          find.byWidgetPredicate((widget) =>
              widget is SelectableText && widget.data == 'Saved conversation'),
          findsOneWidget);
      expect(find.text('Second host'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.byTooltip('轮次目录').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      expect(find.textContaining('固定'), findsNothing);
      expect(find.text('会话信息'), findsOneWidget);
      await tester.tap(find.text('切换到萌主题'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetail), findsOneWidget);
      final replyCard = find.byKey(const ValueKey('latest-turn/answer'));
      final replyAvatar = find.descendant(
        of: replyCard,
        matching: find.byType(CloverModelAvatar),
      );
      expect(find.byKey(const ValueKey('tool-brand-opencode')), findsOneWidget);
      expect(tester.widget<CloverModelAvatar>(replyAvatar).family, 'qwen');
      expect(find.byTooltip('本轮模型 · qwen-early'), findsOneWidget);
      expect(find.textContaining('Reply from Second host'), findsOneWidget);
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设备'));
      await tester.pumpAndSettle();
      expect(find.text('我的设备'), findsOneWidget);
      await _openHomeMenu(tester);
      await tester.tap(find.text('角色图鉴'));
      await tester.pumpAndSettle();
      expect(find.byType(CloverGalleryContent), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );
}

Finder _banner(String host) => find.byKey(ValueKey('device-banner-$host'));

Finder _deviceFilter(String label) => find.widgetWithText(TextButton, label);

String? _deviceCount(WidgetTester tester, String status) =>
    tester.widget<Text>(find.byKey(ValueKey('device-count-$status'))).data;

Finder _walletCard(String tool) => find.byKey(ValueKey('wallet-card-$tool'));
Future<void> _openHomeMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('home-more')));
  await tester.pumpAndSettle();
}

Finder _walletOpen([String? tool]) {
  final button = find.byKey(const ValueKey('wallet-open-tool'));
  return tool == null
      ? button.hitTestable().first
      : find.descendant(of: _walletCard(tool), matching: button);
}

Finder _walletHeader(String tool) =>
    find.byKey(ValueKey('wallet-header-$tool'));

Finder _textButtonContaining(Finder child) => find.ancestor(
      of: child,
      matching: find.byWidgetPredicate((widget) => widget is TextButton),
    );
Finder _toolBack() => _textButtonContaining(find.text('工具卡包'));
Finder _toolFilter() => find.byKey(const ValueKey('tool-session-filter'));

Future<void> _enterTool(WidgetTester tester, String host,
    {String? tool}) async {
  await tester.tap(_banner(host));
  await tester.pumpAndSettle();
  expect(_toolFilter(), findsNothing);
  await tester.tap(_walletOpen(tool));
  await tester.pumpAndSettle();
}

Future<void> _returnToDevices(WidgetTester tester) async {
  await tester.tap(_toolBack());
  await tester.pumpAndSettle();
  await tester.tap(find.text('我的设备'));
  await tester.pumpAndSettle();
}

Future<void> _openFilter(WidgetTester tester) async {
  await tester.tap(_toolFilter());
  await tester.pumpAndSettle();
}

Future<void> _openToolInfo(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('tool-session-info')));
  await tester.pumpAndSettle();
}

Future<void> _selectFilterOption(WidgetTester tester, String label) async {
  final option = find.widgetWithText(TextButton, label);
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

Future<void> _applyFilters(WidgetTester tester, int count) async {
  await tester.tap(find.widgetWithText(FilledButton, '查看 $count 个会话'));
  await tester.pumpAndSettle();
}

Widget _themedHome(
  DeviceBook book, {
  ValueNotifier<bool>? reducedMotion,
  double textScale = 1,
}) =>
    ListenableBuilder(
      listenable: book,
      builder: (context, _) => ChineseTestApp(
        theme: cloverThemeData(book.theme, appearance: book.appearance),
        home: MonitorHome(book: book),
        builder: (context, child) => ListenableBuilder(
          listenable: reducedMotion ?? const AlwaysStoppedAnimation(false),
          builder: (context, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reducedMotion?.value,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
        ),
      ),
    );
