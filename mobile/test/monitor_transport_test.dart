import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/iroh.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart' show FakeHost, credential, invitation, session, fixturePairingBody, fixtureProof, fixtureAccessPolicy;
import 'fixtures/desktop_iroh.dart';

final _peer = IrohPeer('a' * 64, Uri.parse('https://relay.example/'));
late Directory _tlsDirectory;
late String _cert;
late String _testKey;
late String _fingerprint;

Future<void> _createTlsFixture() async {
  _tlsDirectory = await Directory.systemTemp.createTemp('clovertap-test-tls-');
  _cert = '${_tlsDirectory.path}/cert.pem';
  _testKey = '${_tlsDirectory.path}/key.pem';
  final openssl = Platform.environment['CLOVERTAP_OPENSSL'] ?? 'openssl';
  try {
    final result = await Process.run(openssl, [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
      '-subj', '/CN=CloverTap test', '-keyout', _testKey, '-out', _cert,
    ]);
    if (result.exitCode != 0) {
      throw StateError('Could not generate CloverTap test TLS certificate: ${result.stderr}');
    }
    final pem = await File(_cert).readAsLines();
    final der = base64Decode(pem.where((line) => !line.startsWith('---')).join());
    _fingerprint = sha256.convert(der).toString();
  } catch (_) {
    await _tlsDirectory.delete(recursive: true);
    rethrow;
  }
}

Uri _loopback(int port) => Uri(scheme: 'https', host: '127.0.0.1', port: port);

class _HttpsFixture {
  _HttpsFixture(this.server);

  static Future<_HttpsFixture> listen({
    int port = 0,
    InternetAddress? address,
    Future<void> Function(HttpRequest, String)? respond,
  }) async {
    final server = await HttpServer.bindSecure(
      address ?? InternetAddress.loopbackIPv4,
      port,
      SecurityContext()
        ..useCertificateChain(_cert)
        ..usePrivateKey(_testKey),
    );
    final fixture = _HttpsFixture(server);
    server.listen((request) async {
      fixture.requests.add((
        request.uri,
        request.headers.value('authorization'),
      ));
      final body = await utf8.decoder.bind(request).join();
      fixture.bodies.add(body);
      if (respond != null) return respond(request, body);
      if (request.uri.path == '/denied') request.response.statusCode = 401;
      request.response.write(jsonEncode({'port': server.port}));
      await request.response.close();
    });
    return fixture;
  }

  final HttpServer server;
  final requests = <(Uri, String?)>[];
  final bodies = <String>[];
  bool _closed = false;
  int get port => server.port;
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await server.close(force: true);
  }
}

Map<String, Object> _remoteQr(int localPort, {String? pin}) => {
      'v': 1,
      'url': '${_loopback(localPort)}',
      'pin': pin ?? _fingerprint,
      'code': invitation,
      'pairVia': 'iroh',
      'iroh': _peer.toJson(),
    };

class _TunnelFixture implements IrohTransport {
  _TunnelFixture(this.outputPort);

  final int outputPort;
  final peers = <IrohPeer>[];
  final relayOnlyRequests = <bool>[];
  final closed = <int>[];
  IrohPath current = IrohPath.unknown;
  Completer<int>? opening;

  @override
  Future<int> open(IrohPeer peer, {required bool relayOnly}) async {
    peers.add(peer);
    relayOnlyRequests.add(relayOnly);
    final pending = opening;
    return pending == null ? outputPort : await pending.future;
  }

  @override
  IrohPath path(int port) => current;

  @override
  void close(int port) => closed.add(port);
}

class _ListFixture extends MonitorApi {
  _ListFixture(super.pairing);
  final pending = <Completer<Json>>[];

  @override
  Future<Json> fetch(String path,
      {Map<String, String>? query, Json? body, bool authorized = true}) {
    expect(path, '/v2/device');
    final answer = Completer<Json>();
    pending.add(answer);
    return answer.future;
  }
}

Json _writeMetadata({String channel = 'lan', String permission = 'readWrite'}) => {
  'device': {
    'accessPolicy': fixtureAccessPolicy(channel: channel, permission: permission),
    'tools': [
      {'id': 'codex', 'capabilities': {'followup': true, 'codexInteractive': true}},
    ],
  },
};

