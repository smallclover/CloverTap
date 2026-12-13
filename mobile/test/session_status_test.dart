import 'dart:async';

import 'chinese_test_app.dart';
import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, invite, session;

class _StatusHost extends FakeHost {
  _StatusHost() : super('Status fixture');

  bool indexing = false;
  Completer<void>? pendingRead;
  String latestStatus = 'lastRunning';
  DateTime? latestActivity = DateTime.now();
  DateTime oldActivity = DateTime.now().subtract(const Duration(minutes: 10));
  int revision = 1;

  void updateTurn(String status, DateTime? activity) {
    latestStatus = status;
    latestActivity = activity;
    revision++;
  }

  @override
  Json get device => {
        ...super.device,
        'tools': [AgentTool.codex.toJson()],
        'sourceStatus': {'codex': indexing ? 'indexing' : 'ready'},
      };
  @override
  List<Json> get sessions => [
        for (final id in ['running', 'lastRunning', 'completed', 'failed'])
          {
            ...session(),
            'source': 'codex-local',
            'tool': AgentTool.codex.toJson(),
            'id': id,
            'status': id == 'running' ? latestStatus : id,
            'title': 'task $id',
            'updatedAt': (id == 'running' ? latestActivity : oldActivity)
                ?.toIso8601String(),
          },
      ];
}

class _StatusApi extends FakeApi {
  _StatusApi(super.pairing, super.host);

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    final state = host as _StatusHost;
    if (path == '/v2/sessions' || path.endsWith('/running')) {
      await state.pendingRead?.future;
    }
    if (path.endsWith('/running') &&
        !state.offline &&
        !state.revoked &&
        !state.accessDenied) {
      if (state.indexing) throw const ApiError(503, 'indexing');
      return {
        'epoch': 'status-fixture',
        'revision': state.revision,
        'reset': true,
        'hasEarlier': false,
        'turns': [
          {
            'id': 'old-turn',
            'order': 0,
            'status': 'lastRunning',
            'updatedAt': state.oldActivity.toIso8601String(),
            'messages': const [],
          },
          {
            'id': 'running-turn',
            'order': 1,
            'status': state.latestStatus,
            'updatedAt': state.latestActivity?.toIso8601String(),
            'messages': [
              {
                'id': 'clover-remote-q-fixture',
                'phase': 'request',
                'role': 'user',
                'text': 'Run task'
              },
              {
                'id': 'reply',
                'phase': 'final',
                'role': 'assistant',
                'text': 'Fixture reply',
              },
            ],
          },
        ],
      };
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }
}

