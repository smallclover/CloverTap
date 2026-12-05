part of 'monitor.dart';

class PinnedIdentityMismatch extends HandshakeException {
  const PinnedIdentityMismatch()
      : super('The pinned device identity was rejected');
}

enum AccessPath {
  connecting('正在连接'),
  lan('局域网'),
  usb('USB 连接'),
  remoteConnecting('正在连接远程'),
  remoteDirect('远程直连'),
  remoteRelay('远程中继'),
  offline('未连上');

  const AccessPath(this.label);
  final String label;
}

enum RemoteTest { disabled, automatic, relayOnly }

class MonitorApi {
  MonitorApi(Pairing pairing, {IrohTransport transport = const NativeIroh()})
      : _pairing = pairing,
        _transport = transport,
        _local = _PinnedHttp(pairing.pin, pairing.base);

  Pairing _pairing;
  Pairing get pairing => _pairing;
  final IrohTransport _transport;
  _PinnedHttp _local;
  _RemoteAccess? _remote;
  DateTime? _nextLocalProbe, _nextRemoteAttempt;
  int _revision = 0;
  bool _closed = false, _usingRemote = false;
  bool _remoteInviteUsed = false, _remoteInviteAccepted = false;
  bool _firstReadRemote = false;
  RemoteTest _remoteTest = RemoteTest.disabled;
  int _authenticatedReads = 0;
  int get authenticatedReads => _authenticatedReads;

  AccessPath _access = AccessPath.connecting;
  AccessPath get access => _access;
  bool get testingRemote => _remoteTest != RemoteTest.disabled;
  Object _followupRoute = Object();
  Object get followupRoute => _followupRoute;
  final _metadataRoutes = Expando<Object>();
  Object? followupRouteFor(Json metadata) => _metadataRoutes[metadata];
  void Function()? onAccessChanged;

  void _show(AccessPath next) {
    if (next == _access || _closed) return;
    _access = next;
    _followupRoute = Object();
    onAccessChanged?.call();
  }

  void learnRemote(IrohPeer? peer) {
    if (_closed || peer == null || peer == pairing.iroh) return;
    _pairing = pairing.withIroh(peer);
    _nextRemoteAttempt = null;
    _dropRemote();
    if (_usingRemote) _show(AccessPath.remoteConnecting);
  }

  void testRemote(RemoteTest test) {
    if (_closed ||
        test != RemoteTest.disabled && pairing.iroh == null ||
        test == _remoteTest) return;
    if ((test == RemoteTest.relayOnly) !=
        (_remoteTest == RemoteTest.relayOnly)) {
      _dropRemote();
    }
    _remoteTest = test;
    _revision++;
    _nextLocalProbe = _nextRemoteAttempt = null;
    _show(testingRemote ? AccessPath.remoteConnecting : AccessPath.connecting);
  }

  void resume() {
    if (_closed) return;
    // Resume clears the retry delay. A valid client or an in-flight dial can
    // still serve queued reads when the application regains focus.
    _nextRemoteAttempt = null;
    refreshPath();
  }

  void retry() {
    if (_access == AccessPath.offline) {
      _nextLocalProbe = _nextRemoteAttempt = null;
      _show(
          testingRemote ? AccessPath.remoteConnecting : AccessPath.connecting);
    }
  }

  void networkChanged() {
    if (_closed) return;
    _revision++;
    _nextLocalProbe = _nextRemoteAttempt = null;
    _dropRemote(force: true);
    _replaceLocal();
    _usingRemote = false;
    _show(testingRemote ? AccessPath.remoteConnecting : AccessPath.connecting);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _local.close();
    _dropRemote(force: true);
    onAccessChanged = null;
  }

  void _replaceLocal() {
    _local.close();
    _local = _PinnedHttp(pairing.pin, pairing.base);
  }

  void _dropRemote({bool force = false}) {
    _remote?.retire(force: force);
    _remote = null;
  }

