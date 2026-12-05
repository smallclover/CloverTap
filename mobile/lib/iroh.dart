import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

class IrohPeer {
  const IrohPeer(this.endpointId, this.relayUrl, {this.customRelay = false});

  static IrohPeer? from(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final id = value['endpointId'];
    if (id is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(id))
      return null;
    final relay = value['relayUrl'];
    final marker = value['customRelay'];
    if (value.containsKey('customRelay') && marker is! bool) return null;
    final custom = marker == true;
    if (relay == null) return custom ? null : IrohPeer(id.toLowerCase(), null);
    final url =
        relay is String && relay.length <= 2048 ? Uri.tryParse(relay) : null;
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        (url.hasPort && (url.port < 1 || url.port > 65535))) {
      return custom ? null : IrohPeer(id.toLowerCase(), null);
    }
    if (custom &&
        ((relay as String).length > 240 ||
            !_httpsOrigin.hasMatch(relay) ||
            InternetAddress.tryParse(url.host) != null)) {
      return null;
    }
    return IrohPeer(id.toLowerCase(), url, customRelay: custom);
  }

  static IrohPeer? fromDevice(Object? value) {
    final peer = from(value);
    if (peer == null &&
        value is Map<String, dynamic> &&
        value.containsKey('customRelay')) {
      throw const FormatException('电脑返回的中继地址格式不正确');
    }
    return peer;
  }

  static const _dnsLabel = r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?';
  static final _httpsOrigin = RegExp(
    '^https://$_dnsLabel(?:\\.$_dnsLabel)*\\.?(?::[1-9][0-9]{0,4})?/?\$',
    caseSensitive: false,
  );

  final String endpointId;
  final Uri? relayUrl;
  final bool customRelay;

  Map<String, Object> toJson() => {
        'endpointId': endpointId,
        if (relayUrl != null) 'relayUrl': relayUrl.toString(),
        if (customRelay) 'customRelay': true,
      };

  @override
  bool operator ==(Object other) =>
      other is IrohPeer &&
      endpointId == other.endpointId &&
      relayUrl == other.relayUrl &&
      customRelay == other.customRelay;

  @override
  int get hashCode => Object.hash(endpointId, relayUrl, customRelay);
}

enum IrohPath { unknown, direct, relay, disconnected }

abstract interface class IrohTransport {
  Future<int> open(IrohPeer peer, {required bool relayOnly});
  IrohPath path(int port);
  void close(int port);
}

class NativeIroh implements IrohTransport {
  const NativeIroh();

  @override
  Future<int> open(IrohPeer peer, {required bool relayOnly}) =>
      Isolate.run(() => _openNative(peer, relayOnly));

  @override
  IrohPath path(int port) => switch (_IrohLibrary.instance?.path(port)) {
        1 => IrohPath.direct,
        2 => IrohPath.relay,
        3 => IrohPath.disconnected,
        _ => IrohPath.unknown,
      };

  @override
  void close(int port) => _IrohLibrary.instance?.close(port);
}

int _openNative(IrohPeer peer, bool relayOnly) {
  final library = _IrohLibrary.instance;
  if (library == null) return 0;
  return using(
    (arena) => library.open(
      peer.endpointId.toNativeUtf8(allocator: arena),
      peer.relayUrl?.toString().toNativeUtf8(allocator: arena) ?? nullptr,
      (relayOnly ? 1 : 0) | (peer.customRelay ? 2 : 0),
    ),
  );
}

class _IrohLibrary {
  _IrohLibrary(DynamicLibrary library)
      : open = library.lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
            int Function(
                Pointer<Utf8>, Pointer<Utf8>, int)>('clover_iroh_open'),
        path = library.lookupFunction<Int32 Function(Int32), int Function(int)>(
          'clover_iroh_path',
        ),
        close =
            library.lookupFunction<Void Function(Int32), void Function(int)>(
          'clover_iroh_close',
        );

  static final instance = _load();

  static _IrohLibrary? _load() {
    if (!Platform.isAndroid) return null;
    try {
      return _IrohLibrary(DynamicLibrary.open('libclover_iroh.so'));
    } on ArgumentError {
      return null;
    }
  }

  final int Function(Pointer<Utf8>, Pointer<Utf8>, int) open;
  final int Function(int) path;
  final void Function(int) close;
}

class IrohTunnel {
  IrohTunnel(this._native, this.peer, {this.relayOnly = false});

  final IrohTransport _native;
  final IrohPeer peer;
  final bool relayOnly;
  Completer<int>? _opening;
  int? _port;
  bool _closed = false;

  IrohPath get path => _port == null ? IrohPath.unknown : _native.path(_port!);

  Future<int> port(Duration timeout) {
    if (_closed) throw const SocketException('Iroh tunnel closed');
    final ready = _port;
    if (ready != null) return Future.value(ready);
    final pending = _opening;
    final opening = pending ?? Completer<int>();
    if (pending == null) {
      _opening = opening;
      unawaited(_open(opening));
    }
    return opening.future.timeout(
      timeout,
      onTimeout: () {
        close();
        throw TimeoutException('Iroh connection timed out');
      },
    );
  }

  Future<void> _open(Completer<int> opening) async {
    try {
      final port = await _native.open(peer, relayOnly: relayOnly);
      if (port <= 0 || port > 65535) {
        throw const SocketException('Iroh connection unavailable');
      }
      if (_closed) {
        _native.close(port);
      } else {
        _port = port;
        opening.complete(port);
      }
    } catch (error, stack) {
      if (!opening.isCompleted) opening.completeError(error, stack);
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    final opening = _opening;
    if (opening != null && !opening.isCompleted) {
      opening.completeError(const SocketException('Iroh tunnel closed'));
    }
    final port = _port;
    _port = null;
    if (port != null) _native.close(port);
  }
}
