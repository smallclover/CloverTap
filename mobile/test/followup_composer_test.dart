import 'package:agent_monitor/mobile_copy.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show
        FakeApi,
        FakeHost,
        fixturePairingBody,
        fixtureAccessPolicy,
        fixtureDeviceId,
        a,
        invite;

const _prompt = '  请对比两张图 🍀  ';
const _route = '/v2/sessions/codex/same-project/same-thread';
const _serverTurn = 'server-turn';
const _queuedSubmission = 'native-queued-id';
const _storage = FlutterSecureStorage();

class _Host extends FakeHost {
  _Host() : super('工作电脑');

  Json? capabilities = {'history': true, 'followup': true};
  bool codex = true;
  var path = AccessPath.lan;
  var permission = 'readWrite';
  var status = 'completed';
  String? followupIssue;
  bool echo = false;
  int olderTurns = 0;
  int revisionOffset = 0;
  bool nativeReply = true;
  bool repeatNativeEcho = false;
  bool oldSameText = false;
  final correlated = <({String id, String text})>[];
  final requests = <({String id, String text})>[];
  final queueChecks = <bool>[];
  final taskModes = <bool>[];
  final interactionModes = <String?>[];
  final pendingInteractions = <Json>[];
  final submittedInteractions = <Json>[];
  Future<Json> Function(String)? receive;

  Json get tool => {
        'id': codex ? 'codex' : 'opencode',
        'name': codex ? 'Codex' : 'OpenCode',
        if (capabilities != null) 'capabilities': capabilities,
      };

  @override
  Json get device => {
        ...super.device,
        'accessPolicy': fixtureAccessPolicy(
          channel: path == AccessPath.lan ? 'lan' : 'remote',
          permission: permission,
        ),
        'tools': [tool]
      };

  @override
  List<Json> get sessions => [
        {
          ...super.sessions.single,
          'source': codex ? 'codex-local' : 'opencode-local',
          'tool': tool,
          'status': status,
        },
      ];

  Json detail() => {
        'epoch': 'followup-test',
        'revision': revisionOffset + correlated.length + (echo ? 2 : 1),
        'reset': true,
        'hasEarlier': false,
        'turns': [
          for (var i = 0; i < olderTurns; i++)
            {
              'id': 'previous-$i',
              'order': i,
              'status': 'completed',
              'messages': [
                {
                  'id': 'previous-$i-answer',
                  'role': 'assistant',
                  'text': '更早的回答 $i'
                },
              ],
            },
          {
            'id': 'old-turn',
            'order': olderTurns,
            'status': echo ? 'completed' : status,
            'messages': [
              if (oldSameText)
                {'id': 'older-unrelated', 'role': 'user', 'text': _prompt},
              {'id': 'previous', 'role': 'assistant', 'text': '已有会话记录'},
              for (final (index, pair) in correlated.indexed)
                {
                  'id': 'correlated-$index',
                  'role': 'user',
                  'text': pair.text,
                  'clientUserMessageId': pair.id,
                },
            ],
          },
          if (echo)
            {
              'id': _serverTurn,
              'order': olderTurns + 1,
              'status': status,
              if (followupIssue != null) 'followupIssue': followupIssue,
              'messages': [
                {
                  'id': 'request',
                  'role': 'user',
                  'text': requests.last.text,
                  'clientUserMessageId': _clientId(requests.last.id)
                },
                if (repeatNativeEcho)
                  {
                    'id': 'duplicate-request',
                    'role': 'user',
                    'text': requests.last.text,
                    'clientUserMessageId': _clientId(requests.last.id)
                  },
                if (nativeReply)
                  {'id': 'response', 'role': 'assistant', 'text': '这是电脑同步的回复'}
                else
                  {
                    'id': 'progress',
                    'role': 'assistant',
                    'phase': 'progress',
                    'text': '正在整理本轮结果'
                  },
              ],
            },
        ],
      };
}

Json _accepted(String id) => {
      'requestId': id,
      'status': 'accepted',
      'turnId': _serverTurn,
    };

Json _queued(String id) => {
      'requestId': id,
      'status': 'queued',
      'queuedSubmissionId': _queuedSubmission,
    };

// The gateway formats the digest as UUIDv8 by editing the hex nibbles.
String _clientId(String id) {
  String digest(String value) => sha256.convert(utf8.encode(value)).toString();
  final hex =
      digest(jsonEncode([fixtureDeviceId, 'same-project', 'same-thread', id]));
  final variant = ((int.parse(hex[16], radix: 16) & 3) | 8).toRadixString(16);
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-8${hex.substring(13, 16)}-'
      '$variant${hex.substring(17, 20)}-${hex.substring(20, 32)}';
}

Finder _outgoing(String id) => find.byKey(ValueKey('followup/$id'));

