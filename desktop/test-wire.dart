import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'flutter/lib/bridge.dart';

Future<void> main(List<String> args) async {
  final root = Directory(args.single);
  final fixture = await Directory.systemTemp.createTemp('clov-wire-');
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  final bridge = DesktopBridge(programDirectory: root);
  final codex = await Directory('${fixture.path}/codex/sessions')
      .create(recursive: true);
  final project = await Directory('${fixture.path}/示例项目').create();
  final state = await Directory('${fixture.path}/state').create();
  await File('${state.path}/projects.json').writeAsString(
    jsonEncode({
      'roots': [project.path],
    }),
  );
  final data = [
    {
      'type': 'session_meta',
      'payload': {'id': 'sample-session', 'cwd': project.path, 'source': 'cli'},
    },
    {
      'type': 'event_msg',
      'payload': {'type': 'task_started', 'turn_id': 'turn-1'},
    },
    {
      'type': 'event_msg',
      'payload': {'type': 'user_message', 'message': '中文提问'},
    },
    {
      'type': 'event_msg',
      'payload': {'type': 'agent_message', 'message': '长正文。' * 6000},
    },
    {
      'type': 'event_msg',
      'payload': {'type': 'task_complete', 'turn_id': 'turn-1'},
    },
  ];
  await File('${codex.path}/rollout-test.jsonl').writeAsString(
    data
            .map((d) => jsonEncode({'timestamp': '2026-01-01T00:00:00Z', ...d}))
            .join('\n') +
        '\n',
  );
  try {
    await bridge.open([
      '--state-dir',
      state.path,
      '--codex-home',
      codex.parent.path,
      '--port',
      port.toString(),
    ]);
    await bridge.call('init');
    Json info = {};
    List<Json> sessions = [];
    for (var i = 0; i < 40; i++) {
      info = await bridge.call('info') as Json;
      if (info['running'] == true) {
        final data =
            await bridge.call('read', {'path': '/v2/sessions'}) as Json;
        sessions = rows(data['sessions']);
        if (sessions.isNotEmpty) break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (sessions.length != 1) throw StateError('Isolated session missing');
    final s = sessions.single;
    final detail = await bridge.call('read', {
      'path': '/v2/sessions/codex/${s['projectId']}/${s['id']}',
    }) as Json;
    if (!jsonEncode(detail).contains('长正文。' * 6000))
      throw StateError('Long UTF-8 response missing');
    final changed = await bridge.call('tools', {
      'revision': info['revision'],
      'tools': [],
    }) as Json;
    if ((changed['tools'] as List).isNotEmpty)
      throw StateError('Tool removal failed');
    await bridge.call('info');
    print(
      'Real Dart/Windows wire passed init, repeated info/read, Codex session, long UTF-8 detail, tool removal and clean exit.',
    );
  } finally {
    await bridge.close();
    await fixture.delete(recursive: true);
  }
}
