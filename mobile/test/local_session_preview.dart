import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/iroh.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/mobile_copy.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
const a = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const b = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const credential = 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';
const invitation = 'yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy';

const fixtureProof = {
  'code': invitation,
  'pairPublicKey': 'AQID',
  'pairSignature': 'BAUG',
};

Future<Json> fixturePairingBody(Pairing invite) async =>
    {...fixtureProof, 'code': invite.key};

String get fixtureDeviceId => sha256.convert([1, 2, 3]).toString();

Json fixtureAccessPolicy({String channel = 'lan', String permission = 'readWrite'}) =>
    {'channel': channel, 'permission': permission, 'deviceId': fixtureDeviceId};

Pairing access(String pin, String host) =>
    Pairing(Uri.parse('https://$host:47831'), pin, credential);
String invite(String pin, String host) => jsonEncode({
  'v': 1,
  'url': 'https://$host:47831',
  'pin': pin,
  'code': invitation,
});

Json session({String? id, String? family}) => {
  'id': 'same-thread',
  'source': 'opencode',
  'project': 'Shadow',
  'projectId': 'same-project',
  'tool': {'id': 'opencode', 'name': 'OpenCode'},
  'title': 'Saved conversation',
  'status': 'completed',
  if (id != null) 'modelId': id,
  if (family != null) 'modelFamily': family,
};

class FakeHost {
  FakeHost(this.name);
  final String name;
  bool offline = false, revoked = false, accessDenied = false;
  String token = credential;
  int removals = 0;
  IrohPeer? iroh;

  List<Json> get sessions => [session(id: 'glm-model', family: 'glm')];

  Json get device => {
    'name': name,
    'accessPolicy': fixtureAccessPolicy(),
    'projects': [
      {'id': 'same-project', 'name': 'Shadow', 'parent': 'Ordo'},
    ],
    'tools': [
      {'id': 'opencode', 'name': 'OpenCode', 'defaultModelFamily': 'glm'},
    ],
    if (iroh != null) 'iroh': iroh!.toJson(),
  };
}

class FakeApi extends MonitorApi {
  FakeApi(super.pairing, this.host);
  final FakeHost host;

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    if (host.offline) throw const SocketException('offline');
    if (path == '/v2/pair') {
      host.revoked = false;
      return {
        'token': host.token,
        'device': {...host.device, 'accessPolicy': fixtureAccessPolicy(
          permission: host.accessDenied ? 'none' : 'readWrite',
        )},
      };
    }
    if (host.revoked) throw const ApiError(401, 'unauthorized');
    if (host.accessDenied) throw const ApiError(403, 'access_revoked');
    if (path == '/v2/device/unbind') {
      host.revoked = true;
      host.removals++;
      return {'revoked': true};
    }
    if (path == '/v2/sessions') {
      return {'device': host.device, 'sessions': host.sessions};
    }
    if (path.endsWith('/same-thread')) {
      return {
        'epoch': host.name,
        'revision': 1,
        'reset': true,
        'hasEarlier': false,
        'turns': [
          {
            'id': 'latest-turn',
            'order': 0,
            'status': 'completed',
            'modelId': 'qwen-early',
            'modelFamily': 'qwen',
            'messages': [
              {
                'id': 'answer',
                'phase': 'final',
                'role': 'assistant',
                'text': 'Reply from ${host.name}',
              },
            ],
          },
        ],
      };
    }
    throw const ApiError(404, null);
  }
}

