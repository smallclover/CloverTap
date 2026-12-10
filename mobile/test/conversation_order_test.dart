import 'chinese_test_app.dart';
import 'dart:async';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, invite;

const _onlyReply = 'clover-local-a-123e4567-e89b-42d3-a456-426614174001';
const _nativeReply = 'clover-remote-a-123e4567-e89b-42d3-a456-426614174002';
const _sourceHelp = '这组问答保存在三叶窗，Codex 原窗口中不可见。';

class _Host extends FakeHost {
  _Host() : super('Message order workstation');

  static const _tool = {'id': 'codex', 'name': 'Codex'};

  @override
  Json get device => {
        ...super.device,
        'tools': [_tool],
      };

  @override
  List<Json> get sessions => [
        {...super.sessions.single, 'source': 'codex-local', 'tool': _tool},
      ];
}

Json _message(String id, String text, String phase) => {
      'id': id,
      'text': text,
      'role': phase == 'request' ? 'user' : 'assistant',
      'phase': phase,
    };

class _OrderApi extends FakeApi {
  _OrderApi(super.pairing, super.host);

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    if (!path.endsWith('/same-thread')) {
      return super
          .fetch(path, query: query, body: body, authorized: authorized);
    }
    return {
      'epoch': 'order-test',
      'revision': 1,
      'reset': true,
      'hasEarlier': false,
      'turns': [
        {
          'id': 'old',
          'order': 0,
          'status': 'failed',
          'followupIssue': 'execution_failed',
          'messages': [
            _message('request', 'Old request', 'request'),
            _message('progress', 'Old progress', 'progress'),
          ],
        },
        {
          'id': 'latest',
          'order': 1,
          'status': 'lastRunning',
          'messages': [
            _message('request', 'Original request', 'request'),
            _message(
                'progress-1a', 'Checking the original request', 'progress'),
            _message('progress-1b', 'Finishing original checks', 'progress'),
            _message('answer', 'Original answer', 'final'),
            _message('clover-local-q-1', 'First phone request', 'request'),
            _message(_onlyReply, 'Answer saved in CloverTap', 'final'),
            _message('clover-remote-q-2', 'Second phone request', 'request'),
            _message(_nativeReply, 'Answer saved in Codex', 'final'),
            _message('next-request', 'Next user message', 'request'),
            _message('progress-2', 'Checking the next request', 'progress'),
            _message('next-answer', 'Next answer', 'final'),
            _message('live-request', 'Live user message', 'request'),
            _message('live-progress', 'Latest live progress', 'progress'),
          ],
        },
      ],
    };
  }
}

class _DeferredHistoryApi extends FakeApi {
  _DeferredHistoryApi(super.pairing, super.host, this.releaseHistory);

  final Future<void> releaseHistory;

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    if (path.endsWith('/same-thread')) await releaseHistory;
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }
}

void main() {
  testWidgets(
      'first history load is centered in the conversation area in both themes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 780);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final releaseHistory = Completer<void>();
    final host = FakeHost('loading fixture');
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) =>
          _DeferredHistoryApi(pair, host, releaseHistory.future),
      cache: SessionCache(
        directory: () async => throw StateError('Fixture has no disk cache'),
      ),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();

    await tester.pumpWidget(ListenableBuilder(
      listenable: book,
      builder: (context, _) => ChineseTestApp(
        home: MonitorHome(book: book),
        theme: cloverThemeData(book.theme),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.35),
          ),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('device-banner-$a')));
    await tester.pumpAndSettle();
    final enterTool = find.byKey(const ValueKey('wallet-open-tool'));
    await tester.ensureVisible(enterTool);
    await tester.tap(enterTool);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved conversation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final loading = find.byKey(const ValueKey('session-first-read-loading'));
    for (final theme in CloverTheme.values) {
      await book.setTheme(theme);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('正在读取会话'), findsOneWidget);
      expect(loading, findsOneWidget);
      final content =
          find.ancestor(of: loading, matching: find.byType(Expanded)).first;
      final center = tester.getCenter(content);
      expect((tester.getCenter(loading) - center).distance, lessThan(1));
      final indicator = tester.widget<LinearProgressIndicator>(find.descendant(
        of: loading,
        matching: find.byType(LinearProgressIndicator),
      ));
      expect(indicator.color, cloverThemeData(theme).colorScheme.primary);
      expect(tester.takeException(), isNull);
    }

    releaseHistory.complete();
    await tester.pumpAndSettle();
    expect(loading, findsNothing);
    expect(find.text('Reply from loading fixture'), findsOneWidget);
  });

  testWidgets('message order and individual progress groups stay in place',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1550);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({});
    final host = _Host();
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => _OrderApi(pair, host),
      cache: SessionCache(
        directory: () async => throw StateError('Fixture has no disk cache'),
      ),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '192.168.240.17'));
    await monitor.sync();
    final session = monitor.sessions.single;
    monitor.select(session);
    await monitor.sync();
    await tester.pumpWidget(ChineseTestApp(
      home: SessionDetail(book: book, monitor: monitor, session: session),
    ));
    await tester.pumpAndSettle();

    Finder message(String id, {String turn = 'latest'}) =>
        find.byKey(ValueKey('$turn/$id'));
    Finder group(String id, {String turn = 'latest'}) =>
        find.byKey(ValueKey((turn, id)));
    Finder button(Finder group) => find.descendant(
        of: group,
        matching: find.byWidgetPredicate((item) => item is TextButton));
    void inOrder(List<Finder> entries) {
      var previous = double.negativeInfinity;
      for (final entry in entries) {
        expect(entry, findsOneWidget);
        final top = tester.getTopLeft(entry).dy;
        expect(top, greaterThan(previous));
        previous = top;
      }
    }

    Future<void> tapVisible(Finder finder) async {
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final first = group('progress-1a');
    final second = group('progress-2');
    inOrder([
      message('request'),
      first,
      message('answer'),
      message('clover-local-q-1'),
      message(_onlyReply),
      message('clover-remote-q-2'),
      message(_nativeReply),
      message('next-request'),
      second,
      message('next-answer'),
      message('live-request'),
      group('live-progress'),
      message('live-progress'),
    ]);
    expect(message('progress-1a'), findsNothing);
    expect(message('progress-2'), findsNothing);

    await tapVisible(button(first));
    inOrder([
      first,
      message('progress-1a'),
      message('progress-1b'),
      message('answer'),
    ]);
    expect(message('progress-2'), findsNothing);
    await tapVisible(button(second));
    inOrder([second, message('progress-2'), message('next-answer')]);
    await tapVisible(button(first));
    expect(message('progress-1a'), findsNothing);
    expect(message('progress-2'), findsOneWidget);

    final onlyLabel = find.text('Codex · 仅三叶窗');
    expect(onlyLabel, findsOneWidget);
    expect(find.text('你 · 仅三叶窗'), findsOneWidget);
    await tapVisible(onlyLabel);
    expect(find.text(_sourceHelp), findsOneWidget);
    await tapVisible(find.text('你 · 仅三叶窗'));
    expect(find.text(_sourceHelp), findsOneWidget);

    await tapVisible(find.text('第 1 轮 · Old request'));
    final older = group('progress', turn: 'old');
    expect(message('progress', turn: 'old'), findsNothing);
    await tapVisible(button(older));
    inOrder([
      message('request', turn: 'old'),
      older,
      message('progress', turn: 'old'),
      find.textContaining('Codex 执行失败。'),
    ]);
    expect(tester.takeException(), isNull);
  });
}