  void refreshPath() {
    if (!_usingRemote || _closed) return;
    final remote = _remote;
    if (remote == null) return;
    final path = remote.tunnel.path;
    switch (path) {
      case IrohPath.direct:
        if (remote.verified) _show(AccessPath.remoteDirect);
      case IrohPath.relay:
        if (remote.verified) _show(AccessPath.remoteRelay);
      case IrohPath.disconnected:
        _dropRemote(force: true);
        _nextRemoteAttempt = null;
        _show(AccessPath.remoteConnecting);
      case IrohPath.unknown:
        _show(AccessPath.remoteConnecting);
    }
  }

  static Future<Json> pairingBody(String code) async {
    String? model;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        model = await const MethodChannel('clovertap/pairing')
            .invokeMethod<String>('model');
      } on Exception {
        // Pairing still works when the native name is unavailable.
      }
    }
    final deviceName = model?.trim();
    return {
      'code': code,
      if (deviceName != null && deviceName.isNotEmpty) 'deviceName': deviceName,
    };
  }

  Future<Json> redeemRemoteInvitation({Json? body}) async {
    final peer = pairing.iroh;
    if (_closed ||
        !pairing.remoteInvitation ||
        peer == null ||
        _remoteInviteUsed) {
      throw StateError('Remote invitation is unavailable');
    }
    // Keep this endpoint outside the normal LAN/remote fallback logic. A failed
    // POST may have consumed the invitation even if no response reached us.
    _remoteInviteUsed = true;
    final access = _remote = _RemoteAccess(
      _transport,
      peer,
      pairing.pin,
      relayOnly: false,
    );
    _usingRemote = true;
    _show(AccessPath.remoteConnecting);
    try {
      final answer = await access.request(
        '/v2/pair/remote',
        null,
        body ?? {'code': pairing.key},
        null,
        _readJson,
        () {},
      );
      _remoteInviteAccepted = true;
      return answer;
    } on _RequestFailed catch (error) {
      throw RemotePairingError(error.cause);
    } catch (error) {
      throw RemotePairingError(error);
    }
  }

  void adoptRemotePairing(Pairing credential) {
    if (_closed ||
        !_remoteInviteAccepted ||
        !pairing.remoteInvitation ||
        credential.remoteInvitation ||
        credential.pin != pairing.pin ||
        credential.base != pairing.base ||
        credential.iroh != pairing.iroh) {
      throw StateError('Credential does not match the remote invitation');
    }
    _pairing = credential;
    _firstReadRemote = true;
  }

  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) =>
      _request(path, query, body, authorized, _readJson);

  Future<Json> authorizeFollowup(String code) =>
      fetch('/v2/device/authorize-followup', body: {'code': code});

  Future<Json> sendFollowup(
    String path,
    String requestId,
    String text, {
    bool checkQueue = false,
    bool safeMode = false,
  }) async {
    refreshPath();
    final remotePath =
        access == AccessPath.remoteDirect || access == AccessPath.remoteRelay;
    final responseTimeout = !checkQueue && (safeMode || remotePath)
        ? const Duration(seconds: 140)
        : const Duration(seconds: 10);
    final headers = {
      'X-CloverTap-Followup-Queue': '1',
      if (checkQueue) 'X-CloverTap-Followup-Queue-Status': '1',
    };
    final body = {
      'requestId': requestId,
      'text': text,
      if (checkQueue) 'checkOnly': true,
    };
    Future<Json> read(HttpClientResponse response) =>
        _readJson(response, expectedStatus: 202);
    if (!testingRemote &&
        (access == AccessPath.lan || access == AccessPath.usb)) {
      return _request('$path/followups', null, body, true, read,
          localHeaders: headers, responseTimeout: responseTimeout);
    }
    final remote = _remote;
    if (_closed ||
        pairing.remoteInvitation ||
        !_usingRemote ||
        remote == null ||
        !remote.verified ||
        !remotePath ||
        !RegExp(r'^/v2/sessions/codex/[A-Za-z0-9_-]{1,128}/[A-Za-z0-9_-]{1,128}$')
            .hasMatch(path)) {
      throw const ApiError(409, 'followup_state_changed');
    }
    // A write uses the existing pinned connection. Reads own reconnect and
    // fallback, so a dropped receipt can only be checked by request ID.
    try {
      return await remote.request(
        '$path/followups',
        null,
        body,
        pairing.key,
        read,
        () {},
        extraHeaders: headers,
        responseTimeout: responseTimeout,
      );
    } on _RequestFailed catch (error) {
      throw error.cause;
    }
  }

  static Future<Json> _readJson(
    HttpClientResponse response, {
    int expectedStatus = 200,
  }) async {
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != expectedStatus) {
      String? code, requestId;
      try {
        final error = jsonDecode(text);
        if (error is Json && error['error'] is String) {
          code = error['error'] as String;
          if (error['requestId'] is String) requestId = error['requestId'] as String;
        }
      } on FormatException {
        // The authenticated HTTP status still applies if its error body is absent.
      }
      throw ApiError(response.statusCode, code, requestId: requestId);
    }
    return jsonDecode(text) as Json;
  }

  Future<Uint8List> image(String path, {required bool original}) => _request(
        path,
        {'size': original ? 'original' : 'thumb'},
        null,
        true,
        (response) async {
          if (response.statusCode != 200) {
            await response.drain<void>().timeout(const Duration(seconds: 8));
            throw ApiError(response.statusCode, null);
          }
          final content = BytesBuilder(copy: false);
          await for (final bytes
              in response.timeout(const Duration(seconds: 12))) {
            content.add(bytes);
            if (content.length > 24 * 1024 * 1024) {
              throw const FormatException('图片太大');
            }
          }
          return content.takeBytes();
        },
      );

  Future<T> _request<T>(
    String path,
    Map<String, String>? query,
    Json? body,
    bool authorized,
    Future<T> Function(HttpClientResponse) read, {
    Map<String, String> localHeaders = const {},
    Duration responseTimeout = const Duration(seconds: 10),
  }) async {
    final revision = _revision;
    try {
      return await _route(path, query, body, authorized, read, revision,
          localHeaders: localHeaders, responseTimeout: responseTimeout);
    } catch (_) {
      if (_closed || revision != _revision) throw const _ConnectionReplaced();
      rethrow;
    }
  }

  Future<T> _route<T>(
      String path,
      Map<String, String>? query,
      Json? body,
      bool authorized,
      Future<T> Function(HttpClientResponse) read,
      int revision,
      {bool renew = true,
      Map<String, String> localHeaders = const {},
      Duration responseTimeout = const Duration(seconds: 10)}) async {
    bool current() => !_closed && revision == _revision;
    if (!current()) throw const SocketException('Device connection closed');
    if (pairing.remoteInvitation)
      throw StateError('Remote invitations use the dedicated endpoint');
    final readStamp = authenticatedReads;
    void markMetadata(T value, Object? route) {
      if (route != null && authorized && value is Json &&
          (path == '/v2/sessions' ||
              path == '/v2/device' ||
              path == '/v2/device/authorize-followup')) {
        _metadataRoutes[value] = route;
      }
    }
    void markUnreachable() {
      if (body == null && current() && authenticatedReads == readStamp) {
        _show(AccessPath.offline);
      }
    }

    refreshPath();
    final now = DateTime.now();
    final probe = _nextLocalProbe;
    final bearer = authorized ? pairing.key : null;
    final firstReadRemote = body == null && _firstReadRemote;
    if (firstReadRemote) {
      _firstReadRemote = false;
      _nextLocalProbe = now.add(const Duration(seconds: 12));
    }
    final mayUseLocal = !testingRemote &&
        !firstReadRemote &&
        (body != null ||
            !_usingRemote ||
            probe == null ||
            !now.isBefore(probe));
    Object? localFailure;
    if (mayUseLocal) {
      _nextLocalProbe = now.add(const Duration(seconds: 12));
      final local = _local;
      try {
        Object? route;
        final value = await local.request(path, query, body, bearer, read, () {
          if (!current() || !identical(_local, local)) return;
          if (authorized && body == null) _authenticatedReads++;
          _usingRemote = false;
          _nextRemoteAttempt = null;
          _dropRemote();
          _show(
            pairing.base.host == '127.0.0.1' ? AccessPath.usb : AccessPath.lan,
          );
          route = _followupRoute;
        }, extraHeaders: localHeaders, responseTimeout: responseTimeout);
        if (!current()) throw const _ConnectionReplaced();
        markMetadata(value, route);
        return value;
      } on _RequestFailed catch (error) {
        if (!current()) throw const _ConnectionReplaced();
        if (!error.retry) {
          if (!_usingRemote) markUnreachable();
          throw error.cause;
        }
        localFailure = error.cause;
      }
    }

    // Ordinary pairing and revocation use the LAN or USB listener.
    if (body != null) {
      throw localFailure ?? const ApiError(405, 'iroh_read_only');
    }

    final peer = pairing.iroh;
    final retry = _nextRemoteAttempt;
    if (!current() ||
        peer == null ||
        (retry != null && DateTime.now().isBefore(retry))) {
      markUnreachable();
      throw localFailure ?? const SocketException('Device not reachable');
    }
    final access = _remote ??= _RemoteAccess(
      _transport,
      peer,
      pairing.pin,
      relayOnly: _remoteTest == RemoteTest.relayOnly,
    );
    if (!_usingRemote) {
      _usingRemote = true;
      _show(AccessPath.remoteConnecting);
    }
    try {
      Object? route;
      final value = await access.request(path, query, body, bearer, read, () {
        if (current() && identical(_remote, access)) {
          if (authorized && body == null) _authenticatedReads++;
          access.verified = true;
          refreshPath();
          if (_access == AccessPath.remoteDirect ||
              _access == AccessPath.remoteRelay) {
            route = _followupRoute;
          }
        }
      });
      if (!current()) throw const _ConnectionReplaced();
      markMetadata(value, route);
      return value;
    } on _RequestFailed catch (error) {
      if (!current()) throw const _ConnectionReplaced();
      if (!identical(_remote, access)) {
        if (renew && error.retry) {
          return _route(path, query, body, authorized, read, revision,
              renew: false, localHeaders: localHeaders);
        }
        throw const _ConnectionReplaced();
      }
      if (error.retry &&
          error.cause is! PinnedIdentityMismatch &&
          authenticatedReads != readStamp &&
          access.tunnel.path != IrohPath.disconnected) {
        // A concurrent read proved this tunnel works. The failed request
        // should not discard the shared path.
        throw error.cause;
      }
      _dropRemote();
      if (renew &&
          access.verified &&
          error.retry &&
          error.cause is! PinnedIdentityMismatch) {
        _nextLocalProbe = DateTime.now().add(const Duration(seconds: 12));
        _show(AccessPath.remoteConnecting);
        return _route(path, query, body, authorized, read, revision,
            renew: false, localHeaders: localHeaders);
      }
      _nextRemoteAttempt = DateTime.now().add(const Duration(seconds: 4));
      markUnreachable();
      if (!error.retry || error.cause is PinnedIdentityMismatch)
        throw error.cause;
      if (localFailure is PinnedIdentityMismatch) throw localFailure;
      throw error.cause;
    }
  }
}

