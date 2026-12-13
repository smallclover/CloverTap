part of 'monitor.dart';

class PinnedIdentityMismatch extends HandshakeException {
  const PinnedIdentityMismatch()
      : super('The pinned device identity was rejected');
}

class PairingIdentityUnavailable implements Exception {
  const PairingIdentityUnavailable();
}

enum AccessPath {
  connecting(MobileCopy.connecting),
  lan(MobileCopy.lan),
  remoteConnecting(MobileCopy.connectingRemotely),
  remote(MobileCopy.remote),
  remoteDirect(MobileCopy.remoteDirect),
  remoteRelay(MobileCopy.remoteRelay),
  offline(MobileCopy.disconnected);

  const AccessPath(this._copy);
  final MobileCopy _copy;
  String get label => _copy.current;
  bool get isRemote => this == remote || this == remoteDirect || this == remoteRelay;
}

enum RemoteTest { disabled, automatic, relayOnly }

class MonitorApi {
  MonitorApi(Pairing pairing, {IrohTransport transport = const NativeIroh()})
      : _pairing = pairing,
        _transport = transport;

  Pairing _pairing;
  Pairing get pairing => _pairing;
  final IrohTransport _transport;
  _PinnedHttp? _local;
  Future<_PinnedHttp?>? _lanSelection;
  _RemoteAccess? _remote;
  DateTime? _nextLocalProbe, _nextRemoteAttempt;
  int _revision = 0;
  bool _closed = false, _usingRemote = false, _cellularOnly = false;
  bool _remoteInviteUsed = false;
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

  void learnLan(List<Uri>? urls) {
    if (_closed || urls == null || listEquals(pairing.lanUrls, urls) ||
        urls.isEmpty && pairing.iroh == null) return;
    _pairing = pairing.withLanUrls(urls);
    _lanSelection = null;
    final local = _local;
    if (local != null && !urls.contains(local.base)) {
      _replaceLocal();
      if (_access == AccessPath.lan) _show(AccessPath.connecting);
    }
    _nextLocalProbe = null;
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

  void networkChanged({bool? cellularOnly}) {
    if (_closed) return;
    _cellularOnly = cellularOnly ?? _cellularOnly;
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
    _replaceLocal();
    _dropRemote(force: true);
    onAccessChanged = null;
  }

  void _replaceLocal() {
    _lanSelection = null;
    _local?.close();
    _local = null;
  }

  List<Uri> get _lanCandidates => [
        for (final url in _cellularOnly ? const <Uri>[] : pairing.lanUrls)
          if (!Platform.isAndroid || InternetAddress.tryParse(url.host)?.isLoopback != true)
            url,
      ];

  Future<_PinnedHttp?> _selectLan({Uri? excluding}) async {
    if (_closed) return null;
    if (_local case final local? when local.base != excluding) return local;
    if (_lanSelection case final pending?) return pending;
    final urls = _lanCandidates.where((url) => url != excluding).toList();
    if (urls.isEmpty) return null;
    final pin = pairing.pin;
    if (urls.length == 1) return _local = _PinnedHttp(pin, urls.single);

    // Probe only TLS. Wait for an exact pin on one address before sending HTTP.
    final ready = Completer<Uri>();
    Object? lastFailure;
    var remaining = urls.length;
    Future<void> probe(Uri url, int order) async {
      if (order != 0) await Future<void>.delayed(Duration(milliseconds: order * 65));
      if (ready.isCompleted || _closed) return;
      try {
        await _PinnedHttp.probe(pin, url);
        if (!ready.isCompleted) ready.complete(url);
      } catch (error) {
        if (lastFailure is! PinnedIdentityMismatch) lastFailure = error;
        if (--remaining == 0 && !ready.isCompleted) ready.completeError(lastFailure!);
      }
    }
    late final Future<_PinnedHttp?> pending;
    pending = ready.future.timeout(const Duration(milliseconds: 2600)).then((url) {
      if (_closed || !identical(_lanSelection, pending)) {
        throw const _ConnectionReplaced();
      }
      return _local = _PinnedHttp(pin, url);
    });
    _lanSelection = pending;
    for (final (index, url) in urls.indexed) {
      unawaited(probe(url, index));
    }
    try {
      return await pending;
    } finally {
      if (identical(_lanSelection, pending)) _lanSelection = null;
    }
  }

  Future<T> _lanRequest<T>(
    String path,
    Map<String, String>? query,
    Json? body,
    String? bearer,
    Future<T> Function(HttpClientResponse) read,
    void Function() onResponse, {
    required bool Function() current,
    required Duration responseTimeout,
    Map<String, String> headers = const {},
    bool retryPairing = false,
  }) async {
    Uri? failed;
    Object? firstFailure;
    for (var attempt = 0; attempt < 2; attempt++) {
      final local = await _selectLan(excluding: failed);
      if (!current()) throw const _ConnectionReplaced();
      if (local == null) {
        throw firstFailure ?? const SocketException('No reachable LAN address');
      }
      try {
        return await local.request(path, query, body, bearer, read, () {
          if (current() && identical(_local, local)) onResponse();
        }, extraHeaders: headers, responseTimeout: responseTimeout);
      } on _RequestFailed catch (error) {
        if (!current()) throw const _ConnectionReplaced();
        if ((!retryPairing && !error.retry) || body != null && !retryPairing) rethrow;
        if (attempt == 1) rethrow;
        firstFailure = error;
        failed = local.base;
        if (identical(_local, local)) _replaceLocal();
      }
    }
    throw firstFailure!;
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
        _show(remote.verified ? AccessPath.remote : AccessPath.remoteConnecting);
    }
  }