const _prompt = '  请对比两张图 🍀  ';
const _serverTurn = 'server-turn';
const _queuedSubmission = 'native-queued-id';
const _storage = FlutterSecureStorage(aOptions: AndroidOptions(sharedPreferencesName: 'clovertap_session_demo'));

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
  int revision = 1;
  bool showReply = false;
  bool repeatEcho = false;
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
        'revision': revision,
        'reset': true,
        'hasEarlier': false,
        'turns': [
          for (var i = 0; i < olderTurns; i++)
            {
              'id': 'previous-$i',
              'order': i,
              'status': 'completed',
              'messages': [
                {'id': 'previous-$i-answer', 'role': 'assistant', 'text': '更早的回答 $i'},
              ],
            },
          {
            'id': 'old-turn',
            'order': olderTurns,
            'status': 'completed',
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
                {'id': 'request', 'role': 'user', 'text': requests.first.text,
                  'clientUserMessageId': _clientId(requests.first.id)},
                if (repeatEcho)
                  {'id': 'duplicate', 'role': 'user', 'text': requests.first.text,
                    'clientUserMessageId': _clientId(requests.first.id)},
                if (showReply)
                  {'id': 'response', 'phase': 'final', 'role': 'assistant',
                    'text': 'The preview report is ready. I reviewed the layout, checked the data, and left the original records unchanged.'}
                else
                  {'id': 'progress', 'phase': 'commentary', 'role': 'assistant',
                    'text': 'Checking the report layout and validation results…'},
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
  final hex = digest(jsonEncode([fixtureDeviceId, 'same-project', 'same-thread', id]));
  final variant = ((int.parse(hex[16], radix: 16) & 3) | 8).toRadixString(16);
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-8${hex.substring(13, 16)}-'
      '$variant${hex.substring(17, 20)}-${hex.substring(20, 32)}';
}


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
    fixture.requests.add((id: requestId, text: text));
    fixture.queueChecks.add(checkQueue);
    fixture.taskModes.add(taskMode);
    fixture.interactionModes.add(interactionMode);
    final receive = fixture.receive;
    return receive == null ? _accepted(requestId) : await receive(requestId);
  }
}


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _storage.deleteAll();
  final host = _Host()
    ..olderTurns = 24
    ..capabilities = {'history': true, 'followup': true, 'codexTaskFollowup': true,
      'codexInteractive': true, 'codexAutomaticFollowup': true};
  final book = DeviceBook(
    pairingBody: fixturePairingBody,
    storage: _storage,
    buildApi: (pair) => _Api(pair, host),
    cache: SessionCache(directory: () async => throw StateError('Synthetic in-memory history')),
  )..foreground(false);
  await book.restore();
  final monitor = await book.pair(invite(a, '192.0.2.12'));
  await monitor.sync();
  final current = monitor.sessions.single;
  monitor.select(current);
  monitor.foreground(true);
  int stage = 0;
  bool lost = false;
  host.receive = (id) async {
    final check = host.queueChecks.last;
    print('CLOVER_QA request=$id check=$check route=${host.path} auto=${host.interactionModes.last}');
    if (lost && !check) {
      host.offline = true;
      throw const SocketException('Synthetic lost receipt');
    }
    if (!check) {
      await Future<void>.delayed(const Duration(seconds: 5));
      return _queued(id);
    }
    if (lost || stage > 0) return {..._accepted(id), 'clientUserMessageId': _clientId(id)};
    return _queued(id);
  };
  var locale = const Locale('en');
  var theme = CloverTheme.minimal;
  runApp(StatefulBuilder(builder: (context, refresh) {
    MobileCopy.activeLocale = locale;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('zh', 'CN'), Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: cloverThemeData(theme),
      home: Stack(children: [
        SessionDetail(book: book, monitor: monitor, session: current),
        Positioned(top: 62, left: 14, right: 14, child: SafeArea(
          bottom: false,
          child: Align(alignment: Alignment.topRight, child: Material(
            color: Colors.transparent,
            child: PopupMenuButton<String>(
              icon: const Icon(Icons.science_outlined, size: 18),
              onSelected: (action) async {
                switch (action) {
                  case 'EN': locale = const Locale('en');
                  case '中文': locale = const Locale('zh', 'CN');
                  case '日本語': locale = const Locale('ja');
                  case 'Theme': theme = theme == CloverTheme.moe ? CloverTheme.minimal : CloverTheme.moe;
                  case 'Accept receipt': stage = 1;
                  case 'Running / approval':
                    host.echo = true;
                    host.status = 'running';
                    host.pendingInteractions.add({
                      'id': 'fixture-approval', 'kind': 'command', 'blocking': true,
                      'command': 'echo synthetic-preview', 'choices': ['decline'],
                    });
                  case 'Complete':
                    host.pendingInteractions.clear();
                    host.status = 'completed';
                    host.repeatEcho = true;
                    host.showReply = true;
                  case 'Fail':
                    host.pendingInteractions.clear();
                    host.status = 'failed';
                    host.followupIssue = 'execution_failed';
                  case 'Lose next receipt': lost = true;
                  case 'Reconnect': host.offline = false;
                }
                host.revision++;
                await monitor.sync(immediate: true);
                refresh(() {});
              },
              itemBuilder: (_) => [
                for (final action in ['EN', '中文', '日本語', 'Theme', 'Accept receipt',
                  'Running / approval', 'Complete', 'Fail', 'Lose next receipt', 'Reconnect'])
                  PopupMenuItem(value: action, child: Text(action)),
              ],
            ),
          )),
        )),
      ]),
    );
  }));
}