class _ConnectionReplaced implements Exception {
  const _ConnectionReplaced();
}

class _RequestFailed implements Exception {
  const _RequestFailed(this.cause, {required this.retry});
  final Object cause;
  final bool retry;
}

bool _networkFailure(Object error) =>
    error is IOException || error is TimeoutException;

class _PinnedHttp {
  _PinnedHttp(this.pin, this.base)
      : _client =
            HttpClient(context: SecurityContext(withTrustedRoots: false)) {
    _client.connectionTimeout = const Duration(seconds: 3);
    _client.findProxy = (_) => 'DIRECT';
    // This context has no default trust roots. Only the exact paired certificate
    // can finish TLS, including when the Iroh listener uses a new local port.
    _client.badCertificateCallback = (certificate, host, port) {
      final now = DateTime.now();
      final matches = host == base.host &&
          port == base.port &&
          !certificate.startValidity.isAfter(now) &&
          certificate.endValidity.isAfter(now) &&
          sha256.convert(certificate.der).toString() == pin;
      if (!matches) _identityRejections++;
      return matches;
    };
  }

  final String pin;
  final Uri base;
  final HttpClient _client;
  int _identityRejections = 0;

  void close() => _client.close(force: true);

  Future<T> request<T>(
    String path,
    Map<String, String>? query,
    Json? body,
    String? bearer,
    Future<T> Function(HttpClientResponse) read,
    void Function() onResponse, {
    Map<String, String> extraHeaders = const {},
    Duration responseTimeout = const Duration(seconds: 10),
  }) async {
    final url = base.replace(path: path, queryParameters: query);
    final rejectionsAtStart = _identityRejections;
    HttpClientRequest? request;
    HttpClientResponse? response;
    try {
      request = await _client
          .openUrl(body == null ? 'GET' : 'POST', url)
          .timeout(const Duration(seconds: 4));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (bearer != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      }
      extraHeaders.forEach(request.headers.set);
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        request.headers.contentType = ContentType.json;
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      response = await request.close().timeout(responseTimeout);
      try {
        final result = await read(response);
        onResponse();
        return result;
      } catch (error) {
        if (!_networkFailure(error)) onResponse();
        rethrow;
      }
    } catch (error) {
      request?.abort();
      if (!_networkFailure(error)) rethrow;
      // A pairing code or an unbind may already have been consumed once POST
      // begins. Let the user retry explicitly if its result was interrupted.
      throw _RequestFailed(
        error is HandshakeException && rejectionsAtStart != _identityRejections
            ? const PinnedIdentityMismatch()
            : error,
        retry: request == null ||
            body == null && (response == null || response.statusCode == 200),
      );
    }
  }
}