  static Future<Json> pairingBody(Pairing invite) async {
    try {
      final proof = await const MethodChannel('clovertap/pairing')
          .invokeMapMethod<String, String>('sign', {
        'pin': invite.pin,
        'code': invite.key,
      });
      if (proof == null ||
          proof['pairPublicKey']?.isNotEmpty != true ||
          proof['pairSignature']?.isNotEmpty != true) {
        throw const PairingIdentityUnavailable();
      }
      return {
        'code': invite.key,
        'pairPublicKey': proof['pairPublicKey'],
        'pairSignature': proof['pairSignature'],
        if (proof['deviceName'] case final name?) 'deviceName': name,
      };
    } on PlatformException {
      throw const PairingIdentityUnavailable();
    } on MissingPluginException {
      throw const PairingIdentityUnavailable();
    }
  }

  Future<(Json, DeviceChannel)> redeemInvitation(Json body) async {
    if (pairing.remoteInvitation) {
      return (await redeemRemoteInvitation(body: body), DeviceChannel.remote);
    }
    if (!pairing.unifiedInvitation) {
      return (await fetch('/v2/pair', body: body, authorized: false), DeviceChannel.lan);
    }
    return _redeemUnified(body).timeout(const Duration(seconds: 34));
  }

  Future<(Json, DeviceChannel)> _redeemUnified(Json body) async {
    Object? lanFailure;
    if (_lanCandidates.isNotEmpty) {
      try {
        final response = await _lanRequest('/v2/pair', null, body, null, _readJson, () {
          _show(AccessPath.lan);
        }, current: () => !_closed, responseTimeout: const Duration(seconds: 4),
            retryPairing: true);
        return (response, DeviceChannel.lan);
      } on _RequestFailed catch (error) {
        lanFailure = error.cause;
      } on IOException catch (error) {
        lanFailure = error;
      } on TimeoutException catch (error) {
        lanFailure = error;
      }
    }
    if (_closed) throw const _ConnectionReplaced();
    if (pairing.iroh == null) {
      throw lanFailure ?? const SocketException('No reachable pairing address');
    }
    final response = await _pairRemotely(body);
    return (response, DeviceChannel.remote);
  }

  Future<Json> redeemRemoteInvitation({required Json body}) async {
    if (!pairing.remoteInvitation || _remoteInviteUsed) {
      throw StateError('Remote invitation is unavailable');
    }
    return _pairRemotely(body);
  }

  Future<Json> _pairRemotely(Json body) async {
    final peer = pairing.iroh;
    if (_closed || peer == null || _remoteInviteUsed) {
      throw StateError('Remote invitation is unavailable');
    }
    _remoteInviteUsed = true;
    final remote = _remote = _RemoteAccess(_transport, peer, pairing.pin, relayOnly: false);
    _usingRemote = true;
    _show(AccessPath.remoteConnecting);
    try {
      return await remote.request('/v2/pair', null, body, null, _readJson, () {
        remote.verified = true;
        refreshPath();
      });
    } on _RequestFailed catch (error) {
      throw RemotePairingError(error.cause);
    } catch (error) {
      throw RemotePairingError(error);
    }
  }

