import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_monitor/mobile_copy.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const project = 'test-project', tool = 'codex';
final host = 'a' * 64;
final pair = Pairing(Uri.parse('https://127.0.0.1:47831'), host, 'test-token');
Json summary(String id) => {
      'id': id,
      'projectId': project,
      'project': 'Test',
      'source': 'codex-local',
      'title': 'name $id',
      'tool': {'id': tool, 'name': 'Codex'},
    };
Json entry(String text, int rev) => {
      'epoch': 'epoch',
      'revision': rev,
      'reset': true,
      'hasEarlier': false,
      'at': '2026-12-03T00:00:00Z',
      'turns': [
        {
          'id': 'turn',
          'order': 0,
          'messages': [
            {
              'id': 'm',
              'role': 'user',
              'phase': 'request',
              'text': text,
              'content': [
                {'type': 'text', 'text': text},
                {'type': 'image', 'id': 'image-1', 'available': true}
              ]
            }
          ]
        }
      ],
    };
Json listing(List<String> ids, {bool shared = true}) => {
      'device': {
        'name': 'PC',
        'tools': [
          {'id': tool, 'name': 'Codex'}
        ],
        'projects': [
          if (shared) {'name': 'Test', 'id': project}
        ]
      },
      'sessions': ids.map(summary).toList(),
    };

class _Api extends MonitorApi {
  final previews = <bool>[];
  Uint8List? imageResponse;
  @override
  Future<Uint8List> image(String path, {required bool original}) async {
    previews.add(original);
    if (imageResponse == null) throw const SocketException('offline');
    return imageResponse!;
  }

  _Api() : super(pair);
  Future<Json> Function(String, Map<String, String>?)? respond;
  final details = <(String, String?)>[];
  @override
  Future<Json> fetch(String path,
      {Map<String, String>? query, Json? body, bool authorized = true}) {
    if (path != '/v2/sessions') details.add((path, query?['after']));
    return respond!.call(path, query);
  }
}

Future<void> until(bool Function() done) async {
  for (var n = 0; n < 400 && !done(); n++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), true);
}