class _RemoteAccess {
  _RemoteAccess(
    IrohTransport transport,
    IrohPeer peer,
    this.pin, {
    required bool relayOnly,
  }) : tunnel = IrohTunnel(transport, peer, relayOnly: relayOnly);

  final IrohTunnel tunnel;
  final String pin;
  _PinnedHttp? _client;
  int _active = 0;
  bool _retired = false;
  bool _aborted = false;
  bool verified = false;

  void retire({required bool force}) {
    _retired = true;
    _aborted |= force;
    if (force || _active == 0) {
      _client?.close();
      tunnel.close();
    }
  }

  Future<T> request<T>(
    String path,
    Map<String, String>? query,
    Json? body,
    String? bearer,
    Future<T> Function(HttpClientResponse) read,
    void Function() onResponse, {
    Map<String, String> extraHeaders = const {},
    Duration responseTimeout = const Duration(seconds: 10),
  }) async {
    _active++;
    try {
      final int port;
      try {
        port = await tunnel.port(const Duration(seconds: 18));
        if (_aborted) throw const _ConnectionReplaced();
      } catch (error) {
        throw _RequestFailed(error, retry: true);
      }
      final client = _client ??= _PinnedHttp(
        pin,
        Uri(scheme: 'https', host: '127.0.0.1', port: port),
      );
      return await client.request(path, query, body, bearer, read, onResponse,
          extraHeaders: extraHeaders, responseTimeout: responseTimeout);
    } finally {
      _active--;
      if (_retired) retire(force: false);
    }
  }
}
