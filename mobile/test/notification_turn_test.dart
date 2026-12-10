import 'chinese_test_app.dart';
import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, access, invite;

const target = 'target-signal-21';
const newer = 'following-weather-22';

Json turn(String id, int order, {bool done = true}) => {
      'id': id,
      'order': order,
      'status': done ? 'completed' : 'running',
      'messages': [
        {'id': 'q', 'role': 'user', 'phase': 'request', 'text': 'question $id'},
        {
          'id': 'a',
          'role': 'assistant',
          'phase': done ? 'final' : 'progress',
          'text': done ? 'answer $id' : 'pending $id'
        }
      ]
    };

Json page(List<Json> turns) =>
    {'epoch': 'qa', 'revision': 4, 'reset': true, 'turns': turns};

class FocusApi extends FakeApi {
  FocusApi(super.pairing, super.host);
  int attempts = 0;
  Object? failure;
  Json? focusPage;
  @override
  Future<Json> fetch(String path,
      {Map<String, String>? query, Json? body, bool authorized = true}) async {
    if (query?['around'] == target) {
      attempts++;
      if (failure != null) throw failure!;
      return focusPage ?? page([turn(target, 0), turn(newer, 1)]);
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }
}

Future<(FocusApi, DeviceBook, Monitor, Session)> setup(
    {bool legacyShortcuts = false}) async {
  FlutterSecureStorage.setMockInitialValues({
    if (legacyShortcuts)
      DeviceBook.storageKey: jsonEncode({
        'devices': [SavedDevice(access(a, '192.168.240.17')).toJson()],
        'theme': 'minimal',
        'startup': {'host': a, 'tool': 'opencode'},
        'pinned': [],
      }),
  });
  late FocusApi api;
  final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (p) => api = FocusApi(p, FakeHost('Window')))
    ..foreground(false);
  await book.restore();
  final monitor =
      book.device(a) ?? await book.pair(invite(a, '192.168.240.17'));
  await monitor.sync();
  final session = monitor.sessions.single;
  return (api, book, monitor, session);
}

