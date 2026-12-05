import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/iroh.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const a = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const b = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const credential = 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';
const invitation = 'yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy';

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
  bool offline = false, revoked = false;
  int removals = 0;
  IrohPeer? iroh;

  List<Json> get sessions => [session(id: 'glm-model', family: 'glm')];

  Json get device => {
    'name': name,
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
      expect(authorized, false);
      expect(body?['code'], invitation);
      host.revoked = false;
      return {'token': credential, 'device': host.device};
    }
    if (host.revoked) throw const ApiError(401, null);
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

void main() {
  test(
    'an existing binding learns remote access from authenticated sync',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final host = FakeHost('CloverTap test host');
      final book = DeviceBook(
        storage: storage,
        buildApi: (pair) => FakeApi(pair, host),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(invite(a, '192.0.2.10'));
      await monitor.sync();
      expect(monitor.canTestRemote, isFalse);

      final peer = IrohPeer('d' * 64, Uri.parse('https://relay.example/'));
      host.iroh = peer;
      await monitor.sync();
      await book.setTheme(CloverTheme.minimal);
      expect(monitor.pairing?.iroh, peer);
      expect(monitor.canTestRemote, isTrue);
      final restored = DeviceBook(
        storage: storage,
        buildApi: (pair) => FakeApi(pair, host),
      )..foreground(false);
      addTearDown(restored.dispose);
      await restored.restore();
      final pairing = restored.devices.single.pairing;
      expect(pairing?.pin, a);
      expect(pairing?.key, credential);
      expect(pairing?.base, Uri.parse('https://192.0.2.10:47831'));
      expect(pairing?.iroh, peer);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'migrates the old credential once, deduplicates USB and Wi-Fi and isolates two hosts',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceBook.legacyKey: access(a, '192.0.2.10').save(),
        DeviceBook.legacyNameKey: jsonEncode({'pin': a, 'name': '机房电脑'}),
      });
      final first = FakeHost('机房电脑');
      final second = FakeHost('笔记本');
      MonitorApi build(Pairing pair) =>
          FakeApi(pair, pair.pin == a ? first : second);
      final book = DeviceBook(buildApi: build)..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      expect(book.theme, CloverTheme.moe);
      final original = book.device(a)!;
      expect(original.deviceName, '机房电脑');
      expect(original.pairing?.key, credential);
      expect(await book.pair(invite(a, '127.0.0.1')), same(original));
      expect(original.pairing!.base.host, '127.0.0.1');
      final other = await book.pair(invite(b, '192.0.2.11'));
      await original.sync();
      await other.sync();
      final firstSession = original.sessions.single;
      final secondSession = other.sessions.single;
      expect(firstSession.key, isNot(secondSession.key));
      await book.setTheme(CloverTheme.minimal);
      first.offline = true;
      await original.sync();
      await other.sync();
      expect(original.connection, Connection.offline);
      expect(other.connection, Connection.online);
      await book.setTheme(CloverTheme.minimal);

      final restored = DeviceBook(buildApi: build)..foreground(false);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.theme, CloverTheme.minimal);
      expect(restored.device(a)!.tools.single.id, 'opencode');
      expect(restored.device(a)!.lastSync, isNotNull);
      expect(restored.device(a)!.connection, Connection.connecting);
      expect(restored.device(a)!.lastConfirmedConnection, Connection.offline);
      expect(restored.device(b)!.connection, Connection.connecting);
      expect(restored.device(b)!.lastConfirmedConnection, Connection.online);
      await restored.remove(a, localOnly: true);
      expect(first.removals, 0);
      expect(restored.device(b)?.pairing?.key, credential);
      await restored.remove(b, localOnly: false);
      expect(second.removals, 1);
      final empty = DeviceBook(buildApi: build)..foreground(false);
      addTearDown(empty.dispose);
      await empty.restore();
      expect(empty.devices, isEmpty);
    },
  );

  test(
    'revoked authorization is restored and re-pairing keeps one device',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final host = FakeHost('工作电脑');
      final book = DeviceBook(buildApi: (pair) => FakeApi(pair, host))
        ..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(invite(a, '192.0.2.10'));
      host.revoked = true;
      await monitor.sync();
      expect(monitor.connection, Connection.revoked);
      await book.setTheme(CloverTheme.minimal);
      final restored = DeviceBook(buildApi: (pair) => FakeApi(pair, host))
        ..foreground(false);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.device(a)!.connection, Connection.revoked);
      await book.pair(invite(a, '127.0.0.1'));
      await monitor.sync();
      expect(book.devices.single, same(monitor));
      expect(monitor.connection, Connection.online);
    },
  );

  test(
    'actual turn, summary, default and unreported model states stay distinct',
    () {
      const tool = AgentTool('opencode', 'OpenCode', defaultModelFamily: 'glm');
      final recent = Session.from(session(id: 'qwen-latest', family: 'qwen'));
      final earlier = Turn.from({
        'id': 'old',
        'order': 1,
        'messages': [],
        'modelId': 'unlisted/model',
      });
      final noTurnModel = Turn.from({
        'id': 'blank',
        'order': 2,
        'messages': [],
      });
      expect(earlier.modelFor(recent, tool).label, 'unlisted/model');
      expect(earlier.modelFor(recent, tool).family, isNull);
      expect(earlier.modelFor(recent, tool).origin, ModelOrigin.turn);
      expect(noTurnModel.modelFor(recent, tool).label, 'qwen-latest');
      final oldServer = Session.from(session());
      expect(oldServer.modelFor(tool).sourceLabel, '工具默认');
      expect(
        oldServer.modelFor(const AgentTool('opencode', 'OpenCode')).label,
        '模型未报告',
      );
    },
  );
}