void main() {
  setUpAll(_createTlsFixture);
  tearDownAll(() async {
    if (await _tlsDirectory.exists()) {
      await _tlsDirectory.delete(recursive: true);
    }
  });
  test('local follow-ups negotiate the queue and use a read-only status header', () async {
    const path = '/v2/sessions/codex/project/thread';
    const id = '0de8088d-1c89-4adf-a6c6-7dfd442b0726';
    const prompt = '  Please follow up. 🍀  ';
    final server = await _HttpsFixture.listen(respond: (request, body) async {
      if (request.method == 'GET') {
        expect(request.uri.path, '/v2/device');
        request.response.write(jsonEncode(_writeMetadata()));
        await request.response.close();
        return;
      }
      expect(request.method, 'POST');
      final payload = jsonDecode(body);
        expect(request.uri.path, '$path/followups');
        expect(request.headers.value('X-CloverTap-Followup-Queue'), '1');
        final checkQueue =
            request.headers.value('X-CloverTap-Followup-Queue-Status');
        expect(checkQueue, anyOf(isNull, '1'));
        expect(payload, {
          'requestId': id,
          'text': prompt,
          if (checkQueue != null) 'checkOnly': true,
        });
        request.response.statusCode = 202;
        request.response.write(jsonEncode(checkQueue == null
            ? {'status': 'queued', 'requestId': id, 'queuedSubmissionId': 'queued-id'}
            : {'status': 'accepted', 'requestId': id, 'turnId': 'app-server-id'}));
      await request.response.close();
    });
    addTearDown(server.close);
    final api = MonitorApi(Pairing(_loopback(server.port), _fingerprint, credential));
    addTearDown(api.close);
    await api.fetch('/v2/device');
    expect((await api.sendFollowup(path, id, prompt))['queuedSubmissionId'],
        'queued-id');
    expect((await api.sendFollowup(path, id, prompt, checkQueue: true))['turnId'],
        'app-server-id');
    expect(api.access, AccessPath.lan);
    expect(server.requests.map((entry) => entry.$2), List.filled(5, 'Bearer $credential'));
  });

  test('verified remote follow-ups and status stay on the pinned route', () async {
    const path = '/v2/sessions/codex/project/thread';
    const id = '0de8088d-1c89-4adf-a6c6-7dfd442b0726';
    final server = await _HttpsFixture.listen(respond: (request, body) async {
      expect(request.headers.value('authorization'), 'Bearer $credential');
      if (request.method == 'POST') {
        expect(request.uri.path, '$path/followups');
        expect(jsonDecode(body), {
          'requestId': id,
          'text': 'hello',
          if (request.headers.value('X-CloverTap-Followup-Queue-Status') == '1')
            'checkOnly': true,
        });
        request.response.statusCode = 202;
      }
      request.response.write(jsonEncode(request.uri.path == '/v2/device'
          ? _writeMetadata(channel: 'remote') : {'requestId': id}));
      await request.response.close();
    });
    addTearDown(server.close);
    final api = MonitorApi(
      Pairing(_loopback(server.port), _fingerprint, credential, iroh: _peer),
      transport: _TunnelFixture(server.port)..current = IrohPath.relay,
    )..testRemote(RemoteTest.relayOnly);
    addTearDown(api.close);
    await expectLater(api.sendFollowup(path, id, 'hello'), throwsA(isA<ApiError>()));
    final response = await api.fetch('/v2/sessions');
    expect(api.followupRouteFor(response), same(api.followupRoute));
    expect(api.access, AccessPath.remoteRelay);
    await expectLater(api.fetch('/v2/device/revoke', body: {}), throwsA(isA<ApiError>()));
    await expectLater(
      api.sendFollowup('/v2/sessions/opencode/project/thread', id, 'hello'),
      throwsA(isA<ApiError>()),
    );
    await expectLater(
      api.sendFollowup('/v2/sessions/codex/../thread', id, 'hello'),
      throwsA(isA<ApiError>()),
    );
    await api.sendFollowup(path, id, 'hello');
    await api.sendFollowup(path, id, 'hello', checkQueue: true);
    expect(server.requests.map((item) => item.$1.path),
        ['/v2/sessions', '/v2/device', '$path/followups', '/v2/device', '$path/followups']);
    api.networkChanged();
    expect(api.followupRouteFor(response), isNot(same(api.followupRoute)));
    await expectLater(api.sendFollowup(path, id, 'hello'), throwsA(isA<ApiError>()));
  });

  test('a fresh read-only policy blocks new tasks and approvals but allows receipts', () async {
    const path = '/v2/sessions/codex/project/thread';
    const id = '0de8088d-1c89-4adf-a6c6-7dfd442b0726';
    var permission = 'readWrite';
    final server = await _HttpsFixture.listen(respond: (request, body) async {
      if (request.method == 'POST') {
        expect(request.uri.path, '$path/followups');
        expect(jsonDecode(body), {'requestId': id, 'text': 'hello', 'checkOnly': true});
        request.response.statusCode = 202;
        request.response.write(jsonEncode({'requestId': id, 'status': 'accepted'}));
      } else {
        request.response.write(jsonEncode(_writeMetadata(permission: permission)));
      }
      await request.response.close();
    });
    addTearDown(server.close);
    final api = MonitorApi(Pairing(_loopback(server.port), _fingerprint, credential));
    addTearDown(api.close);
    final old = await api.fetch('/v2/device');
    expect((old['device'] as Json)['accessPolicy']['permission'], 'readWrite');
    permission = 'read';
    final denied = throwsA(isA<ApiError>().having(
        (error) => error.code, 'code', 'followup_not_authorized'));
    await expectLater(api.sendFollowup(path, id, 'hello'), denied);
    await expectLater(api.answerCodexInteraction(path, {'id': id, 'decision': 'accept'}), denied);
    expect(await api.sendFollowup(path, id, 'hello', checkQueue: true),
        {'requestId': id, 'status': 'accepted'});
    expect(server.requests.map((entry) => entry.$1.path), [
      '/v2/device', '/v2/device', '/v2/device', '/v2/device', '$path/followups',
    ]);
  });

  test('a rejected status response retains its original follow-up ID', () async {
    const path = '/v2/sessions/codex/project/thread';
    const id = '0de8088d-1c89-4adf-a6c6-7dfd442b0726';
    final server = await _HttpsFixture.listen(respond: (request, body) async {
      if (request.method == 'POST') {
        expect(jsonDecode(body)['requestId'], id);
        request.response.statusCode = 503;
        request.response.write(jsonEncode({
          'error': 'remote_provider_unavailable',
          'requestId': id,
        }));
      } else {
        request.response.write(jsonEncode(_writeMetadata(channel: 'remote', permission: 'read')));
      }
      await request.response.close();
    });
    addTearDown(server.close);
    final api = MonitorApi(
      Pairing(_loopback(server.port), _fingerprint, credential, iroh: _peer),
      transport: _TunnelFixture(server.port)..current = IrohPath.relay,
    )..testRemote(RemoteTest.relayOnly);
    addTearDown(api.close);
    await api.fetch('/v2/sessions');
    await expectLater(
      api.sendFollowup(path, id, 'hello', checkQueue: true),
      throwsA(isA<ApiError>()
          .having((error) => error.code, 'code', 'remote_provider_unavailable')
          .having((error) => error.requestId, 'requestId', id)),
    );
  });

  test('scanned custom relay round-trips and malformed origins are rejected', () {
    final hint = {
      'endpointId': _peer.endpointId,
      'relayUrl': 'https://relay.example:443/',
      'customRelay': true,
    };
    final code = _remoteQr(12345)..['iroh'] = hint;
    final peer = Pairing.parse(jsonEncode(code), saved: false).iroh!;
    expect(peer.customRelay, isTrue);
    expect(IrohPeer.from(peer.toJson()), peer);
    for (final url in [
      null,
      'http://relay.example/',
      'https://user@relay.example/',
      'https://@relay.example/',
      'https://relay.example/path',
      'https://relay.example/?q=1',
      'https://relay.example/#fragment',
      'https://127.0.0.1/',
    ]) {
      code['iroh'] = {...hint, 'relayUrl': url};
      expect(() => Pairing.parse(jsonEncode(code), saved: false),
          throwsA(isA<MissingRemoteIdentity>()));
    }
  });

  test('an around request superseded after HTTP 200 headers can retry the exact turn', () async {
    final headerSent=Completer<void>(), finishOld=Completer<void>();
    final seen=<String?>[];
    final server=await _HttpsFixture.listen(respond:(r,_) async {
      seen.add(r.uri.queryParameters['around']);
      r.response.bufferOutput=false;
      r.response.write('{"turns":');
      try {
        await r.response.flush();
        if(!headerSent.isCompleted) {
          headerSent.complete();
          await finishOld.future;
        }
        r.response.write('[{"id":"target-signal-21"}]}');
        await r.response.close();
      } on IOException { /* Previous network retired this response. */ }
    });
    addTearDown(server.close);
    final api=MonitorApi(Pairing(_loopback(server.port),_fingerprint,credential));
    addTearDown(api.close);
    Future<Json> read()=>api.fetch('/v2/sessions/codex/p/s',query:{'around':'target-signal-21'});
    final old=expectLater(read(),throwsA(predicate<Object>(retryableTurnRead)));
    await headerSent.future;
    api.networkChanged();
    finishOld.complete();
    await old;
    expect((await read())['turns'].single['id'],'target-signal-21');
    expect(seen,['target-signal-21','target-signal-21']);
  });
  final dll = Platform.environment['CLOVERTAP_TEST_IROH_DLL'];
  final executable = Platform.environment['CLOVERTAP_TEST_IROH_EXE'];
  test(
      'real Iroh relay survives background reads and reconnects after network replacement',
      () async {
    final server = await _HttpsFixture.listen(respond: (request, _) async {
      request.response.write(jsonEncode({'sessions': []}));
      await request.response.close();
    });
    addTearDown(server.close);
    final state = await Directory.systemTemp.createTemp('clov-resume-iroh-');
    addTearDown(() => state.delete(recursive: true));
    final proc = await Process.start(executable!,
        ['serve', '--state-dir', state.path, '--port', '${server.port}']);
    unawaited(proc.stderr.drain<void>());
    addTearDown(() async {
      proc.kill();
      await proc.exitCode;
    });
    final line = await proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .map((v) => jsonDecode(v) as Json)
        .firstWhere((v) => v['type'] == 'ready' && v['relayUrl'] != null)
        .timeout(const Duration(seconds: 30));
    final pair = Pairing(_loopback(server.port), _fingerprint, credential,
        iroh: IrohPeer.from(line)!);
    final api = MonitorApi(pair, transport: DesktopIroh(dll!))
      ..testRemote(RemoteTest.relayOnly);
    final monitor = Monitor(buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    Future<void> verified() async {
      await api.fetch('/probe');
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (api.access != AccessPath.remoteRelay &&
          DateTime.now().isBefore(deadline)) {
        api.refreshPath();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(api.access, AccessPath.remoteRelay);
    }

    await verified();
    monitor.foreground(true);
    monitor.foreground(false);
    await verified();
    monitor.foreground(true);
    await verified();
    monitor.networkChanged();
    await verified();
    expect(server.requests.every((r) => r.$2 == 'Bearer $credential'), isTrue);
  },
      skip: !Platform.isWindows || dll == null || executable == null,
      timeout: const Timeout(Duration(minutes: 2)));
  test(
      'rapid returns share the device probe, while a new network rejects its stale response',
      () async {
    final pair = Pairing(_loopback(12345), _fingerprint, credential);
    final api = _ListFixture(pair);
    final monitor = Monitor(buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    monitor.foreground(true);
    monitor.foreground(false);
    monitor.foreground(true);
    expect(api.pending, hasLength(1));
    monitor.networkChanged();
    expect(api.pending, hasLength(2));
    api.pending.last.complete({
      'device': {'name': 'Current device'},
    });
    await Future<void>.delayed(Duration.zero);
    expect(monitor.connection, Connection.online);
    api.pending[0].completeError(const ApiError(401, null));
    await Future<void>.delayed(Duration.zero);
    expect(monitor.connection, Connection.online);
    expect(monitor.deviceName, 'Current device');
    expect(monitor.sessions, isEmpty);
    monitor.networkChanged();
    api.pending.last.completeError(const ApiError(401, null));
    await Future<void>.delayed(Duration.zero);
    expect(monitor.connection, Connection.bindingExpired);
    monitor.foreground(false);
    monitor.foreground(true);
    expect(monitor.connection, Connection.bindingExpired);
  });

  test(
      'resume retains the LAN card and renews a suspended device probe',
      () async {
    final addresses =
        await NetworkInterface.list(type: InternetAddressType.IPv4);
    final address = addresses.expand((i) => i.addresses).firstOrNull ??
        InternetAddress.loopbackIPv4;
    final started = Completer<void>(),
        releaseOld = Completer<void>(),
        refreshed = Completer<void>();
    var requests = 0;
    final server = await _HttpsFixture.listen(
        address: address,
        respond: (request, _) async {
          if (++requests == 2) {
            started.complete();
            await releaseOld.future;
          }
          try {
            request.response.write(jsonEncode(request.uri.path == '/v2/device'
                ? {'device': {'name': 'LAN PC'}}
                : {'sessions': []}));
            await request.response.close();
          } on IOException {
            // The old request may close during test teardown.
          }
        });
    addTearDown(server.close);
    addTearDown(() {
      if (!releaseOld.isCompleted) releaseOld.complete();
    });
    final monitor = Monitor()
      ..attach(Pairing(
          Uri(scheme: 'https', host: address.address, port: server.port),
          _fingerprint,
          credential));
    addTearDown(monitor.dispose);
    await monitor.sync();
    final firstOnline = monitor.lastOnline;
    monitor.addListener(() {
      if (monitor.lastOnline != firstOnline && !refreshed.isCompleted)
        refreshed.complete();
    });
    monitor.foreground(true);
    await started.future.timeout(const Duration(seconds: 3));
    monitor.foreground(false);
    monitor.foreground(true);
    expect(monitor.confirming, isTrue);
    expect(monitor.canOpenTools, isTrue);
    expect(monitor.access, AccessPath.lan);
    await refreshed.future.timeout(const Duration(seconds: 3));
    expect(releaseOld.isCompleted, isFalse);
    expect(monitor.online, isTrue);
    expect(
        monitor.access, AccessPath.lan);
    expect(server.requests.every((r) => r.$2 == 'Bearer $credential'), isTrue);
    releaseOld.complete();
  });

  test('device presence stops and recovers without loading the session list',
      () async {
    final watching = Completer<void>(), stopped = Completer<void>();
    const id = 'first-service';
    var restarted = false;
    final server = await _HttpsFixture.listen(respond: (request, _) async {
      expect(request.uri.path, '/v2/device');
      final watched = request.uri.queryParameters['watch'];
      if (watched != null) {
        expect(watched, id);
        watching.complete();
        await stopped.future;
        request.response.write(jsonEncode({'presenceId': id, 'stopped': true}));
      } else {
        request.response.write(jsonEncode({
          if (!restarted) 'presenceId': id,
          'device': {'name': 'Desktop', 'accessPolicy': fixtureAccessPolicy()},
        }));
      }
      await request.response.close();
    });
    addTearDown(server.close);
    final pair = Pairing(_loopback(server.port), _fingerprint, credential);
    final monitor = Monitor()..attach(pair);
    addTearDown(monitor.dispose);
    final offline = Completer<void>(), recovered = Completer<void>();
    monitor.addListener(() {
      if (monitor.connection == Connection.offline && !offline.isCompleted) {
        offline.complete();
      } else if (monitor.online && offline.isCompleted && !recovered.isCompleted) {
        recovered.complete();
      }
    });
    monitor.foreground(true);
    await watching.future.timeout(const Duration(seconds: 3));
    expect(monitor.online, isTrue);
    final lastOnline = monitor.lastOnline;
    restarted = true;
    stopped.complete();
    await offline.future.timeout(const Duration(seconds: 2));
    expect(monitor.canOpenTools, isFalse);
    expect(monitor.lastOnline, lastOnline);
    await recovered.future.timeout(const Duration(seconds: 3));
    expect(monitor.canOpenTools, isTrue);
    expect(monitor.deviceName, 'Desktop');
    expect(server.requests, hasLength(3));
    expect(server.requests.every((r) => r.$2 == 'Bearer $credential'), isTrue);
  });

  test('concurrent authenticated reads keep a failed poll from reporting a false outage',
      () async {
    var dropLists = false;
    final pollStarted = Completer<void>();
    final closeFirstPoll = Completer<void>();
    final server = await _HttpsFixture.listen(respond: (request, _) async {
      if (request.uri.path == '/v2/sessions' && dropLists) {
        if (!pollStarted.isCompleted) {
          pollStarted.complete();
          await closeFirstPoll.future;
        }
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      request.response.write(jsonEncode({'sessions': []}));
      await request.response.close();
    });
    addTearDown(server.close);
    addTearDown(() {
      if (!closeFirstPoll.isCompleted) closeFirstPoll.complete();
    });
    final pair = Pairing(_loopback(server.port), _fingerprint, credential);
    final api = MonitorApi(pair);
    final monitor = Monitor(buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);

    await monitor.sync();
    expect(monitor.online, true);
    dropLists = true;
    final polling = monitor.sync();
    await pollStarted.future;
    await api.fetch('/concurrent-detail');
    closeFirstPoll.complete();
    await polling;
    expect(monitor.connection, Connection.online);
    expect(monitor.access, AccessPath.lan);

    await monitor.sync();
    expect(monitor.connection, Connection.offline);
    dropLists = false;
    await monitor.sync(immediate: true);
    expect(monitor.connection, Connection.online);
  });

  test('a session endpoint error does not mark a reachable computer offline',
      () async {
    final detailSent = Completer<void>();
    final server = await _HttpsFixture.listen(respond: (request, _) async {
      if (request.uri.path != '/v2/sessions') {
        request.response.statusCode = 429;
        request.response.write('{}');
      } else {
        request.response.write(jsonEncode({'sessions': [session()]}));
      }
      await request.response.close();
      if (request.uri.path != '/v2/sessions' && !detailSent.isCompleted) {
        detailSent.complete();
      }
    });
    addTearDown(server.close);
    final monitor = Monitor()
      ..attach(Pairing(_loopback(server.port), _fingerprint, credential));
    addTearDown(monitor.dispose);

    await monitor.sync();
    final transitions = <Connection>[];
    monitor.addListener(() => transitions.add(monitor.connection));
    final detail = monitor.history(monitor.sessions.single);
    monitor.select(monitor.sessions.single);
    await detailSent.future.timeout(const Duration(seconds: 3));
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (detail.refreshing && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(detail.refreshing, false);
    expect(server.requests.any((item) => item.$1.path.endsWith('same-thread')), true);
    expect(monitor.connection, Connection.online);
    expect(monitor.access, AccessPath.lan);
    expect(transitions, everyElement(Connection.online));
  });

  test(
      'a verified relay remains usable by a background reader and is reused on return',
      () async {
    final server = await _HttpsFixture.listen(respond: (request, _) async {
      request.response.write(jsonEncode({'sessions': []}));
      await request.response.close();
    });
    addTearDown(server.close);
    final native = _TunnelFixture(server.port)..current = IrohPath.relay;
    final pair =
        Pairing(_loopback(server.port), _fingerprint, credential, iroh: _peer);
    final api = MonitorApi(pair, transport: native)
      ..testRemote(RemoteTest.relayOnly);
    final monitor = Monitor(buildApi: (_) => api)..attach(pair);
    addTearDown(monitor.dispose);
    await monitor.sync();
    expect(monitor.access, AccessPath.remoteRelay);
    monitor.foreground(true);
    monitor.foreground(false);
    await api.fetch('/background-reader');
    expect(monitor.access, AccessPath.remoteRelay);
    expect(native.closed, isEmpty);
    monitor.foreground(true);
    await api.fetch('/return-reader');
    expect(native.peers, [_peer]);
    expect(server.requests.every((r) => r.$2 == 'Bearer $credential'), isTrue);
  });

  test(
      'network replacement cancels a stale dial promptly and discards its late handle',
      () async {
    final remote = await _HttpsFixture.listen();
    addTearDown(remote.close);
    final stale = Completer<int>();
    final native = _TunnelFixture(remote.port)
      ..opening = stale
      ..current = IrohPath.relay;
    final api = MonitorApi(
        Pairing(_loopback(remote.port), _fingerprint, credential, iroh: _peer),
        transport: native)
      ..testRemote(RemoteTest.automatic);
    addTearDown(api.close);
    final old = expectLater(
        api.fetch('/stale').timeout(const Duration(seconds: 1)),
        throwsA(isNot(isA<TimeoutException>())));
    native.opening = null;
    api.networkChanged();
    expect(await api.fetch('/current'), {'port': remote.port});
    await old;
    expect(stale.isCompleted, isFalse);
    stale.complete(12345);
    await Future<void>.delayed(Duration.zero);
    expect(native.closed, [12345]);
    expect(api.access, AccessPath.remoteRelay);
    expect(remote.requests.map((r) => r.$1.path), ['/current']);
  });

  test(
      'restored network skips the remote retry delay and keeps the paired identity',
      () async {
    final remote = await _HttpsFixture.listen();
    addTearDown(remote.close);
    final native = _TunnelFixture(remote.port)
      ..current = IrohPath.relay
      ..opening = Completer<int>();
    native.opening!.complete(0);
    final api = MonitorApi(
        Pairing(_loopback(remote.port), _fingerprint, credential, iroh: _peer),
        transport: native)
      ..testRemote(RemoteTest.relayOnly);
    addTearDown(api.close);
    await expectLater(
        api.fetch('/unreachable'), throwsA(isA<SocketException>()));
    expect(api.access, AccessPath.offline);
    native.opening = null;
    api.resume();
    expect(await api.fetch('/recovered'), {'port': remote.port});
    expect(native.relayOnlyRequests, [true, true]);
    expect(remote.requests.single.$2, 'Bearer $credential');
    expect(api.access, AccessPath.remoteRelay);
  });
  test('a dropped TLS handshake can reconnect with the same pairing', () async {
    final interrupted =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final sawHandshake = Completer<void>();
    interrupted.listen((socket) {
      socket.listen((_) {
        if (!sawHandshake.isCompleted) sawHandshake.complete();
        socket.destroy();
      });
    });
    addTearDown(interrupted.close);
    final port = interrupted.port;
    final monitor = Monitor();
    addTearDown(monitor.dispose);
    monitor.attach(Pairing(_loopback(port), _fingerprint, credential));

    await monitor.sync();
    expect(sawHandshake.isCompleted, isTrue);
    expect(monitor.connection, Connection.offline);
    expect(monitor.invalid, isFalse);

    await interrupted.close();
    final resumed = await _HttpsFixture.listen(
      port: port,
      respond: (request, _) async {
        request.response.write(jsonEncode({'sessions': []}));
        await request.response.close();
      },
    );
    addTearDown(resumed.close);
    await monitor.sync(immediate: true);
    expect(monitor.connection, Connection.online);
    expect(resumed.requests.single.$2, 'Bearer $credential');
  });

  test(
    'a legacy pairing still has no remote; verified QR metadata round trips',
    () {
      final legacy = Pairing(_loopback(47831), 'a' * 64, credential);
      expect(Pairing.parse(legacy.save(), saved: true).iroh, isNull);
      final invite = {
        'v': 1,
        'url': 'https://192.168.1.2:47831',
        'pin': 'a' * 64,
        'code': invitation,
        'iroh': _peer.toJson(),
      };
      expect(Pairing.parse(jsonEncode(invite), saved: false).iroh, _peer);
      expect(
        Pairing.parse(legacy.withIroh(_peer).save(), saved: true).iroh,
        _peer,
      );
      expect(IrohPeer.from({'endpointId': 'broken'}), isNull);
      expect(
        IrohPeer.from({
          'endpointId': 'A' * 64,
          'relayUrl': 'http://relay.example/',
        }),
        IrohPeer('a' * 64, null),
      );
    },
  );

  test(
    'prioritizes verified local access and tracks an actual tunnel path',
    () async {
      final local = await _HttpsFixture.listen();
      final remote = await _HttpsFixture.listen();
      addTearDown(remote.close);
      final port = local.port;
      final native = _TunnelFixture(remote.port);
      final api = MonitorApi(
        Pairing(_loopback(port), _fingerprint, credential, iroh: _peer),
        transport: native,
      );
      addTearDown(api.close);
      addTearDown(local.close);
      expect(await api.fetch('/ok'), {'port': port});
      expect(api.access, AccessPath.lan);
      expect(native.peers, isEmpty);

      await local.close();
      api.networkChanged();
      expect(await api.fetch('/ok'), {'port': remote.port});
      expect(api.access, AccessPath.remote);
      expect(remote.requests.single.$2, 'Bearer $credential');
      native.current = IrohPath.relay;
      api.refreshPath();
      expect(api.access, AccessPath.remoteRelay);
      native.current = IrohPath.direct;
      api.refreshPath();
      expect(api.access, AccessPath.remoteDirect);
      native.current = IrohPath.disconnected;
      api.refreshPath();
      expect(api.access, AccessPath.remoteConnecting);
      expect(native.closed, [remote.port]);
      native.current = IrohPath.relay;
      expect(await api.fetch('/ok'), {'port': remote.port});
      expect(api.access, AccessPath.remoteRelay);

      final restored = await _HttpsFixture.listen(port: port);
      addTearDown(restored.close);
      api.networkChanged();
      expect(await api.fetch('/ok'), {'port': restored.port});
      expect(api.access, AccessPath.lan);
      expect(native.closed, [remote.port, remote.port]);
      await expectLater(api.fetch('/denied'), throwsA(isA<ApiError>()));
      expect(native.peers, [_peer, _peer]);

      api.testRemote(RemoteTest.relayOnly);
      native.current = IrohPath.relay;
      expect(await api.fetch('/ok'), {'port': remote.port});
      expect(api.access, AccessPath.remoteRelay);
      expect(native.relayOnlyRequests, [false, false, true]);
      expect(restored.requests.length, 2);
      api.testRemote(RemoteTest.disabled);
      expect(await api.fetch('/ok'), {'port': restored.port});
      expect(api.access, AccessPath.lan);
      expect(native.closed, [remote.port, remote.port, remote.port]);
    },
  );

  test('remote QR parsing fails closed without a valid remote identity', () {
    final valid = _remoteQr(47831);
    expect(
      Pairing.parse(jsonEncode(valid), saved: false).remoteInvitation,
      isTrue,
    );
    final missing = {...valid}..remove('iroh');
    expect(
      () => Pairing.parse(jsonEncode(missing), saved: false),
      throwsA(isA<MissingRemoteIdentity>()),
    );
    expect(
      () => Pairing.parse(
        jsonEncode({...valid, 'pairVia': 'other'}),
        saved: false,
      ),
      throwsFormatException,
    );
    final ordinary = {...valid}..remove('pairVia');
    expect(
      Pairing.parse(jsonEncode(ordinary), saved: false).remoteInvitation,
      isFalse,
    );
  });

  test('unified QR accepts ordered LAN and remote-only and rejects fake LAN addresses', () {
    final urls = ['https://192.168.0.2:47831', 'https://172.16.4.2:47832'];
    final qr = {
      'v': 2, 'pin': _fingerprint, 'code': invitation,
      'url': urls.first, 'lanUrls': urls, 'iroh': _peer.toJson(),
    };
    final invite = Pairing.parse(jsonEncode(qr), saved: false);
    expect(invite.unifiedInvitation, isTrue);
    expect(invite.lanUrls.map((url) => url.toString()), urls);
    final restored = Pairing.parse(invite.credential(credential).save(), saved: true);
    expect(restored.unifiedInvitation, isFalse);
    expect(restored.lanUrls, invite.lanUrls);

    final remoteOnly = Pairing.parse(jsonEncode({...qr, 'lanUrls': []}), saved: false);
    final saved = Pairing.parse(remoteOnly.credential(credential).save(), saved: true);
    expect(saved.base, isNull);
    expect(saved.lanUrls, isEmpty);
    expect(saved.iroh, _peer);

    for (final invalid in [
      ['https://127.0.0.1:47831'], ['http://192.168.0.2:47831'],
      ['https://0.0.0.0:47831'], List.filled(9, urls.first),
    ]) {
      expect(() => Pairing.parse(jsonEncode({...qr, 'lanUrls': invalid}), saved: false),
          throwsFormatException);
    }
    expect(() => Pairing.parse(jsonEncode({...qr, 'lanUrls': [], 'iroh': null}), saved: false),
        throwsFormatException);
    expect(() => Pairing.parse(jsonEncode({...qr, 'pairVia': 'iroh'}), saved: false),
        throwsFormatException);
  });

  test('one signed invitation retries the remote listener after the LAN receipt is lost', () async {
    final local = await _HttpsFixture.listen(respond: (request, _) async {
      (await request.response.detachSocket(writeHeaders: false)).destroy();
    });
    addTearDown(local.close);
    final remote = await _HttpsFixture.listen(respond: (request, _) async {
      request.response.write(jsonEncode({'token': credential}));
      await request.response.close();
    });
    addTearDown(remote.close);
    final transport = _TunnelFixture(remote.port)..current = IrohPath.relay;
    final api = MonitorApi(Pairing(_loopback(local.port), _fingerprint, invitation,
        iroh: _peer, unifiedInvitation: true), transport: transport);
    addTearDown(api.close);
    final (answer, channel) = await api.redeemInvitation(fixtureProof);
    expect(channel, DeviceChannel.remote);
    expect(answer['token'], credential);
    expect(local.requests.single, (Uri.parse('/v2/pair'), null));
    expect(remote.requests.single, (Uri.parse('/v2/pair'), null));
    expect(local.bodies.single, remote.bodies.single);
    expect(jsonDecode(remote.bodies.single), fixtureProof);
  });

  test('a rejection by the pinned LAN endpoint never sends the code to Iroh', () async {
    final local = await _HttpsFixture.listen(respond: (request, _) async {
      request.response.statusCode = 403;
      request.response.write('{"error":"invalid_or_expired_pairing"}');
      await request.response.close();
    });
    addTearDown(local.close);
    final remote = await _HttpsFixture.listen();
    addTearDown(remote.close);
    final transport = _TunnelFixture(remote.port);
    final api = MonitorApi(Pairing(_loopback(local.port), _fingerprint, invitation,
        iroh: _peer, unifiedInvitation: true), transport: transport);
    addTearDown(api.close);
    await expectLater(api.redeemInvitation(fixtureProof),
        throwsA(isA<ApiError>().having((error) => error.status, 'status', 403)));
    expect(local.requests.single.$1.path, '/v2/pair');
    expect(remote.requests, isEmpty);
    expect(transport.peers, isEmpty);
  });

  test('a failed LAN candidate is skipped before sending a secret to the pinned candidate', () async {
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final unreachable = _loopback(dead.port);
    await dead.close();
    final local = await _HttpsFixture.listen();
    addTearDown(local.close);
    final valid = _loopback(local.port);
    final api = MonitorApi(Pairing(unreachable, _fingerprint, invitation,
        lanUrls: [unreachable, valid], unifiedInvitation: true));
    addTearDown(api.close);
    final (_, channel) = await api.redeemInvitation(fixtureProof);
    expect(channel, DeviceChannel.lan);
    expect(local.requests.single, (Uri.parse('/v2/pair'), null));
  });

  test('cellular uses remote read and returning home restores LAN readWrite', () async {
    final local = await _HttpsFixture.listen(respond: (request, _) async {
      request.response.write(jsonEncode(_writeMetadata()));
      await request.response.close();
    });
    addTearDown(local.close);
    final remote = await _HttpsFixture.listen(respond: (request, _) async {
      request.response.write(jsonEncode(_writeMetadata(channel: 'remote', permission: 'read')));
      await request.response.close();
    });
    addTearDown(remote.close);
    final transport = _TunnelFixture(remote.port)..current = IrohPath.relay;
    final api = MonitorApi(Pairing(_loopback(local.port), _fingerprint, credential,
        iroh: _peer), transport: transport);
    addTearDown(api.close);

    Future<DeviceAccessPolicy> policy() async =>
        DeviceAccessPolicy.parse((await api.fetch('/v2/device'))['device']['accessPolicy'])!;
    expect((await policy()).permission, DevicePermission.readWrite);
    expect(api.access, AccessPath.lan);

    api.networkChanged(cellularOnly: true);
    expect((await policy()).permission, DevicePermission.read);
    expect(api.access, AccessPath.remoteRelay);
    expect(local.requests, hasLength(1));

    api.networkChanged(cellularOnly: false);
    expect((await policy()).permission, DevicePermission.readWrite);
    expect(api.access, AccessPath.lan);
    expect(transport.peers, hasLength(1));
    expect(remote.requests.single.$2, 'Bearer $credential');
  });

  test('ordinary pinned pairing only sends the bearer after successful pairing',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final server = await _HttpsFixture.listen(respond: (request, body) async {
      if (request.method == 'POST') {
        expect(jsonDecode(body), fixtureProof);
        request.response.write(jsonEncode({'token': credential, 'device': FakeHost('PC').device}));
      } else {
        request.response.write(jsonEncode({'sessions': [session()]}));
      }
      await request.response.close();
    });
    addTearDown(server.close);
    final book = DeviceBook(pairingBody: fixturePairingBody)..foreground(false);
    addTearDown(book.dispose);
    await book.restore();
    final monitor = await book.pair(jsonEncode({
      'v': 1,
      'url': _loopback(server.port).toString(),
      'pin': _fingerprint,
      'code': invitation,
    }));
    await monitor.sync();
    expect(monitor.connection, Connection.online);
    expect(monitor.sessions.single.id, 'same-thread');
    expect(server.requests, [
      (Uri.parse('/v2/pair'), null),
      (Uri.parse('/v2/sessions'), 'Bearer $credential'),
    ]);
  });

  test(
    'remote pairing uses only the pinned tunnel and reads with the returned token',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final local = await _HttpsFixture.listen();
      addTearDown(local.close);
      final device = {
        'name': 'Test desktop',
        'accessPolicy': fixtureAccessPolicy(channel: 'remote', permission: 'read'),
        'projects': [
          {'id': 'same-project', 'name': 'Shadow'}
        ],
        'tools': [
          {'id': 'opencode', 'name': 'OpenCode'}
        ],
        'iroh': _peer.toJson(),
      };
      final remote = await _HttpsFixture.listen(
        respond: (request, _) async {
          final answer = request.method == 'POST'
              ? {'token': credential, 'device': device}
              : {
                  'sessions': [session()],
                  'device': device,
                };
          request.response.write(jsonEncode(answer));
          await request.response.close();
        },
      );
      addTearDown(remote.close);
      final native = _TunnelFixture(remote.port)..current = IrohPath.relay;
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => MonitorApi(pair, transport: native),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      final monitor = await book.pair(jsonEncode(_remoteQr(local.port)));
      await monitor.sync();
      expect(monitor.sessions.single.title, 'Saved conversation');
      expect(monitor.access, AccessPath.remoteRelay);
      expect(native.peers, [_peer]);
      expect(local.requests, isEmpty);
      expect(remote.requests, [
        (Uri.parse('/v2/pair'), null),
        (Uri.parse('/v2/sessions'), 'Bearer $credential'),
      ]);
      expect(jsonDecode(remote.bodies.first), fixtureProof);
      expect(monitor.pairing!.remoteInvitation, isFalse);
      final restored = DeviceBook(
        buildApi: (pair) => MonitorApi(pair, transport: native),
      )..foreground(false);
      addTearDown(restored.dispose);
      await restored.restore();
      final saved = restored.devices.single.pairing!;
      expect(saved.base, _loopback(local.port));
      expect(saved.iroh, _peer);
      expect(saved.pin, _fingerprint);
      expect(saved.key, credential);
    },
  );

  test(
    'remote rejection, redirection and interrupted POST never replay or hit LAN',
    () async {
      final local = await _HttpsFixture.listen();
      addTearDown(local.close);
      for (final status in [403, 404, 307, null]) {
        final remote = await _HttpsFixture.listen(
          respond: (request, _) async {
            if (status == null) {
              final socket = await request.response.detachSocket(
                writeHeaders: false,
              );
              socket.destroy();
              return;
            }
            request.response.statusCode = status;
            request.response.headers.set(
              'location',
              '${_loopback(local.port)}/v2/pair',
            );
            request.response.write('{}');
            await request.response.close();
          },
        );
        final native = _TunnelFixture(remote.port);
        final api = MonitorApi(
          Pairing.parse(jsonEncode(_remoteQr(local.port)), saved: false),
          transport: native,
        );
        try {
          await expectLater(
            api.redeemRemoteInvitation(body: fixtureProof),
            throwsA(isA<RemotePairingError>()),
          );
          await expectLater(api.redeemRemoteInvitation(body: fixtureProof), throwsStateError);
          expect(remote.requests.single, (Uri.parse('/v2/pair'), null));
          expect(jsonDecode(remote.bodies.single), fixtureProof);
          expect(local.requests, isEmpty);
          expect(native.peers, [_peer]);
        } finally {
          api.close();
          await remote.close();
        }
      }
    },
  );

  test(
    'an unpinned remote listener never receives the new invitation',
    () async {
      final remote = await _HttpsFixture.listen();
      addTearDown(remote.close);
      final native = _TunnelFixture(remote.port);
      final qr = _remoteQr(remote.port, pin: '0' * 64);
      final api = MonitorApi(
        Pairing.parse(jsonEncode(qr), saved: false),
        transport: native,
      );
      addTearDown(api.close);
      await expectLater(
        api.redeemRemoteInvitation(body: fixtureProof),
        throwsA(
          isA<RemotePairingError>().having(
            (e) => e.cause,
            'cause',
            isA<PinnedIdentityMismatch>(),
          ),
        ),
      );
      expect(remote.requests, isEmpty);
    },
  );

  test(
    'wrong certificates and remote mutation never reach the HTTP server',
    () async {
      final server = await _HttpsFixture.listen();
      addTearDown(server.close);
      final native = _TunnelFixture(server.port)..current = IrohPath.relay;
      final api = MonitorApi(
        Pairing(_loopback(47831), '0' * 64, credential, iroh: _peer),
        transport: native,
      );
      addTearDown(api.close);
      api.testRemote(RemoteTest.automatic);
      await expectLater(
        api.fetch('/v2/sessions'),
        throwsA(isA<PinnedIdentityMismatch>()),
      );
      expect(api.access, AccessPath.offline);
      await expectLater(
        api.fetch('/v2/pair', body: {'code': invitation}, authorized: false),
        throwsA(
          isA<ApiError>().having(
            (error) => error.code,
            'code',
            'iroh_read_only',
          ),
        ),
      );
      expect(server.requests, isEmpty);
      expect(native.closed, [server.port]);

      final local = MonitorApi(
        Pairing(_loopback(server.port), '0' * 64, credential),
      );
      addTearDown(local.close);
      await expectLater(
        local.fetch('/v2/pair', body: {'code': invitation}, authorized: false),
        throwsA(isA<PinnedIdentityMismatch>()),
      );
      expect(server.requests, isEmpty);
    },
  );

  test(
    'tunnel tears down its listener even when native opening finishes late',
    () async {
      final native = _TunnelFixture(0)..opening = Completer<int>();
      final tunnel = IrohTunnel(native, _peer);
      await expectLater(
        tunnel.port(const Duration(milliseconds: 15)),
        throwsA(isA<TimeoutException>()),
      );
      native.opening!.complete(12345);
      await Future<void>.delayed(Duration.zero);
      expect(native.closed, [12345]);
      tunnel.close();
      expect(native.closed, [12345]);
    },
  );
}
