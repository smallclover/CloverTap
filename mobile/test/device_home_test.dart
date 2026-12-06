import 'chinese_test_app.dart';
import 'dart:convert';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/follows.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/model_art/model_art.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/notifications.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart' show FakeApi, FakeHost, fixturePairingBody, a, access, b, invite, session;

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
            'status': 'running',
          },
      ];
}

class _FilterHost extends FakeHost {
  _FilterHost([String name = 'Filter desktop']) : super(name);
  final rows = <Json>[];
  bool includeOtherTool = false;
  @override
  List<Json> get sessions => rows;
  @override
  Json get device => {
    ...super.device,
    'tools': [
      {'id': 'codex', 'name': 'Codex', 'defaultModelFamily': 'gpt'},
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
  Json get device => {...super.device, 'tools': [tool]};
  @override
  List<Json> get sessions => [
    {...session(), 'tool': tool, 'title': '$name 的记录'},
  ];
}

class _BannerCache extends SessionCache {
  _BannerCache() : super(directory: () async => throw StateError('Widget test cache'));

  final _rows = <String, List<Json>>{};

  @override
  Future<List<Json>> list(String host) async => _rows[host] ?? [];

  @override
  Future<void> saveList(String host, (int, int) ticket, List<Json> sessions) async {
    if (stamp(host) == ticket) _rows[host] = sessions;
  }
}

class _BlockedNotices extends AndroidFollowNotices {
  @override
  Future<NoticeCapabilities> capabilities() async => const NoticeCapabilities();
  @override
  Future<NoticeCapabilities> requestPermission() => capabilities();
}

class _MixedToolsHost extends FakeHost {
  _MixedToolsHost() : super('工具卡测试电脑');
  @override
  Json get device => {
    ...super.device,
    'tools': [
      {'id': 'codex', 'name': 'Codex'},
      {'id': 'deepseek-harness', 'name': 'DeepSeek Harness'},
    ],
  };
  @override
  List<Json> get sessions => [];
}

void main() {
  testWidgets('offline preview opens as a deck and expands to all portraits', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final book = DeviceBook(pairingBody: fixturePairingBody, )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await tester.pumpWidget(_themedHome(book, textScale: 1.35));
    await tester.pumpAndSettle();
    expect(find.text('预览全部'), findsNothing);
    expect(find.text('工具卡包'), findsNothing);
    await tester.tap(find.text('角色图鉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('动态卡包'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('preview-grid'));
    expect(grid, findsNothing);
    String front() => tester.widget<CloverToolBackdrop>(find.byWidgetPredicate(
      (w) => w is CloverToolBackdrop && w.animatePortrait,
    )).toolId;
    expect(front(), 'gpt');
    await tester.fling(find.byType(PageView), const Offset(-250, 0), 900);
    await tester.pumpAndSettle();
    expect(front(), 'claude');
    await tester.tap(find.byKey(const ValueKey('preview-cover-claude')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    final flying = find.byKey(const ValueKey('deal-flight-claude'));
    final departing = tester.getRect(flying);
    await tester.pump(const Duration(milliseconds: 140));
    expect(tester.getRect(flying).width, lessThan(departing.width));
    expect(find.byKey(const ValueKey('deal-flight-terminal')), findsNothing);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(front(), 'claude');
    await tester.tap(find.byKey(const ValueKey('preview-cover-claude')));
    await tester.pumpAndSettle();
    expect(tester.widget<GridView>(grid).childrenDelegate.estimatedChildCount, 17);
    expect(find.byWidgetPredicate((w) => w is CloverToolBackdrop && w.animatePortrait), findsNothing);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(front(), 'claude');
    for (final id in ['mistral', 'opencode', 'doubao', 'terminal']) {
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();
      final choice = find.byKey(ValueKey('preview-choice-$id'));
      await tester.scrollUntilVisible(choice.hitTestable(), 190, scrollable: find.descendant(of: grid, matching: find.byType(Scrollable)));
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 690));
      expect(find.byKey(ValueKey('deal-flight-$id')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(grid, findsNothing);
      expect(front(), id);
    }
    await tester.tap(find.text('角色立绘'));
    await tester.pumpAndSettle();
    expect(find.text('代班终端'), findsWidgets);
    await tester.tap(find.text('动态卡包'));
    await tester.pumpAndSettle();
    expect(front(), 'terminal');
    expect(find.byType(ToolWatchButton), findsNothing);
    expect(find.text('进入工具'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('还没有配对的电脑'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both themes keep the front card and its watch controls', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    final host = _MixedToolsHost();
    final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host))..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await (await book.pair(invite(a, '192.168.31.161'))).sync();
    // The navigator is under the app's real inherited notification scope.
    tester.state<NavigatorState>(find.byType(Navigator).first).push<void>(
      MaterialPageRoute(builder: (_) => ListenableBuilder(
        listenable: book,
        builder: (context, _) => Theme(data: cloverThemeData(book.theme), child: MonitorHome(book: book)),
      )),
    );
    await tester.pumpAndSettle();

    await tester.tap(_banner(a));
    await tester.pumpAndSettle();
    final codex = _walletCard('codex');
    final deepSeek = _walletCard('deepseek-harness');
    final codexWatch = find.descendant(of: codex, matching: find.byType(ToolWatchButton));
    expect(codexWatch, findsOneWidget);
    await tester.tap(_walletHeader('deepseek-harness'));
    await tester.pumpAndSettle();
    expect(find.byType(ToolWatchButton), findsNothing);
    final cardSize = tester.getSize(deepSeek);
    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    expect(find.text('工具卡包'), findsOneWidget);
    expect(tester.getSize(deepSeek), cardSize);
    expect(tester.getTopLeft(deepSeek).dy, greaterThan(tester.getTopLeft(codex).dy));
    expect(find.byType(CloverToolBackdrop), findsNothing);
    expect(find.byType(ToolWatchButton), findsNothing);
    await tester.tap(_walletHeader('codex'));
    await tester.pumpAndSettle();
    expect(codexWatch, findsOneWidget);
  });

  testWidgets('wallet keeps tool brands and opens scoped sessions only inside the selected tool',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost()..includeOtherTool = true;
    host.rows.addAll([
      host.row('Codex plan', 'p-one', 'gpt-6.2-sol', 'gpt'),
      {
        ...host.row('OpenCode reply', 'p-two', 'anthropic/claude-sonnet-5-5', 'claude'),
        'tool': {'id': 'opencode', 'name': 'OpenCode'},
      },
    ]);
    final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.31.161'));
    await monitor.sync();
    final reducedMotion = ValueNotifier(true);
    addTearDown(reducedMotion.dispose);
    await tester.pumpWidget(_themedHome(book, reducedMotion: reducedMotion));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();

    final codex = _walletCard('codex');
    final openCode = _walletCard('opencode');
    expect(find.descendant(of: codex, matching: find.byKey(const ValueKey('tool-brand-codex'))), findsOneWidget);
    expect(find.descendant(of: openCode, matching: find.byKey(const ValueKey('tool-brand-opencode'))), findsOneWidget);
    expect(tester.getTopLeft(codex).dy, greaterThan(tester.getTopLeft(openCode).dy));
    expect(find.text('Codex plan'), findsNothing);
    expect(find.text('OpenCode reply'), findsNothing);
    expect(_toolFilter(), findsNothing);
    expect(find.textContaining('个会话'), findsNothing);
    expect(find.textContaining('个缓存会话'), findsNothing);
    final chip = find.byKey(const ValueKey('wallet-contact-chip'));
    expect(find.text('预览全部'), findsNothing);
    expect(find.byKey(const ValueKey('wallet-card-mistral')), findsNothing);
    expect(tester.getTopLeft(codex).dy, greaterThan(tester.getTopLeft(openCode).dy));
    expect(chip, findsOneWidget);
    expect(tester.getSize(chip), const Size(33, 24));
    final enter = find.byKey(const ValueKey('wallet-open-tool'));
    final entranceStyle = tester.widget<OutlinedButton>(enter).style!;
    final defaultFill = entranceStyle.backgroundColor!.resolve({})!;
    final ink = entranceStyle.foregroundColor!.resolve({})!;
    expect(defaultFill.a, closeTo(.12, .001));
    final composited = Color.alphaBlend(defaultFill, const Color(0xfff1ebfa));
    expect((composited.computeLuminance() + .05) / (ink.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5));
    expect(entranceStyle.side!.resolve({}), BorderSide.none);
    expect(entranceStyle.side!.resolve({WidgetState.focused}), BorderSide.none);
    expect(entranceStyle.side!.resolve({WidgetState.pressed}), BorderSide.none);
    expect(entranceStyle.overlayColor!.resolve({WidgetState.pressed})!.a,
        greaterThan(0));
    expect(tester.getSize(enter).height, greaterThanOrEqualTo(48));
    await tester.tap(_walletHeader('codex'));
    await tester.pumpAndSettle();
    expect(_toolBack(), findsNothing);
    await tester.tapAt(tester.getTopLeft(codex) + const Offset(225, 95));
    await tester.pumpAndSettle();
    expect(_toolBack(), findsNothing);
    await tester.tap(_walletHeader('opencode'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedPositioned>(find.byKey(const ValueKey('opencode'))).duration,
      Duration.zero,
    );
    expect(tester.getTopLeft(openCode).dy, greaterThan(tester.getTopLeft(codex).dy));
    expect(_toolBack(), findsNothing);
    await tester.flingFrom(tester.getCenter(openCode), const Offset(-100, 0), 500);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(codex).dy, greaterThan(tester.getTopLeft(openCode).dy));
    expect(_toolBack(), findsNothing);
    await tester.tap(_walletHeader('opencode'));
    await tester.pumpAndSettle();
    expect(find.text('OpenCode 的会话'), findsNothing);
    expect(find.text('OpenCode reply'), findsNothing);
    expect(find.text('Codex plan'), findsNothing);
    expect(_toolFilter(), findsNothing);
    expect(find.textContaining('查看全部'), findsNothing);
    expect(find.text('claude-sonnet-5-5'), findsOneWidget);
    final portrait = find.descendant(of: openCode, matching: find.byType(CloverToolBackdrop));
    expect(tester.widget<CloverToolBackdrop>(portrait).toolId, 'claude');
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('进入工具'));
    await tester.pumpAndSettle();
    expect(_toolBack(), findsOneWidget);
    expect(find.text('OpenCode reply'), findsOneWidget);
    expect(find.text('Codex plan'), findsNothing);
    expect(_toolFilter(), findsOneWidget);
    await tester.tap(_toolBack());
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(openCode).dy, greaterThan(tester.getTopLeft(codex).dy));
    expect(find.text('OpenCode reply'), findsNothing);
    expect(_toolFilter(), findsNothing);
    final size = tester.getSize(openCode);
    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    expect(tester.getSize(openCode), size);
    expect(tester.getTopLeft(openCode).dy, greaterThan(tester.getTopLeft(codex).dy));
    expect(find.byKey(const ValueKey('tool-brand-opencode')), findsOneWidget);
    expect(find.text('claude-sonnet-5-5'), findsOneWidget);
    expect(find.byType(CloverToolBackdrop), findsNothing);
    expect(chip, findsNothing);
    expect(tester.widget<OutlinedButton>(enter).style!.side!.resolve({})!.color,
        const Color(0xff151515));
    expect(tester.widget<OutlinedButton>(enter).style!.foregroundColor!.resolve({}),
        const Color(0xff151515));
    expect(find.text('OpenCode reply'), findsNothing);
    expect(_toolFilter(), findsNothing);
    expect(find.textContaining('个会话'), findsNothing);
    await tester.tap(find.byTooltip('设备操作'));
    await tester.pumpAndSettle();
    expect(find.textContaining('启动页'), findsNothing);
    expect(find.text('共享范围与绑定'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('进入工具'));
    await tester.pumpAndSettle();
    expect(find.text('OpenCode reply'), findsOneWidget);
    expect(_toolFilter(), findsOneWidget);
    await tester.tap(find.byTooltip('设备操作'));
    await tester.pumpAndSettle();
    expect(find.textContaining('启动页'), findsNothing);
    expect(find.text('立即同步'), findsOneWidget);
  });

  testWidgets('tools group and lazily expose 43 sessions without mixing devices', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost();
    final now = DateTime.now();
    for (var i = 1; i <= 43; i++) {
      final day = i >= 40 ? now.day : i >= 36 ? now.day - 1 : now.day - 3;
      host.rows.add({
        ...host.row('记录 $i', i.isEven ? 'p-one' : 'p-two', 'model-${i % 3}'),
        if (i == 1) 'id': 'same-thread',
        'updatedAt': DateTime(now.year, now.month, day, 7, i).toIso8601String(),
      });
    }
    final other = _GridHost('另一台电脑', 'OpenCode');
    final book = DeviceBook(pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, pair.pin == a ? host : other),
      cache: _BannerCache(),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await (await book.pair(invite(a, '192.168.31.161'))).sync();
    await (await book.pair(invite(b, '192.168.31.162'))).sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    expect(find.text('记录 43'), findsNothing);
    await _enterTool(tester, a);
    expect(find.text('43 个会话'), findsOneWidget);
    expect(find.text('最近活跃模型'), findsOneWidget);
    expect(find.text('model-1'), findsOneWidget);
    expect(find.text('07:43'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(tester.getTopLeft(find.text('记录 43')).dy,
        lessThan(tester.getTopLeft(find.text('记录 42')).dy));
    expect(find.textContaining('查看全部'), findsNothing);
    final oldest = find.text('记录 1');
    expect(oldest, findsNothing);
    await tester.dragUntilVisible(oldest, find.byType(CustomScrollView), const Offset(0, -490));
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
    testWidgets('tool filter sheet stages, intersects and restores model and project (${theme.name})', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 930);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      final host = _FilterHost()..includeOtherTool = true;
      final book = DeviceBook(pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, host),
        cache: _BannerCache(),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      await book.setTheme(theme);
      final monitor = await book.pair(invite(a, '192.168.31.161'));
      await monitor.sync();
      await tester.pumpWidget(_themedHome(book, textScale: 1.4));
      await tester.pumpAndSettle();
      await _enterTool(tester, a);
      expect(find.text('暂无已同步会话'), findsOneWidget);
      expect(find.text('模型未报告'), findsOneWidget);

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
      await tester.tap(_modelRadio('GPT-6.2 Sol'));
      await tester.pumpAndSettle();
      expect(find.text('查看 2 个会话'), findsOneWidget);
      await _selectProject(tester, 'First project');
      expect(find.text('查看 1 个会话'), findsOneWidget);
      await tester.tap(find.text('查看 1 个会话'));
      await tester.pumpAndSettle();
      expect(find.text('筛选模型'), findsOneWidget);
      expect(find.text('Matching conversation').hitTestable(), findsOneWidget);
      expect(find.text('Different project'), findsNothing);
      expect(find.text('Different model'), findsNothing);
      expect(find.byType(CloverToolBackdrop),
          theme == CloverTheme.moe ? findsOneWidget : findsNothing);

      await tester.tap(find.text('Matching conversation'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetail), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('筛选 · 已启用'), findsOneWidget);
      await tester.tap(_toolBack());
      await tester.pumpAndSettle();
      await tester.tap(find.text('进入工具'));
      await tester.pumpAndSettle();
      expect(find.text('筛选 · 已启用'), findsOneWidget);

      await _openFilter(tester);
      await tester.tap(find.text('重置'));
      await tester.pumpAndSettle();
      expect(find.text('查看 4 个会话'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭筛选'));
      await tester.pumpAndSettle();
      expect(find.text('1 个会话'), findsOneWidget);
      await tester.tap(find.byTooltip('清除 First project 筛选'));
      await tester.pumpAndSettle();
      expect(find.text('2 个会话'), findsOneWidget);
      await _openFilter(tester);
      await tester.tap(find.text('重置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看 4 个会话'));
      await tester.pumpAndSettle();
      expect(find.text('最近活跃模型'), findsOneWidget);
      expect(find.text('筛选 · 已启用'), findsNothing);
      expect(find.text('4 个会话'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tool bell toggles once without opening the card and offers system notification settings', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = FakeHost('电脑');
    final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host))..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.31.161'));
    await monitor.sync();
    final follows = SessionFollows(book, _BlockedNotices());
    addTearDown(follows.dispose);
    int opens = 0;
    await tester.pumpWidget(ChineseTestApp(home: Scaffold(body: InkWell(
      onTap: () => opens++,
      child: ToolWatchButton(follows: follows, monitor: monitor, tool: monitor.tools.single),
    ))));
    expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);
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

  test('white moe separates iris selection, charcoal actions and semantic error', () {
    final moe = cloverThemeData(CloverTheme.moe);
    expect(moe.scaffoldBackgroundColor, Colors.white);
    expect(moe.colorScheme.primary, const Color(0xff6444a4));
    expect(moe.colorScheme.primaryContainer, const Color(0xfff1ebfa));
    expect(moe.colorScheme.error, const Color(0xffa03b46));
    final action = moe.filledButtonTheme.style!;
    expect(action.backgroundColor!.resolve({}), const Color(0xff29252f));
    expect(action.backgroundColor!.resolve({WidgetState.pressed}), const Color(0xff44394e));
    expect(action.backgroundColor!.resolve({WidgetState.disabled}), const Color(0xfff6f5f7));
    expect(action.side!.resolve({WidgetState.focused})!.color, moe.colorScheme.primary);
    final mono = cloverThemeData(CloverTheme.minimal);
    expect(mono.scaffoldBackgroundColor, Colors.white);
    expect(mono.colorScheme.primary, const Color(0xff151515));
    for (final color in [
      mono.colorScheme.error,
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
      '$toolName opens from device details and keeps its original gallery',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        FlutterSecureStorage.setMockInitialValues({});
        final host = _ToolHost(toolId, toolName);
        final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host))
          ..foreground(false);
        addTearDown(book.dispose);
        await book.restore();
        final monitor = await book.pair(invite(a, '192.168.31.161'));
        await monitor.sync();
        await tester.pumpWidget(_themedHome(book));
        await tester.pumpAndSettle();

        final artwork = find.byType(CloverToolArtwork);
        expect(find.text('萌主题'), findsOneWidget);
        expect(find.text('极简'), findsOneWidget);
        expect(find.text('设备工具'), findsNothing);
        expect(tester.getSize(_banner(a)).width, greaterThan(320));
        expect(artwork, findsNothing);
        final backdrop = find.byType(CloverToolBackdrop);
        await tester.tap(_banner(a));
        await tester.pumpAndSettle();
        expect(artwork, findsNothing);
        expect(tester.widget<CloverToolBackdrop>(backdrop).toolId, family);
        expect(find.text('$toolName 的会话'), findsNothing);
        expect(
          find.text(toolId == 'codex' ? 'Claude Code' : 'Codex'),
          findsNothing,
        );
        await tester.tap(find.text('进入工具'));
        await tester.pumpAndSettle();
        expect(_toolBack(), findsOneWidget);
        expect(backdrop, findsNothing);
        expect(find.text('最近活跃模型'), findsOneWidget);
        expect(find.text('模型未报告'), findsOneWidget);
        expect(find.text('会话').hitTestable(), findsOneWidget);
        expect(find.byType(CloverModelProfile), findsNothing);

        await tester.tap(find.byTooltip('立绘与出处'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<CloverGalleryContent>(find.byType(CloverGalleryContent))
              .initialFamily,
          family,
        );
        expect(find.text('CloverTap'), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();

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

        await tester.tap(find.text('极简'));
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

  testWidgets('an unknown registered source uses its generic artwork and declared reader capabilities', (tester) async {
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
    final book = DeviceBook(pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: SessionCache(
        directory: () async => throw StateError('Test has no cache directory'),
      ),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.31.161'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();
    await tester.tap(find.text('进入工具'));
    await tester.pumpAndSettle();
    expect(find.byType(CloverToolBackdrop), findsNothing);
    expect(find.text('模型未报告'), findsOneWidget);
    expect(find.byTooltip('立绘与出处'), findsNothing);
    await tester.tap(find.text('Saved conversation'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reply from Future tool desktop'), findsOneWidget);
    expect(find.text('关注与通知'), findsNothing);
  });

  testWidgets('legacy shortcuts open the device home and tool filters preserve exact model identity',
      (tester) async {
    final storage = const FlutterSecureStorage();
    FlutterSecureStorage.setMockInitialValues({
      DeviceBook.storageKey: jsonEncode({
        'devices': [SavedDevice(access(a, '192.168.31.161')).toJson()],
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
    final book = DeviceBook(pairingBody: fixturePairingBody,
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
    final saved = jsonDecode((await storage.read(key: DeviceBook.storageKey))!) as Json;
    expect(saved.keys, unorderedEquals(['theme', 'devices', 'language']));
    expect(saved['theme'], 'minimal');
    expect(book.device(a)?.pairing?.key, access(a, '192.168.31.161').key);
    await book.setTheme(CloverTheme.moe);
    await tester.pumpAndSettle();
    await _enterTool(tester, a);
    expect(find.text('4 个会话'), findsOneWidget);
    await _openFilter(tester);
    expect(_modelRadio('gpt-6.2-sol'), findsOneWidget);
    await tester.tap(_modelRadio('vendor/gpt-6.2-sol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看 1 个会话'));
    await tester.pumpAndSettle();
    expect(find.text('Alternate provider'), findsOneWidget);
    expect(find.text('Standard'), findsNothing);
    expect(tester.widget<CloverToolBackdrop>(find.byType(CloverToolBackdrop)).toolId, 'gpt');

    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 已启用'), findsOneWidget);
    expect(find.text('Alternate provider'), findsOneWidget);
    host.offline = false;
    final removed = host.rows.removeAt(1);
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 已启用'), findsNothing);
    host.rows.add(removed);
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('筛选 · 已启用'), findsNothing);
    expect(find.text('4 个会话'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('device portrait follows the latest model across tools and offline cold starts',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _FilterHost()..includeOtherTool = true;
    Json row(String title, String? model, String? family, int day, {bool openCode = false}) => {
      ...host.row(title, 'p-one', model, family),
      if (openCode) 'tool': {'id': 'opencode', 'name': 'OpenCode'},
      'updatedAt': DateTime.utc(2026, 12, day).toIso8601String(),
    };
    host.rows.addAll([
      row('newest', 'anthropic/claude-sonnet-5-5', null, 4, openCode: true),
      row('older', 'gpt-6.2-sol', 'gpt', 2),
    ]);

    final cache = _BannerCache();
    DeviceBook book() => DeviceBook(pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host), cache: cache,
    )..foreground(false);
    final original = book();
    addTearDown(original.dispose);
    await original.restore();
    final monitor = await original.pair(invite(a, '192.168.31.161'));
    await monitor.sync();
    await tester.pumpWidget(_themedHome(original));
    await tester.pumpAndSettle();
    final backdrop = find.descendant(
      of: _banner(a), matching: find.byType(CloverToolBackdrop),
    );
    String portrait() => tester.widget<CloverToolBackdrop>(backdrop).toolId;
    String portraitAsset() {
      final image = tester.widget<Image>(
        find.descendant(of: backdrop, matching: find.byType(Image)),
      );
      return (image.image as AssetImage).assetName;
    }
    expect(portrait(), 'claude');
    expect(find.text('claude-sonnet-5-5'), findsOneWidget);

    host.rows.add(row('latest', 'deepseek-v4-flash', 'deepseek', 5));
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'deepseek');
    expect(find.text('deepseek-v4-flash'), findsOneWidget);

    host.offline = true;
    final restored = book();
    addTearDown(restored.dispose);
    await restored.restore();
    await restored.device(a)!.sync();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_themedHome(restored));
    await tester.pumpAndSettle();
    expect(portrait(), 'deepseek');
    expect(find.text('deepseek-v4-flash'), findsOneWidget);

    host.offline = false;
    final live = restored.device(a)!;
    host.rows.add(row('unknown', 'private/model-z', null, 6));
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), isEmpty);
    expect(find.text('model-z'), findsOneWidget);
    expect(portraitAsset(), 'assets/models/terminal-device-portrait.webp');

    host.rows.add(row('doubao', 'doubao-current', 'doubao', 7));
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'doubao');
    expect(portraitAsset(), 'assets/models/doubao-device-portrait.webp');

    host.rows.add(row('unreported', null, null, 8, openCode: true));
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), 'opencode');
    expect(find.text('OpenCode · 工具默认'), findsOneWidget);

    host.rows.clear();
    await live.sync();
    await tester.pumpAndSettle();
    expect(portrait(), isEmpty);
    expect(find.text('代班终端'), findsOneWidget);
  });

  testWidgets('cold home keeps proven devices in place and counts only live probes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 920);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final first = _GridHost('刚才在线', 'Codex');
    final second = _GridHost('还未探测', 'OpenCode');
    final cache = _BannerCache();
    DeviceBook create() => DeviceBook(pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, pair.pin == a ? first : second),
      cache: cache,
    )..foreground(false);
    final original = create();
    await original.restore();
    await (await original.pair(invite(a, '192.168.31.161'))).sync();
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
    expect(find.text('在线与确认中'), findsOneWidget);
    expect(find.text('在线 0 · 确认 1'), findsOneWidget);
    expect(find.textContaining('正在确认 · 上次在线'), findsOneWidget);
    expect(find.text('暂无离线设备'), findsOneWidget);
    final initialTop = tester.getTopLeft(_banner(a)).dy;

    await reachable.sync();
    second.offline = true;
    await pending.sync();
    await tester.pumpAndSettle();
    expect(find.text('在线与确认中'), findsNothing);
    expect(reachable.online, true);
    expect(tester.getTopLeft(_banner(a)).dy, initialTop);
    expect(tester.getTopLeft(_banner(b)).dy,
        greaterThan(tester.getTopLeft(find.text('离线设备')).dy));

    first.offline = true;
    restored.networkChanged();
    await tester.pumpAndSettle();
    expect(find.text('在线 0 · 确认 1'), findsOneWidget);
    expect(tester.getTopLeft(_banner(a)).dy, initialTop);
    await reachable.sync();
    await tester.pumpAndSettle();
    expect(reachable.connection, Connection.offline);
    expect(tester.getTopLeft(_banner(a)).dy,
        greaterThan(tester.getTopLeft(find.text('离线设备')).dy));
    expect(reachable.sessions.single.title, '刚才在线 的记录');
  });

  testWidgets('320dp banners group by status, retain the portrait on refresh and open offline history', (tester) async {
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
    final book = DeviceBook(pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, hosts[pair.pin]!),
      cache: SessionCache(directory: () async => throw StateError('No native cache in this fixture')),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    for (final entry in hosts.entries) {
      final device = await book.pair(invite(entry.key, '192.168.1.${entry.key == a ? 1 : 2}'));
      await device.sync();
    }
    final workstation = book.device(a)!;
    final cached = workstation.history(workstation.sessions.single);
    cached.apply({
      'epoch': 'local', 'revision': 1, 'reset': true, 'hasEarlier': false,
      'turns': [{'id': 'read-turn', 'order': 1, 'status': 'completed', 'messages': [
        {'id': 'answer', 'role':'assistant','text':'离线仍能读到的测试回复。','phase':'final'}
      ]}],
    }, historyPage: false);
    cached.fromCache = true;
    await tester.pumpWidget(_themedHome(book));
    await tester.pumpAndSettle();
    String character() => tester.widget<CloverToolBackdrop>(
      find.descendant(of: _banner(a), matching: find.byType(CloverToolBackdrop)),
    ).toolId;
    final portrait = character();
    expect(tester.getTopLeft(_banner(a)).dy, lessThan(tester.getTopLeft(_banner(b)).dy));
    expect(tester.getSize(_banner(a)).width, 296);
    final bannerSize = tester.getSize(_banner(a));
    await book.setTheme(CloverTheme.minimal);
    await tester.pumpAndSettle();
    expect(tester.getSize(_banner(a)), bannerSize);
    expect(find.text('在线设备'), findsOneWidget);
    expect(find.text('离线设备'), findsOneWidget);
    expect(find.descendant(of: _banner(a), matching: find.byIcon(Icons.desktop_windows_outlined)), findsOneWidget);
    expect(find.byType(CloverToolBackdrop), findsNothing);
    await book.setTheme(CloverTheme.moe);
    await tester.pumpAndSettle();
    final name = find.text(longName);
    expect(name, findsOneWidget);
    expect(tester.widget<Text>(name).overflow, TextOverflow.ellipsis);
    expect(tester.renderObject<RenderParagraph>(name).didExceedMaxLines, true);
    expect(find.text('暂无离线设备'), findsOneWidget);
    expect(find.text('最近会话'), findsNothing);
    hosts[a]!.offline = true;
    await tester.tap(find.byTooltip('刷新设备'));
    await tester.pumpAndSettle();
    expect(character(), portrait);
    expect(tester.getTopLeft(_banner(a)).dy, greaterThan(tester.getTopLeft(find.text('离线设备')).dy));
    final lastOnline = find.textContaining('上次在线');
    expect(tester.renderObject<RenderParagraph>(lastOnline).didExceedMaxLines, false);
    expect(tester.getBottomLeft(lastOnline).dy, lessThan(tester.getBottomLeft(_banner(a)).dy));
    await tester.tap(find.text('在线设备'));
    await tester.pumpAndSettle();
    expect(_banner(b), findsNothing);
    expect(_banner(a), findsOneWidget);
    await tester.tap(find.text('离线设备'));
    await tester.pumpAndSettle();
    expect(_banner(a), findsNothing);
    await tester.tap(find.text('离线设备'));
    await tester.pumpAndSettle();
    await tester.tap(_banner(a));
    await tester.pumpAndSettle();
    expect(find.text('已绑定 · 离线'), findsOneWidget);
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('$longName 的记录'), findsNothing);
    await tester.tap(find.text('进入工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$longName 的记录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('离线仍能读到的测试回复'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.text('会话'), findsOneWidget);
    await book.remove(a, localOnly: true);
    await tester.pumpAndSettle();
    expect(_banner(b), findsNothing);
    await tester.tap(find.text('在线设备'));
    await tester.pumpAndSettle();
    expect(_banner(b), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'minimal home keeps online and offline devices and routes a tool session',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 840);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      final host1 = FakeHost('First host');
      final host2 = FakeHost('Second host');
      final book = DeviceBook(pairingBody: fixturePairingBody,
        buildApi: (pair) => FakeApi(pair, pair.pin == a ? host1 : host2),
        cache: SessionCache(
            directory: () async =>
                throw StateError('Fixture has no native cache directory')),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final first = await book.pair(invite(a, '192.168.31.161'));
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
      expect(find.text('设备'), findsNothing);
      expect(find.text('角色图鉴'), findsNothing);
      expect(find.text('离线设备'), findsOneWidget);
      expect(find.text('在线设备'), findsOneWidget);
      expect(find.text('Saved conversation'), findsNothing);
      await tester.tap(find.byTooltip('配对手机'));
      await tester.pumpAndSettle();
      expect(find.text('扫描二维码'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      await tester.tap(_banner(a));
      await tester.pumpAndSettle();
      expect(find.text('已绑定 · 离线'), findsOneWidget);
      expect(find.textContaining('最近同步于'), findsOneWidget);
      expect(find.text('Distinct conversation'), findsNothing);
      expect(_toolFilter(), findsNothing);
      await tester.tap(find.byTooltip('设备操作'));
      await tester.pumpAndSettle();
      expect(find.text('共享范围与绑定'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('进入工具'));
      await tester.pumpAndSettle();
      expect(find.text('Distinct conversation'), findsOneWidget);
      await tester.tap(_toolBack());
      await tester.pumpAndSettle();
      expect(find.text('Distinct conversation'), findsNothing);
      await tester.tap(find.text('我的设备'));
      await tester.pumpAndSettle();

      await _enterTool(tester, b);
      await tester.tap(find.text('Saved conversation'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetail), findsOneWidget);
      expect(find.textContaining('Reply from Second host'), findsOneWidget);
      expect(find.textContaining('本轮模型 · qwen-early'), findsOneWidget);
      expect(find.byType(CloverModelAvatar), findsNothing);
      await tester.tap(find.text('Saved conversation'));
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((widget) =>
          widget is SelectableText && widget.data == 'Saved conversation'), findsOneWidget);
      expect(find.text('Second host'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      expect(find.textContaining('固定'), findsNothing);
      expect(find.text('轮次目录'), findsOneWidget);
      await tester.tap(find.text('切换到萌主题'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetail), findsOneWidget);
      final replyCard = find.byKey(const ValueKey('latest-turn/answer'));
      final replyAvatar = find.descendant(
        of: replyCard,
        matching: find.byType(CloverModelAvatar),
      );
      final sessionAvatar = find.byWidgetPredicate(
        (widget) => widget is CloverModelAvatar && widget.family == 'glm',
      );
      expect(sessionAvatar, findsOneWidget);
      expect(tester.widget<CloverModelAvatar>(replyAvatar).family, 'qwen');
      expect(find.textContaining('Reply from Second host'), findsOneWidget);
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设备'));
      await tester.pumpAndSettle();
      expect(find.text('我的设备'), findsOneWidget);
      await tester.tap(find.text('角色图鉴'));
      await tester.pumpAndSettle();
      expect(find.byType(CloverGalleryContent), findsOneWidget);
      await tester.tap(find.text('动态卡包'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('preview-cover-gpt')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Finder _banner(String host) => find.byKey(ValueKey('device-banner-$host'));

Finder _walletCard(String tool) => find.byKey(ValueKey('wallet-card-$tool'));
Finder _walletHeader(String tool) => find.byKey(ValueKey('wallet-header-$tool'));

Finder _textButtonContaining(Finder child) => find.ancestor(
  of: child,
  matching: find.byWidgetPredicate((widget) => widget is TextButton),
);
Finder _toolBack() => _textButtonContaining(find.text('工具卡包'));
Finder _toolFilter() => find.ancestor(
  of: find.byIcon(Icons.tune_rounded),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);
Finder _modelRadio(String model) => find.widgetWithText(RadioListTile<String>, model);

Future<void> _enterTool(WidgetTester tester, String host) async {
  await tester.tap(_banner(host));
  await tester.pumpAndSettle();
  expect(_toolFilter(), findsNothing);
  await tester.tap(find.text('进入工具'));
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
  expect(find.text('筛选会话'), findsOneWidget);
}

Future<void> _selectProject(WidgetTester tester, String project) async {
  final dropdown = find.byType(DropdownButtonFormField<String>);
  await tester.ensureVisible(dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(project).last);
  await tester.pumpAndSettle();
}

Widget _themedHome(DeviceBook book, {
  ValueNotifier<bool>? reducedMotion,
  double textScale = 1,
}) => ListenableBuilder(
  listenable: book,
  builder: (context, _) => ChineseTestApp(
    theme: cloverThemeData(book.theme),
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