void main() {
  test('status waits for fresh authorized activity after foreground resume',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _StatusHost()..oldActivity = DateTime.now();
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => _StatusApi(pair, host),
      cache: SessionCache(
          directory: () async => throw StateError('No disk cache')),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    final session = monitor.sessions.firstWhere((s) => s.id == 'running');
    monitor.select(session);
    await monitor.refreshSession(session);
    final history = monitor.history(session);
    TaskStatus status() => monitor.turnStatus(session, history.turns.last);
    expect(status(), TaskStatus.running);
    expect(monitor.turnStatus(session, history.turns.first),
        TaskStatus.lastRunning);

    monitor.foreground(true);
    monitor.foreground(false);
    await monitor.sync(immediate: true);
    await monitor.refreshSession(session);
    final gate = host.pendingRead = Completer<void>();
    monitor.foreground(true);
    expect(monitor.confirming, isTrue);
    expect(monitor.canOpenTools, isTrue);
    expect(monitor.sessionStatus(session), TaskStatus.lastRunning);
    expect(status(), TaskStatus.lastRunning);
    gate.complete();
    monitor.foreground(false);
    await monitor.sync(immediate: true);
    await monitor.refreshSession(session);
    expect(monitor.sessionStatus(session), TaskStatus.running);
    expect(status(), TaskStatus.running);

    for (final activity in [
      null,
      DateTime.now().add(const Duration(minutes: 2)),
      DateTime.now().subtract(const Duration(minutes: 3)),
    ]) {
      host.updateTurn('lastRunning', activity);
      await monitor.sync();
      expect(monitor.sessionStatus(session), TaskStatus.lastRunning);
      expect(status(), TaskStatus.lastRunning);
    }
    host.accessDenied = true;
    await monitor.sync();
    expect(monitor.canViewShared, isFalse);
    expect(monitor.sessions, isEmpty);
    expect(history.turns, isEmpty);
  });

  testWidgets(
      'running, recorded and completed badges survive theme and source changes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _StatusHost();
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => _StatusApi(pair, host),
      cache: SessionCache(
          directory: () async => throw StateError('No disk cache')),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    final reducedMotion = ValueNotifier(false);
    addTearDown(reducedMotion.dispose);
    await tester.pumpWidget(ListenableBuilder(
      listenable: book,
      builder: (context, child) => ChineseTestApp(
        theme: cloverThemeData(book.theme, appearance: book.appearance),
        home: MonitorHome(book: book),
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: reducedMotion,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: value),
            child: child!,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('device-banner-$a')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-open-tool')));
    await tester.pump();
    final runningMarker =
        find.byKey(const ValueKey('running-status-indicator'));
    final barAnimation = find.descendant(
      of: runningMarker,
      matching: find.byType(AnimatedBuilder),
    );
    // The neutral list uses a steady dot. The minimal layout retains moving bars.
    expect(barAnimation, findsNothing);
    await book.setTheme(CloverTheme.minimal);
    await tester.pump();
    await tester.pump(kThemeAnimationDuration);
    AnimationController pulse() =>
        tester.widget<AnimatedBuilder>(barAnimation).listenable
            as AnimationController;
    expect(pulse().isAnimating, isTrue);
    reducedMotion.value = true;
    await tester.pump();
    await tester.pump(kThemeAnimationDuration);
    expect(pulse().isAnimating, isFalse);
    await tester.pumpAndSettle();
    const cachedHint = '最近一次记录为运行中，本轮结果待确认。';
    final cached = find.descendant(
        of: find.byTooltip(cachedHint), matching: find.text('状态待确认'));
    const liveGreen = Color(0xff086b52);
    void expectRunningMarker(CloverTheme theme, [Color color = liveGreen]) {
      expect(runningMarker, findsOneWidget);
      expect(
        find.descendant(
            of: runningMarker,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color == color,
            )),
        findsNWidgets(theme == CloverTheme.moe ? 1 : 3),
      );
    }

    for (final theme in CloverTheme.values) {
      await book.setTheme(theme);
      await tester.pumpAndSettle();
      expect(find.text('运行中'), findsOneWidget);
      expectRunningMarker(theme);
      expect(find.text('已完成'), findsOneWidget);
      expect(cached, findsOneWidget);
      if (theme == CloverTheme.minimal) {
        expect(find.byIcon(Icons.check_rounded), findsWidgets);
      } else {
        final group = find
            .ancestor(of: find.text('已完成'), matching: find.byType(Row))
            .first;
        expect(
            find.descendant(
                of: group,
                matching: find.byWidgetPredicate((w) =>
                    w is DecoratedBox &&
                    w.decoration is BoxDecoration &&
                    (w.decoration as BoxDecoration).shape == BoxShape.circle &&
                    (w.decoration as BoxDecoration).border != null)),
            findsOneWidget);
      }
      final muted = cloverThemeData(theme).colorScheme.onSurfaceVariant;
      expect(tester.widget<Text>(cached).style!.color, muted);
      final running = tester.widget<Text>(find.text('运行中')).style!.color;
      final failed = tester.widget<Text>(find.text('失败')).style!.color!;
      expect(running, liveGreen);
      final badge = tester.widget<Container>(find
          .ancestor(of: find.text('运行中'), matching: find.byType(Container))
          .first);
      expect(
        (badge.decoration! as BoxDecoration).color,
        cloverThemeData(theme).colorScheme.surfaceContainer,
      );
      if (theme == CloverTheme.moe) {
        expect(failed, const Color(0xffa03b46));
        expect(tester.widget<Text>(find.text('已完成')).style!.color, muted);
      }
    }
    await book.setTheme(CloverTheme.moe);
    for (final appearance in CloverAppearance.values) {
      await book.setAppearance(appearance);
      await tester.pumpAndSettle();
      final palette =
          cloverThemeData(book.theme, appearance: appearance).colorScheme;
      final activeColor = palette.primary;
      expectRunningMarker(book.theme, activeColor);
      expect(tester.widget<Text>(find.text('运行中')).style?.color, activeColor);
      expect(tester.widget<Text>(find.text('今天')).style?.color,
          palette.onSurfaceVariant);
      expect(
        find.byWidgetPredicate((w) {
          final border = w is DecoratedBox && w.decoration is BoxDecoration
              ? (w.decoration as BoxDecoration).border
              : null;
          return border is BorderDirectional &&
              border.start == BorderSide(color: activeColor, width: 4);
        }),
        findsOneWidget,
      );
    }
    await book.setAppearance(CloverAppearance.light);
    await tester.pumpAndSettle();
    await tester.tap(find.text('task running'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionDetail), findsOneWidget);
    final current = find.byKey(const ValueKey(('turn-header', 'running-turn')));
    final older = find.byKey(const ValueKey(('turn-header', 'old-turn')));
    Finder within(Finder parent, Finder child) =>
        find.descendant(of: parent, matching: child);
    void expectCurrent(String label) {
      expect(within(current, find.text(label)), findsOneWidget);
    }

    expectCurrent('运行中');
    expect(within(current, runningMarker), findsOneWidget);
    expect(within(older, cached), findsOneWidget);
    expect(find.text('运行中'), findsOneWidget);
    // The timestamp, current badge and chevron share the turn header.
    final stamp =
        within(current, find.textContaining(RegExp(r'^\d{2}:\d{2}$')));
    final arrow = within(current, find.byIcon(Icons.expand_less));
    final currentBadge = within(current, find.text('运行中'));
    expect(stamp, findsOneWidget);
    expect(arrow, findsOneWidget);
    expect(tester.getCenter(stamp).dx,
        lessThan(tester.getCenter(currentBadge).dx));
    expect(tester.getCenter(currentBadge).dx,
        lessThan(tester.getCenter(arrow).dx));
    expect(tester.getCenter(currentBadge).dy,
        closeTo(tester.getCenter(stamp).dy, 1));
    final request = within(find.byType(MessageCard), find.text('Run task'));
    expect(tester.getBottomLeft(current).dy,
        lessThan(tester.getTopLeft(request).dy));
    expect(find.text('上次运行中'), findsNothing);

    await monitor.sync();
    await tester.pumpAndSettle();
    expectCurrent('运行中');

    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expectCurrent('离线缓存');
    expect(within(older, find.text('离线缓存')), findsOneWidget);
    expect(runningMarker, findsNothing);
    host.offline = false;
    await monitor.sync();
    await tester.pumpAndSettle();
    expectCurrent('运行中');

    for (final status in ['completed', 'failed']) {
      host.updateTurn(status, DateTime.now());
      await monitor.sync();
      await tester.pumpAndSettle();
      expectCurrent(status == 'completed' ? '已完成' : '失败');
      expect(runningMarker, findsNothing);
    }
    host.updateTurn('lastRunning', host.oldActivity);
    await monitor.sync();
    await tester.pumpAndSettle();
    expectCurrent('状态待确认');
    expect(runningMarker, findsNothing);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    host.updateTurn('lastRunning', DateTime.now());
    host.indexing = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('运行中'), findsNothing);
    expect(runningMarker, findsNothing);
    expect(cached, findsNWidgets(2));
    host.indexing = false;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('运行中'), findsOneWidget);
    expect(cached, findsOneWidget);
    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('离线缓存'), findsNWidgets(4));
    expect(runningMarker, findsNothing);
    expect(find.text('已完成'), findsNothing);
    expect(find.byTooltip('已完成'), findsOneWidget);
  });
}
