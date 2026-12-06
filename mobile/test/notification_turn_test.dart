import 'chinese_test_app.dart';
import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart' show FakeApi, FakeHost, fixturePairingBody, a, access, invite;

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
  @override
  Future<Json> fetch(String path,
      {Map<String, String>? query, Json? body, bool authorized = true}) async {
    if (query?['around'] == target) {
      attempts++;
      if (failure != null) throw failure!;
      return page([turn(target, 0), turn(newer, 1)]);
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }
}

Future<(FocusApi, DeviceBook, Monitor, Session)> setup(
    {bool legacyShortcuts = false}) async {
  FlutterSecureStorage.setMockInitialValues({
    if (legacyShortcuts)
      DeviceBook.storageKey: jsonEncode({
        'devices': [SavedDevice(access(a, '192.168.31.161')).toJson()],
        'theme': 'minimal',
        'startup': {'host': a, 'tool': 'opencode'},
        'pinned': [],
      }),
  });
  late FocusApi api;
  final book =
      DeviceBook(pairingBody: fixturePairingBody, buildApi: (p) => api = FocusApi(p, FakeHost('Window')))
        ..foreground(false);
  await book.restore();
  final monitor =
      book.device(a) ?? await book.pair(invite(a, '192.168.31.161'));
  await monitor.sync();
  final session = monitor.sessions.single;
  return (api, book, monitor, session);
}

void main() {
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