class _Api extends FakeApi {
  _Api(Pairing pairing, this.fixture) : super(pairing, fixture);
  final _Host fixture;
  AccessPath? _previous;
  Object _routeToken = Object();

  @override
  AccessPath get access => fixture.path;

  @override
  Object get followupRoute {
    if (_previous != access) {
      _previous = access;
      _routeToken = Object();
    }
    return _routeToken;
  }

  @override
  Object followupRouteFor(Json metadata) => followupRoute;

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    if (path.endsWith('/interactions')) {
      if (query?['id'] != null) return {'status': 'resolved'};
      return {'pending': fixture.pendingInteractions};
    }
    if (path.endsWith('/same-thread') && !fixture.offline && !fixture.revoked) {
      return fixture.detail();
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }

  @override
  Future<Json> answerCodexInteraction(String path, Json answer) async {
    expectSync(path, _route);
    fixture.submittedInteractions.add(answer);
    fixture.pendingInteractions.clear();
    return {'status': 'submitted'};
  }

  @override
  Future<Json> sendFollowup(
    String path,
    String requestId,
    String text, {
    bool checkQueue = false,
    bool safeMode = false,
    bool taskMode = false,
    String? interactionMode,
  }) async {
    expectSync(path, _route);
    expectSync(
      requestId,
      matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'),
    );
    fixture.requests.add((id: requestId, text: text));
    fixture.queueChecks.add(checkQueue);
    fixture.taskModes.add(taskMode);
    fixture.interactionModes.add(interactionMode);
    final receive = fixture.receive;
    return receive == null ? _accepted(requestId) : await receive(requestId);
  }
}

Future<(DeviceBook, Monitor, Session)> _start(
  WidgetTester tester,
  _Host host, {
  bool restore = false,
  double width = 320,
  Locale locale = const Locale('zh', 'CN'),
  CloverTheme theme = CloverTheme.moe,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 740);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  if (!restore) FlutterSecureStorage.setMockInitialValues({});
  final book = DeviceBook(
    pairingBody: fixturePairingBody,
    storage: _storage,
    buildApi: (pair) => _Api(pair, host),
    cache: SessionCache(
      directory: () async => throw StateError('Fixture has no disk cache'),
    ),
  )..foreground(false);
  await book.restore();
  final monitor =
      restore ? book.device(a)! : await book.pair(invite(a, '192.168.240.17'));
  await monitor.sync();
  final session = monitor.sessions.single;
  monitor.select(session);
  MobileCopy.activeLocale = locale;
  addTearDown(() => MobileCopy.activeLocale = const Locale('zh', 'CN'));
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('zh', 'CN'), Locale('en'), Locale('ja')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: cloverThemeData(theme),
    home: SessionDetail(book: book, monitor: monitor, session: session),
  ));
  await tester.pumpAndSettle();
  return (book, monitor, session);
}