  void adoptPairing(Pairing credential, DeviceChannel channel) {
    if (_closed || credential.pin != pairing.pin ||
        credential.unifiedInvitation || credential.remoteInvitation) {
      throw StateError('Credential does not match the invitation');
    }
    _pairing = credential;
    _firstReadRemote = channel == DeviceChannel.remote;
    if (_local case final local? when !credential.lanUrls.contains(local.base)) {
      _replaceLocal();
    }
  }

  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) =>
      _request(path, query, body, authorized, _readJson);

  Future<Json> unbind() async {
    const path = '/v2/device/unbind';
    refreshPath();
    final remote = _remote;
    if (remote != null && _usingRemote && remote.verified &&
        access.isRemote) {
      try {
        return await remote.request(path, null, {}, pairing.key, _readJson, () {});
      } on _RequestFailed catch (error) {
        throw error.cause;
      }
    }
    if (testingRemote || _usingRemote) {
      throw const ApiError(409, 'followup_state_changed');
    }
    return fetch(path, body: {});
  }

  Future<Json> sendFollowup(
    String path,
    String requestId,
    String text, {
    bool checkQueue = false,
    bool safeMode = false,
    bool taskMode = false,
    String? interactionMode,
  }) async {
    refreshPath();
    final remotePath = access.isRemote;
    final responseTimeout = checkQueue
        ? const Duration(seconds: 10)
        : taskMode
            ? const Duration(seconds: 65)
            : safeMode || remotePath
                ? const Duration(seconds: 140)
                : const Duration(seconds: 10);
    final headers = {
      'X-CloverTap-Followup-Queue': '1',
      if (taskMode) 'X-CloverTap-Codex-Task': '1',
      if (interactionMode != null) 'X-CloverTap-Codex-Interaction': interactionMode,
      if (checkQueue) 'X-CloverTap-Followup-Queue-Status': '1',
    };
    final body = {
      'requestId': requestId,
      'text': text,
      if (checkQueue) 'checkOnly': true,
    };
    return _postCodex(path, 'followups', body, headers, responseTimeout, 202, checkOnly: checkQueue);
  }

  Future<Json> answerCodexInteraction(String path, Json answer) =>
      _postCodex(path, 'interactions', answer, const {}, const Duration(seconds: 12), 200);

  Future<Json> _postCodex(String path, String suffix, Json body,
      Map<String, String> headers, Duration responseTimeout, int expectedStatus,
      {bool checkOnly = false}) async {
    refreshPath();
    if (!(access == AccessPath.lan || access.isRemote) ||
        !RegExp(r'^/v2/sessions/codex/[A-Za-z0-9_-]{1,128}/[A-Za-z0-9_-]{1,128}$')
            .hasMatch(path)) {
      throw const ApiError(409, 'followup_state_changed');
    }
    final route = followupRoute;
    final Json metadata;
    try {
      metadata = await fetch('/v2/device');
    } on ApiError catch (error) {
      if (error.code == 'access_revoked') {
        throw const ApiError(403, 'followup_not_authorized');
      }
      rethrow;
    }
    final info = metadata['device'];
    final policy = info is Json ? DeviceAccessPolicy.parse(info['accessPolicy']) : null;
    final expectedChannel = access == AccessPath.lan ? DeviceChannel.lan : DeviceChannel.remote;
    if (!identical(route, followupRouteFor(metadata)) ||
        !identical(route, followupRoute) || policy?.channel != expectedChannel) {
      throw const ApiError(409, 'followup_state_changed');
    }
    if (policy!.permission == DevicePermission.none) {
      throw const ApiError(403, 'access_revoked');
    }
    if (!checkOnly) {
      final capability = suffix == 'interactions' || headers.containsKey('X-CloverTap-Codex-Interaction')
          ? 'codexInteractive' : 'followup';
      final tools = info['tools'];
      final codex = tools is List
          ? tools.whereType<Json>().where((tool) => tool['id'] == 'codex').firstOrNull
          : null;
      final capabilities = codex?['capabilities'];
      if (policy.permission != DevicePermission.readWrite ||
          capabilities is! Json || capabilities[capability] != true ||
          headers.containsKey('X-CloverTap-Codex-Task') &&
              capabilities['codexTaskFollowup'] != true ||
          headers['X-CloverTap-Codex-Interaction'] == 'auto' &&
              capabilities['codexAutomaticFollowup'] != true) {
        throw const ApiError(403, 'followup_not_authorized');
      }
    }
    final remotePath = access.isRemote;
    Future<Json> read(HttpClientResponse response) =>
        _readJson(response, expectedStatus: expectedStatus);
    if (!testingRemote && access == AccessPath.lan) {
      final local = _local;
      if (local == null) throw const ApiError(409, 'followup_state_changed');
      try {
        return await local.request('$path/$suffix', null, body, pairing.key, read, () {},
            extraHeaders: headers, responseTimeout: responseTimeout);
      } on _RequestFailed catch (error) {
        throw error.cause;
      }
    }
    final remote = _remote;
    if (_closed ||
        pairing.remoteInvitation ||
        !_usingRemote ||
        remote == null ||
        !remote.verified ||
        !remotePath) {
      throw const ApiError(409, 'followup_state_changed');
    }
    // A write uses the existing pinned connection. Reads own reconnect and
    // fallback, so a dropped receipt can only be checked by request ID.
    try {
      return await remote.request(
        '$path/$suffix',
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
    if (pairing.remoteInvitation || pairing.unifiedInvitation)
      throw StateError('Pairing invitations must be redeemed first');
    final readStamp = authenticatedReads;
    void markMetadata(T value, Object? route) {
      if (authorized && value is Json &&
          (path == '/v2/sessions' || path == '/v2/device')) {
        if (route == null || !identical(route, _followupRoute)) {
          throw const _ConnectionReplaced();
        }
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
    final watch = path == '/v2/device' && query?.containsKey('watch') == true;
    final firstReadRemote = body == null && _firstReadRemote;
    if (firstReadRemote) {
      _firstReadRemote = false;
      _nextLocalProbe = now.add(const Duration(seconds: 12));
    }
    final mayUseLocal = _lanCandidates.isNotEmpty &&
        !testingRemote &&
        !firstReadRemote &&
        (body != null ||
            !_usingRemote ||
            !watch && (probe == null || !now.isBefore(probe)));
    Object? localFailure;
    if (mayUseLocal) {
      _nextLocalProbe = now.add(const Duration(seconds: 12));
      try {
        Object? route;
        final value = await _lanRequest(path, query, body, bearer, read, () {
          if (authorized && body == null) _authenticatedReads++;
          _usingRemote = false;
          _nextRemoteAttempt = null;
          _dropRemote();
          _show(AccessPath.lan);
          route = _followupRoute;
        }, current: current, headers: localHeaders, responseTimeout: responseTimeout);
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
      } on IOException catch (error) {
        if (!current()) throw const _ConnectionReplaced();
        localFailure = error;
      } on TimeoutException catch (error) {
        if (!current()) throw const _ConnectionReplaced();
        localFailure = error;
      }
    }

    // Mutations outside invitation redemption never switch routes.
    if (body != null) {
      throw localFailure ?? const ApiError(405, 'iroh_read_only');
    }
    if (watch && (!_usingRemote || _remote?.verified != true)) {
      throw localFailure ?? const SocketException('Device connection closed');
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
          if (_access.isRemote) route = _followupRoute;
        }
      });
      if (!current()) throw const _ConnectionReplaced();
      markMetadata(value, route);
      return value;
    } on ApiError {
      if (!current() || !identical(_remote, access)) {
        throw const _ConnectionReplaced();
      }
      rethrow;
    } on _RequestFailed catch (error) {
      if (!current()) throw const _ConnectionReplaced();
      if (!identical(_remote, access)) {
        if (!watch && renew && error.retry) {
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
      if (!watch && renew &&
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
      final matches = host == base.host && port == base.port && _matchesPin(certificate, pin);
      if (!matches) _identityRejections++;
      return matches;
    };
  }

  static bool _matchesPin(X509Certificate certificate, String pin) {
    final now = DateTime.now();
    return !certificate.startValidity.isAfter(now) &&
        certificate.endValidity.isAfter(now) &&
        sha256.convert(certificate.der).toString() == pin;
  }

  static Future<void> probe(String pin, Uri url) async {
    var rejected = false;
    var timedOut = false;
    try {
      final connecting = SecureSocket.connect(url.host, url.port,
          timeout: const Duration(milliseconds: 1900),
          context: SecurityContext(withTrustedRoots: false),
          onBadCertificate: (certificate) {
        final valid = _matchesPin(certificate, pin);
        rejected = !valid;
        return valid;
      }).then((socket) {
        if (timedOut) socket.destroy();
        return socket;
      });
      final socket = await connecting.timeout(const Duration(milliseconds: 2050),
          onTimeout: () {
        timedOut = true;
        throw TimeoutException('LAN TLS probe timed out');
      });
      socket.destroy();
    } on HandshakeException {
      if (rejected) throw const PinnedIdentityMismatch();
      rethrow;
    }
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