void main() {
  for (final (width, brightness, reduced, short) in [
    (390.0, Brightness.light, false, false),
    (320.0, Brightness.dark, true, false),
    (390.0, Brightness.light, true, true),
  ]) {
    testWidgets(
        'completion first screen contains the last final reply opening '
        'at width $width, reduced motion $reduced, short reply $short',
        (tester) async {
      final (api, book, monitor, session) = await setup();
      addTearDown(book.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final request = List.filled(95, 'Long original question.').join('\n\n');
      const firstLine = 'Target final opening.';
      final finalText = short
          ? firstLine
          : [firstLine, ...List.filled(95, 'Long final answer.')].join('\n\n');
      final focused = turn(target, 53)
        ..['messages'] = [
          {'id': 'q', 'role': 'user', 'phase': 'request', 'text': request},
          {
            'id': 'before',
            'role': 'assistant',
            'phase': 'final',
            'text': 'Earlier final answer.'
          },
          {
            'id': 'p',
            'role': 'assistant',
            'phase': 'progress',
            'text': 'Folded progress.'
          },
          {
            'id': 'last',
            'role': 'assistant',
            'phase': 'final',
            'text': finalText
          },
        ];
      final earlier =
          List.generate(53, (index) => turn('history-$index', index));
      api.focusPage = page([...earlier, focused, turn(newer, 54, done: false)]);
      monitor.history(session).apply(api.focusPage!, historyPage: false);
      await tester.pumpWidget(ChineseTestApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(reduced ? 1.25 : 1),
          ),
          child: child!,
        ),
        home: MonitorHome(book: book),
      ));
      await tester.pumpAndSettle();
      final dynamic home = tester.state(find.byType(MonitorHome));
      final opening = home.openNotification(session.address, target,
          completion: true, turnOrder: 53) as Future<void>;
      await tester.pump(const Duration(milliseconds: 1));
      await opening;
      await tester.pumpAndSettle();

      final viewport =
          tester.getRect(find.byKey(const ValueKey('session-reader-timeline')));
      final answer = find.text(firstLine, findRichText: true);
      expect(answer, findsOneWidget);
      final origin = find.text('来自通知');
      final originRect = tester.getRect(origin);
      final answerRect = tester.getRect(answer);
      expect(originRect.top, inInclusiveRange(viewport.top, viewport.top + 40));
      expect(answerRect.top, greaterThan(originRect.bottom));
      expect(answerRect.bottom, lessThan(viewport.bottom));
      expect(find.text('第 54 轮').hitTestable(), findsOneWidget);
      expect(find.text(session.displayTitle).hitTestable(), findsOneWidget);
      expect(
          find.text('Earlier final answer.', findRichText: true).hitTestable(),
          findsNothing);
      expect(find.text('Folded progress.', findRichText: true), findsNothing);

      monitor.history(session).apply({
        ...page([...earlier, focused, turn(newer, 54)]),
        'revision': 5
      }, historyPage: false);
      monitor.notifyListeners();
      await tester.pumpAndSettle();
      expect(tester.getRect(answer), answerRect);
      expect(tester.getRect(origin), originRect);
      expect(find.textContaining('answer $newer', findRichText: true),
          findsNothing);
    });
  }

  testWidgets('a completion opens a preview-only reply from the around API',
      (tester) async {
    final (api, book, _, session) = await setup();
    addTearDown(book.dispose);
    const hint = '请在电脑端查看此预览。';
    final focused = turn(target, 53);
    final messages = focused['messages'] as List;
    focused['messages'] = <Json>[
      messages.first as Json,
      {
        ...messages.last as Json,
        'text': hint,
        'desktopPreviewOffsets': [0],
      },
    ];
    api.focusPage = page([focused, turn(newer, 54, done: false)]);
    await tester.pumpWidget(ChineseTestApp(home: MonitorHome(book: book)));
    await tester.pumpAndSettle();
    final dynamic home = tester.state(find.byType(MonitorHome));
    final opening = home.openNotification(session.address, target,
        completion: true, turnOrder: 53) as Future<void>;
    await tester.pump(const Duration(milliseconds: 1));
    await opening;
    await tester.pumpAndSettle();

    expect(api.attempts, 1);
    expect(find.text('来自通知').hitTestable(), findsOneWidget);
    expect(find.text('第 54 轮').hitTestable(), findsOneWidget);
    expect(find.text(hint, findRichText: true).hitTestable(), findsOneWidget);
    expect(find.text('这轮已完成，暂时无法读取最终回复'), findsNothing);
  });

  testWidgets('a completion without a final reply gives specific feedback',
      (tester) async {
    final (api, book, monitor, session) = await setup();
    addTearDown(book.dispose);
    final stale = turn(target, 53)..['status'] = 'running';
    api.focusPage = page([stale, turn(newer, 54)]);
    await tester.pumpWidget(ChineseTestApp(
        home: SessionDetail(
      book: book,
      monitor: monitor,
      session: session,
      initialTurn: target,
      completionNotice: true,
    )));
    await tester.pumpAndSettle();
    expect(find.text('这轮已完成，暂时无法读取最终回复'), findsOneWidget);
    expect(find.textContaining('answer $target', findRichText: true),
        findsNothing);
  });

  testWidgets(
      'a notification still opens its exact turn from a restored device home',
      (tester) async {
    final (_, book, _, session) = await setup(legacyShortcuts: true);
    addTearDown(book.dispose);
    await tester.pumpWidget(ChineseTestApp(home: MonitorHome(book: book)));
    await tester.pumpAndSettle();
    expect(find.text('我的设备'), findsOneWidget);
    expect(find.byType(SessionDetail), findsNothing);

    // Invoke the same home callback as the Android notification dispatcher.
    final dynamic home = tester.state(find.byType(MonitorHome));
    final opening =
        home.openNotification(session.address, target) as Future<void>;
    await tester.pump(const Duration(milliseconds: 1));
    await opening;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(SessionDetail), findsOneWidget);
    expect(find.textContaining('answer $target', findRichText: true),
        findsWidgets);
    expect(
        find.textContaining('answer $newer', findRichText: true), findsNothing);
  });

  testWidgets('revoked access at notification open never reads a cached reply',
      (tester) async {
    final (api, book, monitor, session) = await setup();
    addTearDown(book.dispose);
    monitor
        .history(session)
        .apply(page([turn(target, 53)]), historyPage: false);
    api.host.accessDenied = true;
    await monitor.sync();
    expect(monitor.accessRevoked, isTrue);
    await tester.pumpWidget(ChineseTestApp(home: MonitorHome(book: book)));
    await tester.pumpAndSettle();
    final dynamic home = tester.state(find.byType(MonitorHome));
    final opening = home.openNotification(session.address, target,
        completion: true) as Future<void>;
    await tester.pump(const Duration(milliseconds: 1));
    await opening;
    await tester.pump();
    expect(find.text('当前已无权查看这条会话'), findsOneWidget);
    expect(find.byType(SessionDetail), findsNothing);
    expect(api.attempts, 0);
  });

  testWidgets(
      'a completion notification automatically opens the exact older answer after reconnecting',
      (tester) async {
    final (api, book, monitor, session) = await setup();
    addTearDown(book.dispose);
    final live = monitor.history(session)
      ..apply(page([turn(target, 0, done: false), turn(newer, 1)]),
          historyPage: false);
    live.fromCache = true;
    api.failure = const SocketException('network switch');
    await tester.pumpWidget(ChineseTestApp(
        home: SessionDetail(
            book: book,
            monitor: monitor,
            session: session,
            initialTurn: target)));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('自动定位轮次'), findsOneWidget);
    expect(find.textContaining('pending $target'), findsNothing);
    expect(find.textContaining('answer $newer'), findsNothing);
    api.failure = null;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(api.attempts, 2);
    expect(find.textContaining('answer $target', findRichText: true),
        findsWidgets);
    expect(
        find.textContaining('answer $newer', findRichText: true), findsNothing);
  });

  testWidgets(
      'a deleted notification turn stops retrying and cannot show a cached answer',
      (tester) async {
    final (api, book, monitor, session) = await setup();
    addTearDown(book.dispose);
    monitor
        .history(session)
        .apply(page([turn(target, 0), turn(newer, 1)]), historyPage: false);
    api.failure = const ApiError(404, 'not_found');
    await tester.pumpWidget(ChineseTestApp(
        home: SessionDetail(
            book: book,
            monitor: monitor,
            session: session,
            initialTurn: target)));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('电脑上已找不到指定轮次'), findsOneWidget);
    expect(find.textContaining('answer $target', findRichText: true),
        findsNothing);
    expect(api.attempts, 1);
  });

  test('only a complete authorized local answer can bridge a temporary outage',
      () async {
    final (api, book, monitor, session) = await setup();
    addTearDown(book.dispose);
    monitor
        .history(session)
        .apply(page([turn(target, 0), turn(newer, 1)]), historyPage: false);
    api.failure = const SocketException('network switch');
    final focused = await monitor.around(session, target);
    expect(focused.turns.map((t) => t.id), [target]);
    api.failure = const ApiError(401, 'unauthorized');
    await expectLater(
        monitor.around(session, target), throwsA(isA<ApiError>()));
    expect(monitor.invalid, isTrue);
    await expectLater(
        monitor.around(session, target), throwsA(isA<ApiError>()));
  });
}
