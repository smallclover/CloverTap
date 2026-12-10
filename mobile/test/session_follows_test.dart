import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/follow_state.dart';
import 'package:agent_monitor/follows.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, b, invite;

TurnActivity _turn(String id, int order, TaskStatus status) =>
    TurnActivity(id, order, status, DateTime.utc(2026));

class _ActivityHost extends FakeHost {
  _ActivityHost(super.name);

  List<TurnActivity> turns = [];
  List<String>? sessionIds;
  final summaries = <String, Json>{};
  final turnsBySession = <String, List<TurnActivity>>{};
  Json? toolCapabilities;
  bool sharesProject = true;
  Future<void>? activityWait;
  bool legacyActivity = false;
  int activityReads = 0, detailReads = 0;

  @override
  List<Json> get sessions {
    if (!sharesProject) return [];
    if (sessionIds == null) return super.sessions;
    return [
      for (final id in sessionIds!)
        {...super.sessions.single, 'id': id, ...?summaries[id]}
    ];
  }

  @override
  Json get device {
    final data = super.device;
    return {
      ...data,
      'sourceStatus': {'opencode': 'ready'},
      if (!sharesProject) 'projects': <Json>[],
      if (toolCapabilities != null)
        'tools': [
          for (final tool in data['tools'] as List)
            <String, dynamic>{...tool as Json, 'capabilities': toolCapabilities}
        ],
    };
  }

  List<Json> publicTurns(String session) => [
        for (final turn in turnsBySession[session] ?? turns)
          {
            'id': turn.id,
            'order': turn.order,
            'status': turn.status.name,
            'updatedAt': turn.updatedAt?.toIso8601String(),
            if (legacyActivity)
              'messages': [
                {'text': 'fixture content, not notification data'},
              ],
          },
      ];
}

class _ActivityApi extends FakeApi {
  _ActivityApi(Pairing pairing, this.script) : super(pairing, script);
  final _ActivityHost script;

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    if (script.offline) throw const SocketException('fixture offline');
    if (path.endsWith('/activity')) {
      script.activityReads++;
      await script.activityWait;
      if (script.legacyActivity) throw const ApiError(404, 'not_found');
      final segments = Uri.parse(path).pathSegments;
      return {'turns': script.publicTurns(segments[segments.length - 2])};
    }
    if (path.endsWith('/same-thread') && script.legacyActivity) {
      script.detailReads++;
      return {'turns': script.publicTurns('same-thread')};
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }
}

class _NoticeRecorder implements FollowNotices {
  bool allowed = true,
      completedChannel = true,
      watching = false,
      paused = false;
  final live = <(NoticeTarget, bool, bool)>[];
  final counts = <int>[];
  final completed = <NoticeTarget>[];
  final cleared = <NoticeTarget>[];

  @override
  Future<NoticeCapabilities> capabilities() async => NoticeCapabilities(
        enabled: allowed,
        runningEnabled: allowed,
        completedEnabled: allowed && completedChannel,
        watching: watching,
        paused: paused,
      );

  @override
  Future<NoticeCapabilities> requestPermission() => capabilities();

  @override
  Future<NoticeCapabilities> showRunning(
    NoticeTarget target, {
    required bool userInitiated,
    required bool confirmedRunning,
    int followedCount = 1,
    TaskStatus? status,
  }) async {
    live.add((target, userInitiated, confirmedRunning));
    counts.add(followedCount);
    if (userInitiated && allowed) {
      watching = true;
      paused = false;
    }
    return capabilities();
  }

  @override
  Future<NoticeCapabilities> showCompleted(CompletionNotice notice) async {
    if (allowed && completedChannel) {
      completed.addAll(notice.turns.keys
          .map((turn) => NoticeTarget.forSession(notice.address, turn)));
    }
    return capabilities();
  }

  @override
  Future<void> clearRunning(NoticeTarget target) async {
    cleared.add(target);
    watching = false;
  }

