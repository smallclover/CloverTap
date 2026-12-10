import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, a, access, fixtureAccessPolicy;

const _text = '  Keep this line.\nThen this one. 🍀  ';
const _storage = FlutterSecureStorage();

class _Host extends FakeHost {
  _Host() : super('Follow-up test host');

  final _previousUpdate = DateTime.now().subtract(const Duration(minutes: 1));
  String permission = 'readWrite';
  String? echoedClientId;
  String latestStatus = 'running';
  int revision = 1;
  final requests = <({String id, String text, bool checkOnly})>[];
  FutureOr<Json> Function(String)? respond;

  final Json codex = {
    'id': 'codex',
    'name': 'Codex',
    'capabilities': {'history': true, 'followup': true}
  };

  @override
  Json get device => {
        ...super.device,
        'accessPolicy': fixtureAccessPolicy(permission: permission),
        'tools': [codex],
      };

  @override
  List<Json> get sessions => [
        {
          ...super.sessions.single,
          'source': 'codex-local',
          'tool': codex,
          'updatedAt': _previousUpdate.toIso8601String(),
        }
      ];

  @override
  Json get turnFixture => {
        'epoch': 'test',
        'revision': revision,
        'reset': true,
        'hasEarlier': false,
        'turns': [
          {
            'id': 'previous',
            'order': 0,
            'status': 'completed',
            'updatedAt': _previousUpdate.toIso8601String(),
            'messages': [
              {'id': 'previous-prompt', 'role': 'user', 'text': _text},
            ],
          },
          if (echoedClientId case final clientId?)
            {
              'id': 'next',
              'order': 1,
              'status': latestStatus,
              'updatedAt': DateTime.now().toIso8601String(),
              'messages': [
                {
                  'id': 'actual-prompt',
                  'role': 'user',
                  'text': _text,
                  'clientUserMessageId': clientId,
                },
              ],
            },
        ]
      };
}

class _Api extends FakeApi {
  _Api(Pairing pairing, this.fixture) : super(pairing, fixture);

  final _Host fixture;

  @override
  AccessPath get access =>
      fixture.offline ? AccessPath.offline : AccessPath.lan;

  @override
  Object followupRouteFor(Json metadata) => followupRoute;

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
    fixture.requests.add((id: requestId, text: text, checkOnly: checkQueue));
    return await fixture.respond!(requestId);
  }
}

Pairing get _pairing => access(a, '192.168.240.17');

