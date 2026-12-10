import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/iroh.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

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
  Json? turnFixture;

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
      expect(authorized, false);
      expect(body, fixtureProof);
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
      if (host.turnFixture case final fixture?) return fixture;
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

class _RetryPairApi extends FakeApi {
  _RetryPairApi(super.pairing, super.host, this.attempts);

  final List<Json> attempts;

  @override
  Future<(Json, DeviceChannel)> redeemInvitation(Json body) async {
    attempts.add(body);
    if (attempts.length == 1) throw const SocketException('lost pairing receipt');
    return ({
      'token': credential,
      'device': {...host.device, 'accessPolicy': fixtureAccessPolicy(
        channel: 'remote', permission: 'read',
      )},
    }, DeviceChannel.remote);
  }
}

void main() {
  test(
    'an existing binding learns remote access from authenticated sync',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final host = FakeHost('CloverTap test host');
      final book = DeviceBook(pairingBody: fixturePairingBody,
        storage: storage,
        buildApi: (pair) => FakeApi(pair, host),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(invite(a, '192.168.240.17'));
      await monitor.sync();
      expect(monitor.canTestRemote, isFalse);

      final peer = IrohPeer('d' * 64, Uri.parse('https://relay.example/'));
      host.iroh = peer;
      await monitor.sync();
      await book.setTheme(CloverTheme.minimal);
      expect(monitor.pairing?.iroh, peer);
      expect(monitor.canTestRemote, isTrue);
      final restored = DeviceBook(pairingBody: fixturePairingBody,
        storage: storage,
        buildApi: (pair) => FakeApi(pair, host),
      )..foreground(false);
      addTearDown(restored.dispose);
      await restored.restore();
      final pairing = restored.devices.single.pairing;
      expect(pairing?.pin, a);
      expect(pairing?.key, credential);
      expect(pairing?.base, Uri.parse('https://192.168.240.17:47831'));
      expect(pairing?.iroh, peer);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'migrates the old credential once, deduplicates USB and Wi-Fi and isolates two hosts',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceBook.legacyKey: access(a, '192.168.240.17').save(),
        DeviceBook.legacyNameKey: jsonEncode({'pin': a, 'name': '机房电脑'}),
      });
      final first = FakeHost('机房电脑');
      final second = FakeHost('笔记本');
      MonitorApi build(Pairing pair) =>
          FakeApi(pair, pair.pin == a ? first : second);
      final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: build)..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      expect(book.theme, CloverTheme.moe);
      final original = book.device(a)!;
      expect(original.deviceName, '机房电脑');
      expect(original.pairing?.key, credential);
      expect(await book.pair(invite(a, '127.0.0.1')), same(original));
      expect(original.pairing!.base!.host, '127.0.0.1');
      final other = await book.pair(invite(b, '192.168.31.162'));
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

      final restored = DeviceBook(pairingBody: fixturePairingBody, buildApi: build)..foreground(false);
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
      final empty = DeviceBook(pairingBody: fixturePairingBody, buildApi: build)..foreground(false);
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
      final book = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host))
        ..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(invite(a, '192.168.240.17'));
      host.revoked = true;
      await monitor.sync();
      expect(monitor.connection, Connection.bindingExpired);
      await book.setTheme(CloverTheme.minimal);
      final restored = DeviceBook(pairingBody: fixturePairingBody, buildApi: (pair) => FakeApi(pair, host))
        ..foreground(false);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.device(a)!.connection, Connection.bindingExpired);
      await book.pair(invite(a, '127.0.0.1'));
      await monitor.sync();
      expect(book.devices.single, same(monitor));
      expect(monitor.connection, Connection.online);
    },
  );

  test('retrying the same scanned invitation reuses the original signed request', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final attempts = <Json>[];
    var signatures = 0;
    final host = FakeHost('Test desktop');
    final book = DeviceBook(
      pairingBody: (invite) async {
        signatures++;
        return fixturePairingBody(invite);
      },
      buildApi: (pair) => _RetryPairApi(pair, host, attempts),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final qr = jsonEncode({
      'v': 2, 'pin': a, 'code': invitation, 'lanUrls': [],
      'iroh': IrohPeer(b, Uri.parse('https://relay.example/')).toJson(),
    });
    await expectLater(book.pair(qr), throwsA(isA<SocketException>()));
    final monitor = await book.pair(qr);
    expect(book.devices, [monitor]);
    expect(attempts, hasLength(2));
    expect(attempts.first, same(attempts.last));
    expect(signatures, 1);
  });

  test('a failed phone signature never sends a pairing request', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final book = DeviceBook(
      pairingBody: (_) async => throw const PairingIdentityUnavailable(),
      buildApi: (pair) => FakeApi(pair, FakeHost('Unused fixture')),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    await expectLater(book.pair(invite(a, '192.168.240.17')),
        throwsA(isA<PairingIdentityUnavailable>()));
    expect(book.devices, isEmpty);
  });

  test('revoked permission keeps the same phone binding and recovers when enabled', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final host = FakeHost('Test desktop');
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pair) => FakeApi(pair, host),
    )..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final qr = invite(a, '192.168.240.17');
    final monitor = await book.pair(qr);
    await monitor.sync();
    expect(monitor.sessions, isNotEmpty);

    host.accessDenied = true;
    await monitor.sync();
    expect(monitor.connection, Connection.revoked);
    expect(monitor.invalid, isFalse);
    expect(monitor.permissionLabel, '无权限');
    expect(monitor.sessions, isEmpty);
    expect(await book.pair(qr), same(monitor));
    expect(monitor.accessRevoked, isTrue);

    host.accessDenied = false;
    await monitor.sync();
    expect(monitor.online, isTrue);
    expect(monitor.sessions, isNotEmpty);
    expect(book.devices, hasLength(1));
  });

  test(
    'selection, per-reply actual models, and unknowns survive cached history',
    () {
      Json reply(String id, [Json fields = const {}]) => {
        'id': id, 'role': 'assistant', 'text': 'Synthetic reply',
        ...fields,
      };
      final history = History()..apply({
        'epoch': 'fixture',
        'revision': 1,
        'reset': true,
        'turns': [
          {
            'id': 'initial',
            'order': 1,
            'modelId': 'claude-previous',
            'modelSource': 'selected',
            'actualModelId': 'claude-previous',
            'messages': [
              reply('proven', {'modelId': 'claude-previous', 'modelSource': 'reported'}),
              reply('unattributed'),
            ],
          },
          {
            'id': 'unresolved',
            'order': 2,
            'modelId': 'vendor/auto',
            'modelSource': 'selected',
            'messages': [reply('sentinel', {'modelId': 'Auto', 'modelSource': 'reported'})],
          },
          {
            'id': 'resolved',
            'order': 3,
            'modelId': 'Auto',
            'modelSource': 'selected',
            'actualModelId': 'gemini-reply',
            'actualModelFamily': 'gemini',
            'messages': [reply('actual', {'actualModelId': 'gemini-reply', 'actualModelFamily': 'gemini'})],
          },
          {
            'id': 'unknown',
            'order': 4,
            'messages': [],
          },
        ],
      }, historyPage: false);
      final restored = History()..apply(history.snapshot(), historyPage: false);
      final turns = restored.turns;
      expect(turns[0].model.actualReply?.id, 'claude-previous');
      expect(turns[0].messages[0].replyModel?.id, 'claude-previous');
      expect(turns[0].messages[1].replyModel, isNull);
      expect(turns[1].model.label, 'Auto');
      expect(turns[1].model.visual.id, isNull);
      expect(turns[1].messages.single.replyModel, isNull);
      expect(turns[2].model.visual.family, 'gemini');
      expect(turns[2].messages.single.replyModel?.id, 'gemini-reply');
      expect(turns.last.model.reported, false);

      final recent = Session.from({
        ...session(id: 'Auto'),
        'modelSource': 'selected',
        'actualModelId': 'gemini-reply',
      });
      final cachedSession = Session.from(recent.toJson());
      expect(cachedSession.model.filterKey, 'auto');
      expect(cachedSession.model.actualReply?.id, 'gemini-reply');
      expect(Session.from(session()).model.reported, false);
    },
  );
}