final _field = find.byType(TextField, skipOffstage: false);
Finder _filledButton(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
final _send = _filledButton('发送');
final _retry = find.widgetWithText(TextButton, '查状态');
final _checkQueue = _retry;
final _restoreDraft = find.widgetWithText(TextButton, '恢复草稿');
final _expandComposer = find.byKey(const ValueKey('expand-followup'));

String _draft(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller!.text;
bool _enabled(WidgetTester tester, Finder finder) =>
    tester.widget<ButtonStyleButton>(finder).onPressed != null;

Future<void> _openStopWaiting(WidgetTester tester, String id) async {
  final action = find.byKey(ValueKey(('followup-stop-waiting', id)));
  expect(action.hitTestable(), findsOneWidget);
  expect(
      find.descendant(
        of: find.byKey(ValueKey(('followup-receipt', id))),
        matching: action,
      ),
      findsOneWidget);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

Future<void> _checkReceiptDetail(
  WidgetTester tester,
  String id,
  String excerpt, {
  String? absent,
}) async {
  expect(find.textContaining(excerpt), findsNothing);
  await tester.tap(find.byKey(ValueKey(('followup-details', id))));
  await tester.pumpAndSettle();
  final dialog = find.byType(AlertDialog);
  final detail =
      find.descendant(of: dialog, matching: find.byType(SelectableText));
  final text = tester.widget<SelectableText>(detail).data;
  expect(text, contains(excerpt));
  if (absent != null) expect(text, isNot(contains(absent)));
  await tester
      .tap(find.descendant(of: dialog, matching: find.byType(TextButton)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'a pending POST only shows a receipt after acceptance and history echoes just once',
      (tester) async {
    final host = _Host();
    final (book, monitor, _) = await _start(tester, host);
    addTearDown(book.dispose);
    final reply = Completer<Json>();
    host.receive = (_) => reply.future;

    expect(tester.widget<TextField>(_field).minLines, 1);
    expect(_enabled(tester, _send), isFalse);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pump(const Duration(milliseconds: 500));
    expect(host.requests.single.text, _prompt);
    expect(_outgoing(host.requests.single.id), findsOneWidget);
    expect(_draft(tester), isEmpty);
    expect(find.text('正在发送'), findsOneWidget);
    expect(find.text('电脑已接收'), findsNothing);
    expect(find.byKey(const ValueKey('$_serverTurn/request')), findsNothing);
    expect(_enabled(tester, _send), isFalse);

    final request = host.requests.single;
    reply.complete({
      ..._accepted(request.id),
      'clientUserMessageId': _clientId(request.id)
    });
    await tester.pumpAndSettle();
    expect(_draft(tester), isEmpty);
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(_outgoing(host.requests.single.id), findsOneWidget);
    expect(find.byKey(const ValueKey('$_serverTurn/request')), findsNothing);

    host
      ..echo = true
      ..followupIssue = 'interaction_required';
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('$_serverTurn/request')), findsOneWidget);
    expect(find.text('这是电脑同步的回复'), findsOneWidget);
    expect(find.text(FollowupIssue.interactionRequired.label), findsOneWidget);
    expect(_outgoing(request.id), findsNothing);
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(host.requests, hasLength(1));
  });

  testWidgets(
      'latest shows the just-sent bubble and identical prompts reconcile by ID',
      (tester) async {
    final host = _Host()
      ..path = AccessPath.remoteRelay
      ..oldSameText = true
      ..olderTurns = 18;
    final (book, monitor, _) = await _start(tester, host);
    addTearDown(book.dispose);
    final timeline = find.byType(ListView).last;
    await tester.drag(timeline, const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('followup-latest')), findsOneWidget);
    expect(_field, findsNothing);
    await tester.tap(_expandComposer);
    await tester.pumpAndSettle();

    final firstHttp = Completer<Json>();
    host.receive = (_) => firstHttp.future;
    await tester.enterText(_field, _prompt);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    await tester.tap(_send);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final first = host.requests.single;
    expect(_outgoing(first.id), findsOneWidget);
    final sending = find.descendant(
      of: _outgoing(first.id),
      matching: find.text('正在发送'),
    );
    expect(sending, findsOneWidget);
    expect(find.text('电脑已接收'), findsNothing);
    expect(find.text('等待 Codex 回复…'), findsNothing);
    final timelineRect = tester.getRect(timeline);
    final receiptRect = tester.getRect(sending);
    expect(receiptRect.top, greaterThanOrEqualTo(timelineRect.top));
    expect(receiptRect.bottom, lessThanOrEqualTo(timelineRect.bottom));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('followup-latest')), findsNothing);

    host.correlated.add((id: _clientId(first.id), text: _prompt));
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(_outgoing(first.id), findsNothing);
    expect(find.byKey(const ValueKey('old-turn/correlated-0')), findsOneWidget);
    expect(find.text('电脑已接收'), findsOneWidget);

    final secondHttp = Completer<Json>();
    host.receive = (_) => secondHttp.future;
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final second = host.requests.last;
    expect(second.id, isNot(first.id));
    expect(_outgoing(second.id), findsOneWidget);
    firstHttp.complete(
        {..._accepted(first.id), 'clientUserMessageId': _clientId(first.id)});
    secondHttp.completeError(const SocketException('receipt interrupted'));
    await tester.pumpAndSettle();
    expect(_outgoing(second.id), findsOneWidget);
    expect(_outgoing(first.id), findsNothing);
    expect(find.text('送达待确认'), findsOneWidget);
    expect(
        find.descendant(
            of: _outgoing(second.id), matching: find.text('等待 Codex 回复…')),
        findsNothing);

    host.correlated.add((id: _clientId(second.id), text: _prompt));
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(_outgoing(second.id), findsNothing);
    expect(find.byKey(const ValueKey('old-turn/correlated-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('old-turn/correlated-1')), findsOneWidget);
    expect(host.requests, [first, second]);
  });

  testWidgets('reading collapses the composer and preserves a multiline draft',
      (tester) async {
    final host = _Host()..olderTurns = 22;
    final (book, _, _) = await _start(tester, host);
    addTearDown(book.dispose);
    final timeline = find.byType(ListView).last;
    final singleLine = tester.getSize(_field).height;
    const text = '第一行\n第二行\n第三行';
    await tester.enterText(_field, text);
    await tester.pumpAndSettle();
    expect(tester.getSize(_field).height, greaterThan(singleLine));
    await tester.drag(timeline, const Offset(0, 620));
    await tester.pumpAndSettle();
    expect(_field, findsNothing);
    expect(find.text('继续草稿'), findsOneWidget);
    expect(find.byKey(const ValueKey('followup-latest')), findsOneWidget);
    await tester.tap(_expandComposer);
    await tester.pumpAndSettle();
    expect(_draft(tester), text);
    await tester.drag(timeline, const Offset(0, 420));
    await tester.pumpAndSettle();
    expect(_field, findsNothing);
    await tester.tap(find.byKey(const ValueKey('followup-latest')));
    await tester.pumpAndSettle();
    expect(_draft(tester), text);
    expect(host.requests, isEmpty);
  });

  testWidgets(
      'linked receipt retains a bubble across restart until history syncs',
      (tester) async {
    final host = _Host()..path = AccessPath.remoteRelay;
    host.receive = (id) async => {
          ..._accepted(id),
          'turnId': 'old-turn',
          'clientUserMessageId': _clientId(id),
        };
    final (book, _, _) = await _start(tester, host);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final sent = host.requests.single;
    expect(_outgoing(sent.id), findsOneWidget);
    expect(find.text('电脑已接收'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    book.dispose();

    final (restored, monitor, _) = await _start(tester, host, restore: true);
    addTearDown(restored.dispose);
    expect(_outgoing(sent.id), findsOneWidget);
    host.correlated.add((id: _clientId(sent.id), text: _prompt));
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(_outgoing(sent.id), findsNothing);
    expect(find.byKey(const ValueKey('old-turn/correlated-0')), findsOneWidget);
    expect(host.requests, [sent]);
  });

  testWidgets(
      'a queued receipt stays read-only across restart until the original ID returns a turn',
      (tester) async {
    final host = _Host()..receive = (id) async => _queued(id);
    final (book, _, _) = await _start(tester, host);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final first = host.requests.single;
    expect(find.text('已排队，等待执行'), findsOneWidget);
    expect(_outgoing(first.id), findsOneWidget);
    expect(find.text('电脑已接收'), findsNothing);
    expect(_enabled(tester, _send), isFalse);
    expect(_draft(tester), isEmpty);
    expect(tester.widget<TextField>(_field).readOnly, isTrue);
    expect(find.byKey(const ValueKey('$_serverTurn/request')), findsNothing);
    expect(
      (await _storage.readAll()).values.any((value) =>
          value.contains(first.id) && value.contains(_queuedSubmission)),
      isTrue,
    );
    expect(host.queueChecks, [false]);
    await tester.pumpWidget(const SizedBox.shrink());
    book.dispose();

    final (restored, monitor, _) = await _start(tester, host, restore: true);
    addTearDown(restored.dispose);
    expect(find.text('已排队，等待执行'), findsOneWidget);
    expect(_outgoing(first.id), findsOneWidget);
    expect(_draft(tester), isEmpty);
    expect(host.requests, [first]);
    host.receive = (id) async => {'status': 'accepted', 'requestId': id};
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(find.text('已排队，等待执行'), findsOneWidget);
    expect(find.text('电脑已接收'), findsNothing);

    host.receive = (id) async => _accepted(id);
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(host.requests, [first, first, first]);
    expect(host.queueChecks, [false, true, true]);
    expect(_draft(tester), isEmpty);
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(find.byKey(const ValueKey('$_serverTurn/request')), findsNothing);
    expect(
      (await _storage.readAll())
          .values
          .any((value) => value.contains(first.id)),
      isTrue,
    );
    host.echo = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('$_serverTurn/request')), findsOneWidget);
  });

  testWidgets(
      'ending a queued wait clears only the local record after confirmation',
      (tester) async {
    final host = _Host()..receive = (id) async => _queued(id);
    final (book, _, _) = await _start(tester, host);
    addTearDown(book.dispose);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final first = host.requests.single;

    host.receive = (_) async => throw const ApiError(400, 'invalid_followup');
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    await _checkReceiptDetail(tester, first.id, '暂不支持查看排队状态');
    await _openStopWaiting(tester, first.id);
    expect(find.textContaining('仍可能执行'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(SelectableText, _prompt)),
        findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '继续等待'));
    await tester.pumpAndSettle();
    expect(find.text('已排队，等待执行'), findsOneWidget);

    await _openStopWaiting(tester, first.id);
    await tester.tap(find.widgetWithText(FilledButton, '结束等待'));
    await tester.pumpAndSettle();
    expect(find.text('已排队，等待执行'), findsNothing);
    expect(_draft(tester), isEmpty);
    expect(tester.widget<TextField>(_field).readOnly, isFalse);
    expect(host.requests, [first, first]);
    expect(host.queueChecks, [false, true]);
    expect(
      (await _storage.readAll())
          .values
          .any((value) => value.contains(first.id)),
      isFalse,
    );
  });

  testWidgets(
      'automatic status readback needs a selected queued chat in the foreground',
      (tester) async {
    final host = _Host()..receive = (id) async => _queued(id);
    final (book, _, _) = await _start(tester, host);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final first = host.requests.single;
    await tester.pumpWidget(const SizedBox.shrink());
    book.dispose();

    final (restored, monitor, session) =
        await _start(tester, host, restore: true);
    addTearDown(restored.dispose);
    expect(monitor.followupDraft(session).queued, isTrue);
    expect(monitor.canRetryFollowup(session), isTrue);
    host.receive = (id) async => _accepted(id);
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(host.requests, [first]);

    monitor.select(null);
    monitor.foreground(true);
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(host.requests, [first]);

    monitor.select(session);
    await monitor.sync();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(monitor.connection, Connection.online);
    expect(monitor.canRetryFollowup(session), isTrue);
    expect(monitor.followupDraft(session).notice, isNull);
    expect(host.requests, [first, first]);
    expect(host.queueChecks, [false, true]);
    expect(find.text('电脑已接收'), findsOneWidget);
    monitor.foreground(false);
  });

  testWidgets(
      'an interrupted send survives restart and checks the same ID and exact text',
      (tester) async {
    final host = _Host();
    final (book, _, _) = await _start(tester, host);
    host.receive = (_) async {
      host.offline = true;
      throw const SocketException('connection lost before the receipt');
    };
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(_draft(tester), isEmpty);
    expect(_enabled(tester, _retry), isFalse);
    final first = host.requests.single;
    final saved = await _storage.readAll();
    expect(
        saved.values.any(
            (value) => value.contains(first.id) && value.contains(_prompt)),
        isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    book.dispose();

    host.offline = false;
    host.receive = null;
    host.status = 'running';
    final (restored, _, _) = await _start(tester, host, restore: true);
    addTearDown(restored.dispose);
    expect(_draft(tester), isEmpty);
    expect(find.text('送达待确认'), findsOneWidget);
    expect(tester.widget<TextField>(_field).readOnly, isTrue);
    await tester.tap(_retry);
    await tester.pumpAndSettle();
    expect(host.requests, [first, first]);
    expect(host.queueChecks, [false, true]);
    expect(_draft(tester), isEmpty);
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(_outgoing(first.id), findsOneWidget);
  });

  testWidgets(
      'an explicit end to waiting removes the pending record without a new send',
      (tester) async {
    final host = _Host()
      ..receive = (_) async {
        throw const ApiError(409, 'followup_uncertain');
      };
    final (book, _, _) = await _start(tester, host);
    addTearDown(book.dispose);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();

    await _openStopWaiting(tester, host.requests.single.id);
    expect(find.textContaining('追问可能已经到达电脑'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '结束等待'));
    await tester.pumpAndSettle();
    expect(_draft(tester), isEmpty);
    expect(host.requests, hasLength(1));
    expect(_enabled(tester, _send), isFalse);
    expect(
        (await _storage.readAll())
            .values
            .any((value) => value.contains(host.requests.single.id)),
        isFalse);
  });

  testWidgets(
      'permission updates from the computer and rejections keep the draft',
      (tester) async {
    final host = _Host()
      ..permission = 'read'
      ..capabilities = {'history': true};
    final (book, monitor, _) = await _start(tester, host);
    addTearDown(book.dispose);
    expect(_field, findsNothing);
    expect(find.text('已有会话记录'), findsOneWidget);
    expect(find.byTooltip(MobileCopy.phonePermissionHelp.zh), findsOneWidget);
    expect(find.text('输入授权码'), findsNothing);
    host.permission = 'readWrite';
    host.capabilities = {'history': true, 'followup': true};
    await monitor.sync();
    await tester.pumpAndSettle();

    host.receive = (_) async => throw const ApiError(409, 'thread_busy');
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    await _checkReceiptDetail(tester, host.requests.last.id, '仍在运行');
    expect(_draft(tester), isEmpty);
    expect(tester.widget<TextField>(_field).readOnly, isTrue);
    await tester.tap(_restoreDraft);
    await tester.pumpAndSettle();
    expect(_draft(tester), _prompt);
    expect(tester.widget<TextField>(_field).readOnly, isFalse);
    expect(find.text('电脑已接收'), findsNothing);

    host.receive =
        (_) async => throw const ApiError(409, 'thread_desktop_owned');
    await tester.tap(_send);
    await tester.pumpAndSettle();
    await _checkReceiptDetail(tester, host.requests.last.id, '桌面仍占用');
    expect(_draft(tester), isEmpty);
    expect(_restoreDraft, findsOneWidget);
    expect(find.text('电脑已接收'), findsNothing);
  });

  testWidgets('busy and remote sessions keep history and block a new send',
      (tester) async {
    final host = _Host()..status = 'running';
    final (book, monitor, _) = await _start(tester, host);
    addTearDown(book.dispose);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    expect(find.text(MobileCopy.followupBusyHint.zh), findsOneWidget);
    expect(_enabled(tester, _send), isFalse);
    expect(find.text('已有会话记录'), findsOneWidget);

    host.path = AccessPath.remoteDirect;
    host.permission = 'read';
    host.status = 'completed';
    host.capabilities = {'history': true};
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(find.text('远程只读'), findsOneWidget);
    expect(_draft(tester), _prompt);
    expect(_enabled(tester, _send), isFalse);
    expect(host.requests, isEmpty);
  });

  testWidgets('remote write waits for refreshed access and checks the same ID',
      (tester) async {
    final host = _Host();
    final (book, monitor, session) = await _start(tester, host);
    addTearDown(book.dispose);
    host.path = AccessPath.remoteRelay;
    expect(
        monitor.followupAvailability(session), FollowupAvailability.checking);
    expect(monitor.canRetryFollowup(session), isFalse);
    await monitor.sync();
    await tester.pumpAndSettle();
    await tester.enterText(_field, _prompt);
    await tester.pump();
    host.receive = (_) async => throw const SocketException('response lost');
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(find.text('送达待确认'), findsOneWidget);
    expect(find.text('重试同一条'), findsNothing);
    final request = host.requests.single;
    host.path = AccessPath.lan;
    await monitor.sync();
    await tester.pumpAndSettle();
    host.receive = (id) async => _accepted(id);
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(host.requests, [request, request]);
    expect(host.queueChecks, [false, true]);
    expect(find.text('电脑已接收'), findsOneWidget);
  });

  testWidgets('rescanning with a rotated bearer keeps the pending receipt ID',
      (tester) async {
    final host = _Host();
    final (book, monitor, session) = await _start(tester, host);
    addTearDown(book.dispose);
    await tester.enterText(_field, _prompt);
    host.receive = (_) async => throw const SocketException('response lost');
    await tester.pumpAndSettle();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final id = host.requests.single.id;

    host.token = 'z' * 43;
    expect(await book.pair(invite(a, '192.168.240.17')), same(monitor));
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(monitor.followupDraft(session).submittedId, id);

    host.receive = (requestId) async => {
          ..._accepted(requestId),
          'clientUserMessageId': _clientId(requestId),
        };
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(host.requests.map((request) => request.id), [id, id]);
    expect(host.queueChecks, [false, true]);
    expect(monitor.followupDraft(session).received, isTrue);
  });

  testWidgets('read-only remote follow-up points to desktop permissions',
      (tester) async {
    final host = _Host()
      ..path = AccessPath.remoteRelay
      ..permission = 'read'
      ..capabilities = {'history': true};
    final (book, _, _) = await _start(tester, host);
    addTearDown(book.dispose);
    expect(find.byTooltip(MobileCopy.phonePermissionHelp.zh), findsOneWidget);
    expect(find.text('输入授权码'), findsNothing);
    expect(_send, findsNothing);
  });

  testWidgets('active phone refreshes after a desktop permission change',
      (tester) async {
    final host = _Host()..capabilities = {'history': true};
    final (book, monitor, session) = await _start(tester, host);
    addTearDown(book.dispose);
    expect(monitor.followupAvailability(session), FollowupAvailability.hidden);
    host.capabilities = {
      'history': true,
      'followup': true,
      'safeFollowup': true
    };
    await monitor.sync(immediate: true);
    await tester.pumpAndSettle();
    expect(monitor.followupAvailability(session), FollowupAvailability.ready);
    host.capabilities = {'history': true};
    await monitor.sync(immediate: true);
    await tester.pumpAndSettle();
    expect(monitor.followupAvailability(session), FollowupAvailability.hidden);
    expect(host.requests, isEmpty);
  });

  testWidgets('safe LAN follow-up clears input and explains distinct failures',
      (tester) async {
    final host = _Host()
      ..capabilities = {
        'history': true,
        'followup': true,
        'safeFollowup': true
      };
    final (book, _, _) = await _start(tester, host);
    addTearDown(book.dispose);
    final reply = Completer<Json>();
    host.receive = (_) => reply.future;
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(find.text('正在发送'), findsOneWidget);
    expect(find.text('等待 Codex 回复…'), findsNothing);
    expect(_draft(tester), isEmpty);
    reply.completeError(const ApiError(409, 'remote_session_unavailable'));
    await tester.pumpAndSettle();
    await _checkReceiptDetail(
      tester,
      host.requests.last.id,
      '请更新 Codex',
      absent: '释放会话',
    );
    expect(_draft(tester), isEmpty);
    await tester.tap(_restoreDraft);
    await tester.pumpAndSettle();
    expect(_draft(tester), _prompt);
    expect(host.requests, hasLength(1));

    host.receive =
        (_) async => throw const ApiError(503, 'remote_provider_unavailable');
    await tester.tap(_send);
    await tester.pumpAndSettle();
    await _checkReceiptDetail(tester, host.requests.last.id, '检查模型连接');
    expect(_draft(tester), isEmpty);
    await tester.tap(_restoreDraft);
    await tester.pumpAndSettle();
    expect(_draft(tester), _prompt);

    host.receive = (_) async => throw const ApiError(409, 'remote_text_only');
    await tester.tap(_send);
    await tester.pumpAndSettle();
    await _checkReceiptDetail(tester, host.requests.last.id, 'Codex 没有给出纯文字回答');
    expect(_draft(tester), isEmpty);
    expect(_restoreDraft, findsOneWidget);
    expect(host.requests, hasLength(3));
  });

  testWidgets('a matched rejection receipt offers draft recovery after restart',
      (tester) async {
    final host = _Host()..path = AccessPath.remoteRelay;
    final (book, _, _) = await _start(tester, host);
    host.receive = (_) async => throw const SocketException('receipt lost');
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final first = host.requests.single;
    expect(_draft(tester), isEmpty);
    host.receive = (_) async =>
        throw const ApiError(409, 'remote_text_only', requestId: 'different');
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(_draft(tester), isEmpty);
    expect(_restoreDraft, findsNothing);

    host.receive = (id) async => throw ApiError(
          503,
          'remote_provider_unavailable',
          requestId: id,
        );
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(_draft(tester), isEmpty);
    await _checkReceiptDetail(tester, first.id, '检查模型连接');
    expect(tester.widget<TextField>(_field).readOnly, isTrue);
    expect(_restoreDraft, findsOneWidget);
    expect(_outgoing(first.id), findsOneWidget);
    expect(host.requests, [first, first, first]);
    expect(host.queueChecks, [false, true, true]);
    await tester.pumpWidget(const SizedBox.shrink());
    book.dispose();

    final (restored, _, _) = await _start(tester, host, restore: true);
    addTearDown(restored.dispose);
    expect(_draft(tester), isEmpty);
    expect(_restoreDraft, findsOneWidget);
    expect(_outgoing(first.id), findsOneWidget);
    await tester.tap(_restoreDraft);
    await tester.pumpAndSettle();
    expect(_draft(tester), _prompt);
    expect(_outgoing(first.id), findsOneWidget);
    await _checkReceiptDetail(tester, first.id, '检查模型连接');
    expect(tester.widget<TextField>(_field).readOnly, isFalse);
    expect(_enabled(tester, _send), isTrue);
    expect(host.requests, [first, first, first]);
  });

  testWidgets(
      'remote task mode sends a native queue request and checks without submitting again',
      (tester) async {
    final host = _Host()
      ..path = AccessPath.remoteRelay
      ..capabilities = {
        'history': true,
        'followup': true,
        'codexTaskFollowup': true
      }
      ..receive = (id) async => _queued(id);
    final (book, _, _) = await _start(tester, host);
    addTearDown(book.dispose);
    expect(find.text('Codex 任务'), findsNothing);
    await tester.enterText(_field, _prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(host.taskModes, [true]);
    expect(host.queueChecks, [false]);
    expect(find.text('已排队，等待执行'), findsOneWidget);
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(host.requests, [host.requests.first, host.requests.first]);
    expect(host.queueChecks, [false, true]);
  });

  testWidgets(
      'an authorized phone starts interactive mode and replies to the pending question once',
      (tester) async {
    final host = _Host()
      ..capabilities = {
        'history': true,
        'followup': true,
        'codexTaskFollowup': true,
        'codexInteractive': true,
        'codexAutomaticFollowup': true
      };
    final (book, monitor, _) = await _start(tester, host);
    addTearDown(book.dispose);
    monitor.foreground(true);
    await tester.pump();
    expect(find.text('普通 Codex 任务 ▾'), findsNothing);
    await tester.enterText(_field, 'Ask me a question');
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(host.interactionModes, ['auto']);
    host.pendingInteractions.add({
      'id': 'native-question',
      'kind': 'questions',
      'blocking': true,
      'questions': [
        {
          'id': 'alias',
          'header': '昵称',
          'text': '输入验收昵称',
          'freeText': true,
          'options': []
        },
      ],
    });
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('待你处理'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Clover QA');
    await tester.tap(find.text('提交答案'));
    await tester.pumpAndSettle();
    expect(host.submittedInteractions, [
      {
        'id': 'native-question',
        'answers': {'alias': 'Clover QA'}
      },
    ]);
    expect(find.text('待你处理'), findsNothing);
    monitor.foreground(false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (width, locale, theme) in [
    (320.0, const Locale('en'), CloverTheme.minimal),
    (390.0, const Locale('ja'), CloverTheme.moe),
    (412.0, const Locale('zh', 'CN'), CloverTheme.minimal),
  ]) {
    testWidgets(
        'multiline with keyboard at $width dp, ${locale.languageCode}, $theme',
        (tester) async {
      final host = _Host()..olderTurns = 28;
      final (book, _, _) = await _start(tester, host,
          width: width, locale: locale, theme: theme);
      addTearDown(book.dispose);
      final initial = tester.getSize(_field).height;
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(
          _field, List.filled(10, 'A longer draft · 下書き · 草稿').join('\n'));
      await tester.pumpAndSettle();
      expect(tester.getSize(_field).height, greaterThan(initial));
      expect(tester.getRect(find.byKey(const ValueKey('send-followup'))).bottom,
          lessThan(460));
      expect(tester.takeException(), isNull);
      expect(host.requests, isEmpty);
    });
  }

  testWidgets(
      'the sent bubble advances by receipt and turn events while history stays put',
      (tester) async {
    final host = _Host()
      ..olderTurns = 22
      ..capabilities = {
        'history': true,
        'followup': true,
        'codexTaskFollowup': true,
        'codexInteractive': true,
        'codexAutomaticFollowup': true
      };
    final (book, monitor, _) = await _start(tester, host, width: 390);
    addTearDown(book.dispose);
    final response = Completer<Json>();
    host.receive = (_) => response.future;
    const prompt = 'Review the layout.\nKeep **these characters**.';
    await tester.enterText(_field, prompt);
    await tester.pump();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    final request = host.requests.single;
    expect(_enabled(tester, _send), isFalse);
    expect(find.text('正在发送'), findsOneWidget);
    expect(
        find.descendant(
          of: _outgoing(request.id),
          matching: find.widgetWithText(SelectableText, prompt),
        ),
        findsOneWidget);
    response.complete(_queued(request.id));
    await tester.pumpAndSettle();
    expect(find.text('已排队，等待执行'), findsOneWidget);
    host.receive =
        (id) async => {..._accepted(id), 'clientUserMessageId': _clientId(id)};
    await tester.tap(_checkQueue);
    await tester.pumpAndSettle();
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(
        find.descendant(of: _outgoing(request.id), matching: find.text('已完成')),
        findsNothing);
    host
      ..echo = true
      ..status = 'running'
      ..nativeReply = false
      ..repeatNativeEcho = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(_outgoing(request.id), findsNothing);
    expect(
        find.descendant(
          of: find.byKey(const ValueKey('$_serverTurn/request')),
          matching: find.widgetWithText(SelectableText, prompt),
        ),
        findsOneWidget);
    expect(find.byKey(const ValueKey('$_serverTurn/duplicate-request')),
        findsNothing);
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(find.text('等待 Codex 回复…'), findsOneWidget);
    expect(find.text(MobileCopy.progressRecords.format([1])), findsOneWidget);
    final timeline = find.byType(ListView).last;
    await tester.drag(timeline, const Offset(0, 620));
    await tester.pumpAndSettle();
    final position = tester.widget<ListView>(timeline).controller!.offset;
    expect(position, greaterThan(0));

    host
      ..status = 'failed'
      ..followupIssue = 'execution_failed'
      ..nativeReply = true
      ..revisionOffset += 1;
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(tester.widget<ListView>(timeline).controller!.offset,
        closeTo(position, 1));
    expect(find.text('这是电脑同步的回复'), findsNothing);
    expect(find.byKey(const ValueKey('followup-latest')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('followup-latest')));
    await tester.pumpAndSettle();
    expect(find.text('这是电脑同步的回复'), findsOneWidget);
    expect(find.text('失败'), findsOneWidget);
    expect(host.requests, [request, request]);
    expect(host.queueChecks, [false, true]);
    expect(host.interactionModes, ['auto', null]);
  });

  testWidgets('the connected path supplies the effective write permission',
      (tester) async {
    final host = _Host()
      ..permission = 'read'
      ..capabilities = {
        'history': true,
        'followup': true,
        'codexTaskFollowup': true,
        'codexInteractive': true,
        'codexAutomaticFollowup': true
      };
    final (book, monitor, session) = await _start(tester, host);
    addTearDown(book.dispose);
    expect(_send, findsNothing);
    host
      ..path = AccessPath.remoteRelay
      ..permission = 'readWrite';
    await monitor.sync();
    await tester.pumpAndSettle();
    await tester.enterText(_field, _prompt);
    host.permission = 'read';
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(_enabled(tester, _send), isFalse);
    host
      ..path = AccessPath.lan
      ..permission = 'readWrite';
    await monitor.sync();
    await tester.pumpAndSettle();
    expect(_draft(tester), _prompt);
    expect(_enabled(tester, _send), isTrue);
    host.accessDenied = true;
    await monitor.sync();
    await tester.pumpAndSettle();
    await monitor.submitFollowup(session);
    expect(host.requests, isEmpty);
  });

  for (final codex in [true, false]) {
    testWidgets('an unsupported source hides the composer (Codex: $codex)',
        (tester) async {
      final host = _Host()..codex = codex;
      if (codex) host.capabilities = null;
      final (book, _, _) = await _start(tester, host);
      addTearDown(book.dispose);
      expect(_field, findsNothing);
      expect(find.text('输入授权码'), findsNothing);
      expect(find.text('已有会话记录'), findsOneWidget);
    });
  }
}