Future<(Monitor, Session)> _open(_Host host) async {
  final monitor = Monitor(
    buildApi: (pairing) => _Api(pairing, host),
    cache: SessionCache(
      directory: () async => throw StateError('No disk cache'),
    ),
    storage: _storage,
  )..foreground(false);
  addTearDown(monitor.dispose);
  monitor.attach(_pairing);
  await monitor.restoreFollowupDrafts();
  await monitor.sync();
  final session = monitor.sessions.single;
  await monitor.refreshSession(session);
  return (monitor, session);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('offline drafts preserve exact text and wait for explicit send',
      () async {
    final host = _Host();
    final (monitor, session) = await _open(host);
    host.offline = true;
    await monitor.sync();
    expect(monitor.followupAvailability(session), FollowupAvailability.offline);
    final draft = _text * 90;
    monitor.editFollowupDraft(session, draft);
    await monitor.submitFollowup(session);
    expect(FollowupDraft.validText(draft), isFalse);
    expect(host.requests, isEmpty);

    host.offline = false;
    final (restored, restoredSession) = await _open(host);
    expect(restored.followupDraft(restoredSession).text, draft);
    expect(restored.followupAvailability(restoredSession),
        FollowupAvailability.ready);
    await restored.submitFollowup(restoredSession);
    expect(host.requests, isEmpty);
  });

  test('restores original request IDs and text from older saved records',
      () async {
    const acceptedId = '11111111-1111-4111-8111-111111111111';
    const pendingId = '22222222-2222-4222-8222-222222222222';
    await _storage.write(
      key: 'clovertap_pending_followups_v1_$a',
      value: jsonEncode({
        jsonEncode([a, 'codex', 'same-project', 'same-thread']): {
          'accepted': {acceptedId: 'Earlier request'},
          'requestId': pendingId,
          'text': _text,
        },
      }),
    );
    final host = _Host()
      ..respond = (id) => {
            'requestId': id,
            'status': 'queued',
            'queuedSubmissionId': 'still-queued',
          };
    final (monitor, session) = await _open(host);
    final entries =
        monitor.followupTimeline(session, monitor.history(session).turns);
    expect(entries.map((entry) => entry.id), [acceptedId, pendingId]);
    expect(entries.last.state, FollowupMessageState.uncertain);
    await monitor.checkFollowupStatus(session, requestId: pendingId);
    expect(host.requests, [(id: pendingId, text: _text, checkOnly: true)]);
    expect(monitor.latestLocalFollowup(session)?.state,
        FollowupMessageState.queued);
  });

  test('query preserves request identity and recovery replaces the failed turn',
      () async {
    final host = _Host()
      ..respond = (_) => throw const SocketException('receipt lost');
    final (monitor, session) = await _open(host);
    final draft = monitor.followupDraft(session);
    monitor.editFollowupDraft(session, _text);
    await monitor.submitFollowup(session);
    final first = host.requests.single;
    expect(monitor.latestLocalFollowup(session)?.state,
        FollowupMessageState.uncertain);
    await monitor.submitFollowup(session);
    await monitor.checkFollowupStatus(session,
        requestId: 'a different request');
    expect(host.requests, [first]);

    host.respond = (id) => throw ApiError(409, 'thread_busy', requestId: id);
    await monitor.checkFollowupStatus(session, requestId: first.id);
    expect(host.requests.last, (id: first.id, text: _text, checkOnly: true));
    expect(monitor.latestLocalFollowup(session)?.canRestore, isTrue);
    monitor.restoreFollowupText(session, requestId: 'a different request');
    expect(draft.text, isEmpty);
    monitor.restoreFollowupText(session, requestId: first.id);
    expect(draft.text, _text);
    expect(monitor.latestLocalFollowup(session)?.canRestore, isFalse);

    host.respond =
        (id) => {'status': 'accepted', 'requestId': id, 'turnId': 'previous'};
    await monitor.submitFollowup(session);
    final second = host.requests.last;
    expect(second.id, isNot(first.id));
    expect(second.checkOnly, isFalse);
    final sent = monitor.latestLocalFollowup(session)!;
    expect(sent.id, second.id);
    expect(sent.state, FollowupMessageState.accepted);
    expect(sent.turnId, isNull);
    expect(monitor.followupTimeline(session, monitor.history(session).turns),
        [sent]);

    host.echoedClientId = sent.clientUserMessageId;
    host.revision++;
    await monitor.refreshSession(session);
    expect(monitor.latestLocalFollowup(session), isNull);
    final history = monitor.history(session);
    final received = monitor.followupTimeline(session, history.turns).single;
    expect(received.turnId, 'next');
    expect(received.id, second.id);
    expect(monitor.followupTimeline(session, [history.turns.first]), isEmpty);
    expect(monitor.sessionStatus(session), TaskStatus.running);

    host.latestStatus = 'completed';
    host.revision++;
    await monitor.refreshSession(session);
    expect(monitor.sessionStatus(session), TaskStatus.completed);
    final (restored, restoredSession) = await _open(host);
    expect(restored.latestLocalFollowup(restoredSession), isNull);
    expect(restored.followupTimeline(restoredSession, const []), isEmpty);
  });

  test('reattach during a send keeps the pending ID and ignores a late receipt',
      () async {
    final response = Completer<Json>();
    final dispatched = Completer<void>();
    final host = _Host()
      ..respond = (_) {
        dispatched.complete();
        return response.future;
      };
    final (monitor, session) = await _open(host);
    monitor.editFollowupDraft(session, _text);
    final send = monitor.submitFollowup(session);
    await dispatched.future;
    final first = host.requests.single;

    monitor.attach(_pairing);
    await monitor.sync();
    expect(monitor.followupDraft(session).sending, isFalse);
    response.complete({
      'requestId': first.id,
      'status': 'accepted',
      'turnId': 'previous',
    });
    await send;
    expect(monitor.latestLocalFollowup(session)?.state,
        FollowupMessageState.uncertain);
    host
      ..permission = 'read'
      ..respond = (id) => {
            'requestId': id,
            'status': 'queued',
            'queuedSubmissionId': 'queued-request',
          };
    await monitor.sync();
    expect(monitor.followupAvailability(session),
        FollowupAvailability.pairingRequired);
    await monitor.checkFollowupStatus(session, requestId: first.id);
    expect(host.requests.last, (id: first.id, text: _text, checkOnly: true));
    expect(monitor.latestLocalFollowup(session)?.state,
        FollowupMessageState.queued);
  });
}