  @override
  Future<void> openSettings({String? channel}) async {}
}

Future<void> _wait(bool Function() condition, [SessionFollows? follows]) async {
  for (var tries = 0; tries < 45; tries++) {
    await follows?.poll();
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
  fail('Expected follow state was not reached');
}

void main() {
  test('upgrading preserves an individual follow and its delivered turns',
      () async {
    const address =
        SessionAddress(a, 'opencode', 'same-project', 'same-thread');
    FlutterSecureStorage.setMockInitialValues({
      SessionFollows.storageKey: jsonEncode([
        {
          'address': address.toJson(),
          'live': false,
          'completion': true,
          'seen': ['delivered'],
          'baselineOrder': 0
        },
      ])
    });
    final host = _ActivityHost('Desktop')
      ..turns = [_turn('delivered', 0, TaskStatus.completed)];
    final book = DeviceBook(
        pairingBody: fixturePairingBody, buildApi: (p) => _ActivityApi(p, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '127.0.0.1'));
    await monitor.sync();
    final notices = _NoticeRecorder();
    final follows = SessionFollows(book, notices);
    addTearDown(follows.dispose);
    await follows.restore();
    expect(follows.watchesTool(a, 'opencode'), isFalse);
    await follows.setToolWatch(monitor, monitor.tools.single, true);
    await follows.setToolWatch(monitor, monitor.tools.single, false);
    await follows.poll();
    expect(follows.forSession(address).sessionCompletion, isTrue);
    expect(follows.forSession(address).seen, {'delivered'});
    expect(notices.completed, isEmpty);
  });

  test(
      'a tool follow covers existing sessions on its own computer and keeps individual preferences on removal',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final firstHost = _ActivityHost('First')
      ..sessionIds = ['same-thread', 'tool-only'];
    final secondHost = _ActivityHost('Second');
    final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (p) => _ActivityApi(p, p.pin == a ? firstHost : secondHost))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final first = await book.pair(invite(a, '127.0.0.1'));
    final second = await book.pair(invite(b, '192.168.1.7'));
    await Future.wait([first.sync(), second.sync()]);
    final own = first.sessions.first, other = second.sessions.single;
    final toolOnly = first.sessions.last;
    final port = _NoticeRecorder();
    firstHost.turns = [_turn('already-done', 0, TaskStatus.completed)];
    final follows = SessionFollows(book, port);
    await follows.restore();
    await follows.setOptions(own, completion: true);
    await follows.setToolWatch(first, first.tools.single, true);
    await _wait(
        () => follows.forSession(toolOnly.address).seen != null, follows);
    expect(follows.watchesTool(first.hostId, 'opencode'), true);
    expect(follows.watchesTool(second.hostId, 'opencode'), false);
    expect(follows.forSession(own.address).live, true);
    expect(follows.forSession(toolOnly.address).completion, true);
    expect(follows.forSession(other.address).enabled, false);
    expect(port.completed, isEmpty);
    follows.dispose();

    final restored = SessionFollows(book, port);
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.watchesTool(first.hostId, 'opencode'), true);
    expect(restored.watchesTool(second.hostId, 'opencode'), false);
    firstHost.turnsBySession[toolOnly.id] = [
      ...firstHost.turns,
      _turn('new-result', 1, TaskStatus.completed),
    ];
    await _wait(() => port.completed.isNotEmpty, restored);
    await restored.poll();
    expect(port.completed.map((n) => (n.device, n.session, n.turn)).toList(),
        [(first.hostId, toolOnly.id, 'new-result')]);
    await restored.setToolWatch(first, first.tools.single, false);
    expect(restored.forSession(own.address).completion, true);
    expect(restored.forSession(own.address).live, false);
    expect(restored.forSession(toolOnly.address).enabled, false);
  });

  test('a reshared project after restart delivers only new completions',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _ActivityHost('Desktop')..sessionIds = ['same-thread'];
    final before = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    host.summaries['same-thread'] = {
      'status': 'lastRunning',
      'updatedAt': before.toIso8601String()
    };
    host.turns = [TurnActivity('first', 0, TaskStatus.lastRunning, before)];
    final book = DeviceBook(
        pairingBody: fixturePairingBody, buildApi: (p) => _ActivityApi(p, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '127.0.0.1'));
    await monitor.sync();
    final port = _NoticeRecorder();
    final follows = SessionFollows(book, port);
    await follows.restore();
    await follows.setToolWatch(monitor, monitor.tools.single, true);
    final address = monitor.sessions.single.address;
    await _wait(
        () => follows.forSession(address).baselineOpen.contains('first'),
        follows);

    final first = DateTime.now().toUtc();
    host.summaries[address.session] = {
      'status': 'completed',
      'updatedAt': first.toIso8601String()
    };
    host.turns = [TurnActivity('first', 0, TaskStatus.completed, first)];
    await monitor.sync();
    await _wait(() => port.completed.length == 1, follows);
    host.sharesProject = false;
    await monitor.sync();
    await _wait(() => !follows.forSession(address).enabled, follows);
    expect(follows.watchesTool(a, 'opencode'), isTrue);
    follows.dispose();

    final restored = SessionFollows(book, port);
    addTearDown(restored.dispose);
    await restored.restore();
    host.sharesProject = true;
    await monitor.sync();
    await _wait(
        () => restored.forSession(address).seen?.contains('first') == true,
        restored);
    final second = first.add(const Duration(seconds: 1));
    host.summaries[address.session] = {
      'status': 'completed',
      'updatedAt': second.toIso8601String()
    };
    host.turns.add(TurnActivity('second', 1, TaskStatus.completed, second));
    await monitor.sync();
    await _wait(() => port.completed.any((n) => n.turn == 'second'), restored);
    await restored.poll();
    expect(port.completed.map((n) => n.turn).toList(), ['first', 'second']);
  });

  test(
      'an initially empty watched tool discovers a new session while the app is in the background',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _ActivityHost('Desktop')..sessionIds = [];
    final book = DeviceBook(
        pairingBody: fixturePairingBody, buildApi: (p) => _ActivityApi(p, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '127.0.0.1'));
    await monitor.sync();
    final port = _NoticeRecorder();
    final follows = SessionFollows(book, port);
    addTearDown(follows.dispose);
    await follows.restore();
    await follows.setToolWatch(monitor, monitor.tools.single, true);
    expect(follows.watchesTool(a, 'opencode'), true);
    expect(follows.backgroundWatching, true);
    follows.foreground(false);
    host.sessionIds = ['future-thread'];
    host.turns = [_turn('working', 0, TaskStatus.running)];
    const address =
        SessionAddress(a, 'opencode', 'same-project', 'future-thread');
    await _wait(() => follows.forSession(address).seen != null, follows);
    expect(follows.forSession(address).live, true);
    host.turns = [_turn('working', 0, TaskStatus.completed)];
    await _wait(() => port.completed.isNotEmpty, follows);
    await follows.poll();
    expect(port.completed.map((n) => (n.session, n.turn)).toList(),
        [('future-thread', 'working')]);
    // These two sessions first appear in the same index refresh. Only one
    // finished after the watch began, without a poll seeing it running.
    final now = DateTime.now().toUtc();
    for (final (id, at) in [
      ('historical', now.subtract(const Duration(days: 1))),
      ('quick', now),
    ]) {
      host.sessionIds!.add(id);
      host.summaries[id] = {
        'status': 'completed',
        'updatedAt': at.toIso8601String()
      };
      host.turnsBySession[id] = [TurnActivity(id, 0, TaskStatus.completed, at)];
    }
    await _wait(() => port.completed.length == 2, follows);
    await follows.poll();
    expect(port.completed.map((n) => n.session).toList(),
        ['future-thread', 'quick']);
  });

  test(
      'pausing mid-read keeps a completed summary eligible for a retry after resume',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _ActivityHost('Desktop')..sessionIds = ['same-thread'];
    final before = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    host.summaries['same-thread'] = {
      'status': 'lastRunning',
      'updatedAt': before.toIso8601String()
    };
    host.turns = [TurnActivity('t', 0, TaskStatus.lastRunning, before)];
    final book = DeviceBook(
        pairingBody: fixturePairingBody, buildApi: (p) => _ActivityApi(p, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '127.0.0.1'));
    await monitor.sync();
    final port = _NoticeRecorder()..allowed = false;
    final follows = SessionFollows(book, port);
    addTearDown(follows.dispose);
    await follows.restore();
    await follows.setToolWatch(monitor, monitor.tools.single, true);
    final address = monitor.sessions.single.address;
    await _wait(
        () => follows.forSession(address).baselineOpen.contains('t'), follows);
    expect(follows.backgroundWatching, false);

    final completed = DateTime.now().toUtc();
    final gate = Completer<void>();
    host.activityWait = gate.future;
    host.summaries[address.session] = {
      'status': 'completed',
      'updatedAt': completed.toIso8601String()
    };
    host.turns = [TurnActivity('t', 0, TaskStatus.completed, completed)];
    await monitor.sync();
    final reads = host.activityReads;
    final inFlight = follows.poll();
    await _wait(() => host.activityReads > reads);
    follows.foreground(false);
    gate.complete();
    await inFlight;
    expect(port.completed, isEmpty);
    expect(follows.forSession(address).seen, isNot(contains('t')));

    port.allowed = true;
    follows.foreground(true);
    await _wait(() => port.completed.isNotEmpty, follows);
    await follows.poll();
    expect(port.completed.map((n) => (n.session, n.turn)).toList(),
        [('same-thread', 't')]);
  });

  test('tool watches honor adapter notification capabilities', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _ActivityHost('Desktop')
      ..toolCapabilities = {'activity': false, 'completion': true};
    final book = DeviceBook(
        pairingBody: fixturePairingBody, buildApi: (p) => _ActivityApi(p, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '127.0.0.1'));
    await monitor.sync();
    final follows = SessionFollows(book, _NoticeRecorder());
    addTearDown(follows.dispose);
    await follows.restore();
    await follows.setToolWatch(monitor, monitor.tools.single, true);
    final address = monitor.sessions.single.address;
    await _wait(() => follows.forSession(address).completion, follows);
    expect(follows.forSession(address).live, false);
    await follows.setToolWatch(monitor, monitor.tools.single, false);
    host.toolCapabilities = {'activity': false, 'completion': false};
    await monitor.sync();
    await follows.setToolWatch(monitor, monitor.tools.single, true);
    expect(follows.watchesTool(a, 'opencode'), false);
    expect(follows.forSession(address).enabled, false);
  });

  test(
    'baseline ignores past completions, catches confirmed transitions and excludes failure',
    () {
      const address = SessionAddress(a, 'codex', 'project', 'thread');
      var follow = const FollowEntry(address, completion: true).observe([
        _turn('already-completed', 30, TaskStatus.completed),
        _turn('recorded-start', 31, TaskStatus.lastRunning),
      ]);
      expect(follow.pending, isEmpty);
      follow = follow.observe([
        _turn('expanded-older-history', 4, TaskStatus.completed),
        _turn('recorded-start', 31, TaskStatus.completed),
        _turn('failed', 32, TaskStatus.failed),
        _turn('interrupted', 33, TaskStatus.interrupted),
        _turn('another-finished', 34, TaskStatus.completed),
      ]);
      expect(follow.pending, {'recorded-start', 'another-finished'});
      final saved = FollowEntry.from(
        jsonDecode(jsonEncode(follow.acknowledge(follow.pending).toJson()))
            as Json,
      );
      expect(
        saved.observe([
          _turn('another-finished', 34, TaskStatus.completed),
        ]).pending,
        isEmpty,
      );
      expect(
        saved.settings(completion: false).settings(completion: true).seen,
        isNull,
      );
    },
  );

  test(
    'multiple devices deduplicate, resume from stored baseline and clean up unbound device',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final hosts = {
        a: _ActivityHost('First desktop'),
        b: _ActivityHost('Second desktop')..legacyActivity = true,
      };
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        storage: storage,
        buildApi: (pairing) => _ActivityApi(pairing, hosts[pairing.pin]!),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final first = await book.pair(invite(a, '127.0.0.1'));
      final second = await book.pair(invite(b, '192.168.1.7'));
      await first.sync();
      await second.sync();
      final firstSession = first.sessions.single;
      final secondSession = second.sessions.single;
      final live = _NoticeRecorder();
      final follows = SessionFollows(book, live, storage: storage);
      await follows.restore();
      hosts[a]!.turns = hosts[b]!.turns = [
        _turn('past', 0, TaskStatus.completed),
      ];
      await follows.setOptions(firstSession, completion: true);
      await follows.setOptions(secondSession, completion: true);
      await _wait(
        () =>
            follows.forSession(firstSession.address).seen != null &&
            follows.forSession(secondSession.address).seen != null,
        follows,
      );
      expect(live.completed, isEmpty);
      expect(hosts[b]!.detailReads, greaterThan(0));
      follows.dispose();

      hosts[a]!.offline = true;
      hosts[a]!.turns = hosts[b]!.turns = [
        _turn('past', 0, TaskStatus.completed),
        _turn('while-away', 1, TaskStatus.completed),
      ];
      live.allowed = false;
      final restored = SessionFollows(book, live, storage: storage);
      addTearDown(restored.dispose);
      await restored.restore();
      await _wait(
        () => restored
            .forSession(secondSession.address)
            .pending
            .contains('while-away'),
        restored,
      );
      expect(live.completed, isEmpty);
      live.allowed = true;
      await _wait(() => live.completed.length == 1, restored);
      expect(live.completed.single.device, b);
      hosts[a]!.offline = false;
      await _wait(() => live.completed.length == 2, restored);
      await restored.poll();
      expect(live.completed.map((notice) => notice.device).toSet(), {a, b});
      expect(live.completed.map((notice) => notice.turn).toSet(), {
        'while-away',
      });
      expect(restored.resolve(live.completed.first)?.key, secondSession.key);
      await book.remove(a, localOnly: true);
      await _wait(
        () => !restored.forSession(firstSession.address).enabled,
        restored,
      );
      expect(restored.forSession(secondSession.address).completion, isTrue);
      expect(restored.resolve(live.completed.last), isNull);
    },
  );

  test(
    'explicit watch keeps polling in background and only confirms reported running',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final host = _ActivityHost('Fixture')
        ..turns = [_turn('t', 0, TaskStatus.lastRunning)];
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pairing) => _ActivityApi(pairing, host),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(invite(a, '127.0.0.1'));
      await monitor.sync();
      final session = monitor.sessions.single;
      final port = _NoticeRecorder();
      final follows = SessionFollows(book, port);
      addTearDown(follows.dispose);
      await follows.restore();
      await follows.setOptions(session, live: true, completion: true);
      await _wait(
        () => follows.forSession(session.address).seen != null,
        follows,
      );
      expect(port.live.where((event) => event.$2).length, 1);
      expect(port.live.every((event) => !event.$3), isTrue);
      follows.foreground(false);
      host.turns = [_turn('t', 0, TaskStatus.running)];
      await _wait(
        () => port.live.any((event) => !event.$2 && event.$3),
        follows,
      );
      host.turns = [_turn('t', 0, TaskStatus.completed)];
      await _wait(() => port.completed.length == 1, follows);
      expect(port.completed.single.turn, 't');
      expect(host.activityReads, greaterThanOrEqualTo(3));
      await follows.setOptions(session, live: false);
      expect(port.cleared, isEmpty);
      expect(follows.forSession(session.address).completion, isTrue);
      await follows.setOptions(session, completion: false);
      expect(port.cleared.single.session, session.id);
    },
  );
  test(
      'a newly completed turn uses the visible live history as its baseline before the first activity read',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = _ActivityHost('Fixture')
      ..turns = [_turn('now', 2, TaskStatus.completed)];
    final book = DeviceBook(
        pairingBody: fixturePairingBody, buildApi: (p) => _ActivityApi(p, host))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(invite(a, '127.0.0.1'));
    await monitor.sync();
    final session = monitor.sessions.single;
    monitor.history(session).apply({
      'epoch': 'live',
      'revision': 1,
      'reset': true,
      'hasEarlier': false,
      'turns': [
        {'id': 'now', 'order': 2, 'status': 'lastRunning', 'messages': []}
      ],
    }, historyPage: false);
    final port = _NoticeRecorder()..completedChannel = false;
    final follows = SessionFollows(book, port);
    addTearDown(follows.dispose);
    await follows.restore();
    await follows.setOptions(session, completion: true);
    await _wait(
        () => follows.forSession(session.address).pending.contains('now'),
        follows);
    expect(port.live, isEmpty);
    expect(port.completed, isEmpty);
    port.completedChannel = true;
    follows.foreground(true);
    await _wait(() => port.completed.length == 1 && follows.backgroundWatching,
        follows);
    expect(port.completed.single.turn, 'now');
    expect(port.live.every((e) => !e.$3), true);
  });

  test(
      'completion-only monitors every session in background, pauses deliberately, and resumes on demand',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final one = _ActivityHost('One')
      ..turns = [_turn('one', 0, TaskStatus.lastRunning)];
    final two = _ActivityHost('Two')
      ..turns = [_turn('two', 0, TaskStatus.lastRunning)];
    final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (p) => _ActivityApi(p, p.pin == a ? one : two))
      ..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final first = await book.pair(invite(a, '127.0.0.1'));
    final second = await book.pair(invite(b, '192.168.1.7'));
    await Future.wait([first.sync(), second.sync()]);
    final sessionA = first.sessions.single, sessionB = second.sessions.single;
    final port = _NoticeRecorder();
    final follows = SessionFollows(book, port);
    addTearDown(follows.dispose);
    await follows.restore();
    await follows.setOptions(sessionA, completion: true);
    await follows.setOptions(sessionB, completion: true);
    await _wait(
        () =>
            follows.forSession(sessionA.address).seen != null &&
            follows.forSession(sessionB.address).seen != null,
        follows);
    expect(follows.followedCount, 2);
    expect(follows.systemWatching(sessionB.address), true);
    expect(port.live.where((e) => e.$2).length, 1);
    expect(port.counts.last, 2);
    follows.foreground(false);
    final delay = Completer<void>();
    one.activityWait = delay.future;
    two.turns = [_turn('two', 0, TaskStatus.completed)];
    final polling = follows.poll();
    await _wait(() => port.completed.length == 1);
    expect(port.completed.single.device, b);
    expect(port.completed.single.turn, 'two');
    expect(port.live.every((e) => !e.$3), true);
    delay.complete();
    await polling;
    port.watching = false;
    port.paused = true;
    follows.nativeStopped(port.live.last.$1, 'stopped');
    await _wait(() => !follows.backgroundWatching);
    final reads = two.activityReads;
    await follows.poll();
    expect(two.activityReads, reads);
    follows.foreground(true);
    await _wait(() => follows.capabilities.paused);
    expect(port.watching, false);
    await follows.restartSystemWatch(sessionB);
    expect(follows.backgroundWatching, true);
    await follows.setOptions(sessionA, completion: false);
    expect(follows.systemWatching(sessionB.address), true);
    await follows.setOptions(sessionB, completion: false);
    expect(port.watching, false);
    expect(port.completed.length, 1);
  });
}
