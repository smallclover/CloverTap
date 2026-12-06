import 'chinese_test_app.dart';
import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart' show FakeApi, FakeHost, fixturePairingBody, a, invite, session;

class _StatusHost extends FakeHost {
  _StatusHost() : super('Status fixture');

  bool indexing = false;
  @override
  Json get device => {
        ...super.device,
        'sourceStatus': {'opencode': indexing ? 'indexing' : 'ready'},
      };
  @override
  List<Json> get sessions => indexing
      ? []
      : [
          for (final status in ['running', 'lastRunning', 'completed', 'failed'])
            {...session(), 'id': status, 'status': status, 'title': 'task $status'},
        ];
}

void main() {
  testWidgets('running, recorded and completed badges survive theme and source changes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _StatusHost();
    final book = DeviceBook(pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
      cache: SessionCache(directory: () async => throw StateError('No disk cache')),
    )
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.31.161'));
    await monitor.sync();
    final reducedMotion = ValueNotifier(false);
    addTearDown(reducedMotion.dispose);
    await tester.pumpWidget(ListenableBuilder(
      listenable: book,
      builder: (context, child) => ChineseTestApp(
        theme: cloverThemeData(book.theme),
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
    await tester.tap(find.text('进入工具'));
    await tester.pump();
    expect(tester.hasRunningAnimations, true);
    reducedMotion.value = true;
    await tester.pump();
    expect(tester.hasRunningAnimations, false);
    await tester.pumpAndSettle();
    const cachedHint = '最近一次记录为运行中，本轮结果待确认。';
    final cached = find.descendant(of: find.byTooltip(cachedHint), matching: find.text('运行中'));
    for (final theme in CloverTheme.values) {
      await book.setTheme(theme);
      await tester.pumpAndSettle();
      expect(find.text('运行中'), findsNWidgets(2));
      expect(find.text('上次运行中'), findsNothing);
      expect(find.text('已完成'), findsOneWidget);
      expect(cached, findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsWidgets);
      final recorded = tester.widget<Text>(cached).style!.color!;
      final done = tester.widget<Text>(find.text('已完成')).style!.color!;
      expect(recorded, isNot(done));
      final running = tester.widgetList<Text>(find.text('运行中'))
          .map((badge) => badge.style!.color!)
          .singleWhere((color) => color != recorded);
      final failed = tester.widget<Text>(find.text('失败')).style!.color!;
      if (theme == CloverTheme.moe) {
        expect(running, const Color(0xff196746));
        expect(recorded, const Color(0xff80551b));
        expect(failed, const Color(0xffa03b46));
        expect(done, const Color(0xff64616c));
      }
      if (theme == CloverTheme.minimal) {
        expect(recorded.r, recorded.g);
        expect(recorded.g, recorded.b);
      }
    }
    host.indexing = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('运行中'), findsNWidgets(2));
    expect(cached, findsNWidgets(2));
    host.indexing = false;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('运行中'), findsNWidgets(2));
    expect(cached, findsOneWidget);
    host.offline = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(monitor.sessionStatus(monitor.sessions.firstWhere(
      (session) => session.status == TaskStatus.running,
    )), TaskStatus.lastRunning);
  });
}