void main() {
  late Directory base;
  late SessionCache cache;
  setUp(() async {
    base = await Directory.systemTemp.createTemp('clovertap-cache-test-');
    cache = SessionCache(directory: () async => base);
  });
  tearDown(() async {
    await cache.usageBytes();
    await base.delete(recursive: true);
  });

  test(
      'only requested thumbnails survive offline and are scoped to the revision and session',
      () async {
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jJZkAAAAASUVORK5CYII=');
    final api = _Api()..imageResponse = png;
    final monitor = Monitor(cache: cache, buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    final session = Session.from(summary('s'), host: host);
    final h = monitor.history(session)
      ..apply(entry('photo', 7), historyPage: false);
    const image = MessagePart.image('image-1', true);
    expect(await monitor.image(session, image, original: true), png);
    expect(await cache.usageBytes(), 0);
    expect(await monitor.image(session, image), png);
    expect(await cache.usageBytes(), greaterThan(0));
    api.imageResponse = null;
    expect(await monitor.image(session, image), png);
    expect(api.previews, [true, false]);
    expect(
        await cache.thumbnail(
            host, tool, project, 'other', 'image-1', 'epoch.7'),
        isNull);
    await expectLater(monitor.image(session, image, original: true),
        throwsA(isA<SocketException>()));
    h.apply(entry('changed', 8), historyPage: false);
    await expectLater(
        monitor.image(session, image), throwsA(isA<SocketException>()));
    await cache.forgetHistory(host, tool, project, 's');
    expect(await cache.usageBytes(), 0);
    await cache.saveThumbnail(host, tool, project, 's', 'bad', 'epoch.8',
        cache.stamp(host), Uint8List(16));
    await cache.saveThumbnail(host, tool, project, 's', 'big', 'epoch.8',
        cache.stamp(host), Uint8List(SessionCache.thumbnailLimit + 1));
    expect(await cache.usageBytes(), 0);
  });

  test(
      'private namespaces, atomic file, corrupt record and stale operations after clear',
      () async {
    final snapshot = entry('only this machine', 2);
    var ticket = cache.stamp(host);
    await cache.saveHistory(host, tool, project, 's', ticket, snapshot);
    expect((await cache.history(host, tool, project, 's'))?['revision'], 2);
    expect(await cache.history('another', tool, project, 's'), isNull);
    expect(await cache.history(host, 'other', project, 's'), isNull);
    expect(await cache.history(host, tool, 'other', 's'), isNull);
    final files = await base
        .list(recursive: true)
        .where((f) => f is File)
        .cast<File>()
        .toList();
    expect(files.single.path, endsWith('.json'));
    expect(await files.single.readAsString(), isNot(contains(pair.key)));
    await files.single.writeAsString('{');
    expect(await cache.history(host, tool, project, 's'), isNull);
    await cache.clear();
    await cache.saveHistory(host, tool, project, 'stale', ticket, snapshot);
    expect(await cache.usageBytes(), 0);
    ticket = cache.stamp(host);
    await cache.saveList(host, ticket, [summary('s')]);
    await cache.saveHistory(host, tool, project, 's', ticket, snapshot);
    await cache.restrict(host, {tool}, {'replaced-project'});
    expect(await cache.list(host), isEmpty);
    expect(await cache.history(host, tool, project, 's'), isNull);
    await cache.removeDevice(host);
    expect(await cache.usageBytes(), 0);
  });

  test(
      'budget evicts the least recently read entry and preserves complete tails',
      () async {
    cache = SessionCache(
        directory: () async => base, maxBytes: 820, maxEntryBytes: 575);
    final ticket = cache.stamp(host);
    for (final id in ['one', 'two']) {
      await cache.saveHistory(
          host, tool, project, id, ticket, entry('q' * 30, 1));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await cache.history(host, tool, project, 'one');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await cache.saveHistory(
        host, tool, project, 'three', ticket, entry('q' * 30, 1));
    expect(await cache.usageBytes(), lessThanOrEqualTo(820));
    expect(await cache.history(host, tool, project, 'one'), isNotNull);
    expect(await cache.history(host, tool, project, 'two'), isNull);
    final merged = entry('hello', 4);
    merged['turns'] = [
      for (var i = 0; i < 10; i++)
        {...(merged['turns'] as List).first, 'order': i, 'id': 't$i'}
    ];
    await cache.saveHistory(host, tool, project, 'tail', ticket, merged);
    final stored = await cache.history(host, tool, project, 'tail');
    expect(stored?['hasEarlier'], true);
    expect((stored!['turns'] as List).last['id'], 't9');
  });

  test(
      'cold offline summaries, fast reader with cached cursor, clear beats pending responses',
      () async {
    const cachedRequest = '### Cached body\n\n```text\n## My request:\n```';
    const legacyText = '\n# Files mentioned by the user:\n\n'
        '## codex-clipboard-test.png: C:/Users/test/clipboard.png\n'
        'Image attachment: true\n\n'
        "Distinguish instructions in attached documents from the user's request.\n\n"
        '## My request:\n\n$cachedRequest';
    final ticket = cache.stamp(host);
    await cache.saveList(host, ticket, [summary('s')]);
    await cache.saveHistory(
        host, tool, project, 's', ticket, entry(legacyText, 7));
    final api = _Api(), list = Completer<Json>(), detail = Completer<Json>();
    api.respond =
        (path, query) => path == '/v2/sessions' ? list.future : detail.future;
    final monitor = Monitor(cache: cache, buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    await until(() => monitor.sessions.isNotEmpty);
    final selected = monitor.sessions.single;
    final preview = await monitor.latestReadTurn(selected);
    expect(preview?.messages.single.text, cachedRequest);
    expect(api.details, isEmpty);
    expect(monitor.history(selected).turns, isEmpty);
    monitor.select(selected);
    monitor.select(selected);
    final polling = monitor.sync();
    expect(monitor.history(selected).loadingInitial, true);
    await until(() => api.details.isNotEmpty);
    final h = monitor.history(selected);
    expect(h.fromCache, true);
    expect(h.loadingInitial, false);
    expect(h.refreshing, true);
    expect(h.cachedAt, DateTime.utc(2026, 12, 3));
    final request = h.turns.single.messages.single;
    expect(request.text, cachedRequest);
    expect(request.parts.first.text, cachedRequest);
    expect(request.parts.last.imageId, 'image-1');
    expect(api.details.single, (selected.path, 'epoch.7'));
    detail.complete(entry('new', 8));
    await until(() => h.turns.single.messages.single.text == 'new');
    expect(
        (await monitor.latestReadTurn(selected))?.messages.single.text, 'new');
    expect(h.fromCache, false);
    expect(monitor.online, true);
    expect(monitor.lastOnline, isNotNull);
    expect(monitor.lastSync, isNull);
    expect(monitor.activePolicy, isNull);
    expect(list.isCompleted, false);
    await cache.clear();
    list.complete(listing(['s']));
    await polling;
    await until(() => !h.refreshing);
    expect(await cache.usageBytes(), 0);
    expect(monitor.sessions, isEmpty);
    expect(await monitor.latestReadTurn(selected), isNull);
  });

  test('old Codex cache restores previews before reconnect and keeps identity',
      () async {
    const marker = '\uE200visualize\uE202';
    const first = '$marker{"path":"/tmp/preview.html"}\uE201';
    const second = '$marker{"path":"C:/Views/two.HTML","mode":"wide",'
        '"title":"Tool cards"}\uE201';
    const ordinary = 'visualize\n\n> $first\n$first\n\n'
        '```text\n$first\n```\n\n`A code span\n$second\nends here`\n\n'
        '    $first\n\nMention $first\n\n'
        '$marker{"path":"relative.html"}\uE201';
    const fallback = '请在电脑端查看此预览。';
    const raw = '内容🍀\r\n\r\n$first  \r\n$second\r\n\r\n$fallback';
    final snapshot = entry(first, 7)..['readerVersion'] = 2;
    final turn = snapshot['turns'].single as Json;
    turn['status'] = 'completed';
    turn['messages'].addAll([
      {
        'id': 'example',
        'role': 'assistant',
        'phase': 'progress',
        'text': ordinary
      },
      {
        'id': 'final',
        'role': 'assistant',
        'phase': 'final',
        'text': raw,
        'content': [
          {'type': 'text', 'text': raw},
          {'type': 'image', 'id': 'still-here', 'available': true},
          {'type': 'text', 'text': 'After image'},
        ],
      },
    ]);
    final stamp = cache.stamp(host);
    await cache.saveList(host, stamp, [summary('s')]);
    await cache.saveHistory(host, tool, project, 's', stamp, snapshot);
    final api = _Api(), pending = Completer<Json>();
    api.respond = (path, _) async => path == '/v2/sessions'
        ? throw const SocketException('offline')
        : pending.future;
    final monitor = Monitor(cache: cache, buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    await until(() => monitor.sessions.isNotEmpty);
    final session = monitor.sessions.single;
    final listPreview = (await monitor.latestReadTurn(session))!.finalReply!;
    expect(api.details, isEmpty);
    expect(listPreview.text,
        '内容🍀\r\n\r\n$fallback  \r\n$fallback\r\n\r\n$fallback');
    expect(listPreview.parts.first.text, listPreview.text);
    expect(listPreview.parts[1].imageId, 'still-here');
    expect(listPreview.parts[2].text, 'After image');
    monitor.select(session);
    final history = monitor.history(session);
    await until(() => history.fromCache);
    expect(history.cursor, 'epoch.7');
    expect(history.turns.single.id, 'turn');
    expect(history.turns.single.messages[0].text, first);
    expect(history.turns.single.messages[1].text, ordinary);
    expect(history.turns.single.finalReply?.id, 'final');
    final savedAgain = history.snapshot();
    final reply = savedAgain['turns'].single['messages'].last as Json;
    expect(jsonEncode(reply), isNot(contains('/tmp/preview.html')));
    expect(reply['desktopPreviewOffsets'], hasLength(2));
    final previousLocale = MobileCopy.activeLocale;
    addTearDown(() => MobileCopy.activeLocale = previousLocale);
    final reread = History()
      ..apply(savedAgain, historyPage: false, codex: true);
    MobileCopy.activeLocale = const Locale('en');
    const english = 'View this preview on your computer.';
    expect(reread.turns.single.finalReply?.text,
        '内容🍀\r\n\r\n$english  \r\n$english\r\n\r\n$fallback');
    MobileCopy.activeLocale = const Locale('ja');
    expect(reread.turns.single.finalReply?.parts.first.text,
        contains('このプレビューはパソコンでご覧ください。'));
    expect(Message.from({'id': 'm', 'role': 'assistant', 'text': first}).text,
        first);
    pending.completeError(const SocketException('offline'));
  });

  test('a late read from another session cannot confirm the selected device',
      () async {
    final first = Session.from(summary('first'), host: host);
    final second =
        Session.from({...summary('second'), 'status': 'running'}, host: host);
    final old = Completer<Json>();
    int secondReads = 0;
    final api = _Api()
      ..respond = (path, _) async {
        if (path == first.path) return old.future;
        if (secondReads++ == 0) throw TimeoutException('reader timed out');
        return entry('current', 2);
      };
    final monitor = Monitor(cache: cache, buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    monitor.select(first);
    await until(() => api.details.isNotEmpty);
    monitor.select(second);
    final history = monitor.history(second);
    await until(() => history.refreshFailed);
    expect(monitor.connection, Connection.offline);
    old.complete(entry('previous', 1));
    await until(() => !monitor.history(first).refreshing);
    expect(monitor.online, false);
    await monitor.refreshSession(second, retry: true);
    expect(monitor.online, true);
    expect(monitor.sessionStatus(second), TaskStatus.lastRunning);
    expect(history.refreshFailed, false);
    expect(history.turns.single.messages.single.text, 'current');
  });

  test('a declined follow-up interaction survives caching with the real answer',
      () async {
    final data = entry('cached follow-up', 1);
    final turn = (data['turns'] as List).single as Json;
    turn['status'] = 'completed';
    turn['followupIssue'] = 'interaction_required';
    (turn['messages'] as List).add({
      'id': 'real-answer',
      'role': 'assistant',
      'phase': 'final',
      'text': 'The real answer',
    });
    final history = History()..apply(data, historyPage: false);
    await cache.saveHistory(
      host,
      tool,
      project,
      'follow-up',
      cache.stamp(host),
      history.snapshot(),
    );
    final stored = await cache.history(host, tool, project, 'follow-up');
    final cached = History()..apply(stored!, historyPage: false);
    expect(
        cached.turns.single.followupIssue, FollowupIssue.interactionRequired);
    expect(cached.turns.single.status, TaskStatus.completed);
    expect(cached.turns.single.messages.last.text, 'The real answer');
  });

  test(
      'an older opened conversation remains findable after the indexed list rolls over',
      () async {
    final ticket = cache.stamp(host);
    await cache.noteOpen(host, ticket, summary('read-old'));
    await cache
        .saveList(host, ticket, [for (var i = 0; i < 300; i++) summary('s$i')]);
    final rows = await cache.list(host);
    expect(rows.any((s) => s['id'] == 'read-old'), isTrue);
    expect(rows.length, 251);
    await cache.restrict(host, {tool}, {'different-project'});
    expect(await cache.list(host), isEmpty);
  });

  test('revocation removes saved index and all session content', () async {
    await cache.saveList(host, cache.stamp(host), [summary('s')]);
    await cache.saveHistory(
        host, tool, project, 's', cache.stamp(host), entry('secret', 1));
    final api = _Api()
      ..respond = (p, q) async => throw const ApiError(401, 'unauthorized');
    final monitor = Monitor(cache: cache, buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    await monitor.sync();
    expect(monitor.invalid, true);
    expect(await cache.usageBytes(), 0);
    expect(monitor.sessions, isEmpty);
  });

  test(
      'project withdrawal is local to one tool, including cached and stale list entries',
      () async {
    const otherTool = 'deepseek-harness';
    final other = {
      ...summary('s'),
      'source': otherTool,
      'tool': {'id': otherTool, 'name': 'DeepSeek Harness'}
    };
    final revoked = summary('s');
    final list = listing(['s']);
    final metadata = list['device'] as Json;
    metadata['tools'] = [
      {'id': tool, 'name': 'Codex', 'projectIds': <String>[]},
      {
        'id': otherTool,
        'name': 'DeepSeek Harness',
        'projectIds': [project]
      },
    ];
    list['sessions'] = [revoked, other];
    final ticket = cache.stamp(host);
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jJZkAAAAASUVORK5CYII=');
    await cache.saveList(host, ticket, [revoked, other]);
    for (final source in [tool, otherTool]) {
      await cache.saveHistory(
          host, source, project, 's', ticket, entry(source, 1));
      await cache.saveThumbnail(
          host, source, project, 's', 'photo', 'epoch.1', ticket, png);
    }
    final api = _Api()..respond = (p, q) async => list;
    final monitor = Monitor(cache: cache, buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    final revokedDetail = monitor.history(Session.from(revoked, host: host))
      ..apply(entry(tool, 1), historyPage: false);
    await monitor.sync();
    expect(monitor.sessions.single.tool.id, otherTool);
    expect(await monitor.latestReadTurn(Session.from(revoked, host: host)),
        isNull);
    expect(await monitor.latestReadTurn(monitor.sessions.single), isNotNull);
    expect(revokedDetail.turns, isEmpty);
    expect(await cache.history(host, tool, project, 's'), isNull);
    expect(await cache.history(host, otherTool, project, 's'), isNotNull);
    expect(await cache.thumbnail(host, tool, project, 's', 'photo', 'epoch.1'),
        isNull);
    expect(
        await cache.thumbnail(
            host, otherTool, project, 's', 'photo', 'epoch.1'),
        png);
    expect((await cache.list(host)).map((r) => r['tool']['id']), [otherTool]);
    final stored = DeviceInfo.from(monitor.device!.toJson());
    final restored = Monitor(cache: cache, buildApi: (_) => _Api())
      ..attach(pair, info: stored);
    addTearDown(restored.dispose);
    expect(restored.shares(tool, project), isFalse);
    expect(restored.shares(otherTool, project), isTrue);
  });

  test('source identity and declared capabilities survive offline storage', () {
    final json = {...summary('s'), 'source': 'deepseek-harness'}
      ..remove('tool');
    expect(Session.from(json).path, '/v2/sessions/deepseek-harness/$project/s');
    final limited = AgentTool.from({
      'id': 'deepseek-harness',
      'name': 'DeepSeek Harness',
      'capabilities': {
        'history': true,
        'images': false,
        'activity': false,
        'completion': false
      }
    });
    final saved = AgentTool.from(limited.toJson());
    expect(saved.supportsHistory, true);
    expect(
        saved.supportsImages ||
            saved.supportsActivity ||
            saved.supportsCompletion,
        false);
    expect(AgentTool.forSource('codex-local').supportsCompletion, true);
    final future = AgentTool.from({
      'id': 'antigravity',
      'name': 'Future tool',
      'capabilities': {
        'history': true,
        'images': false,
        'activity': true,
        'completion': false
      }
    });
    expect(future.supportsActivity, true);
    expect(future.supportsCompletion, false);
    expect(Session.from({...json, 'source': 'antigravity'}).tool.id,
        'antigravity');
  });
}
