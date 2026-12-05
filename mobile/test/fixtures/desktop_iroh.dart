import 'dart:ffi';
import 'dart:isolate';

import 'package:agent_monitor/iroh.dart';
import 'package:ffi/ffi.dart';

// The built Windows test library exposes the same C ABI as Android's .so.
class DesktopIroh implements IrohTransport {
  DesktopIroh(this.library);
  final String library;

  @override
  Future<int> open(IrohPeer peer, {required bool relayOnly}) {
    final dll = library;
    return Isolate.run(() {
      final open = DynamicLibrary.open(dll).lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
          int Function(Pointer<Utf8>, Pointer<Utf8>, int)>('clover_iroh_open');
      return using((arena) => open(
          peer.endpointId.toNativeUtf8(allocator: arena),
          peer.relayUrl?.toString().toNativeUtf8(allocator: arena) ?? nullptr,
          (relayOnly ? 1 : 0) | (peer.customRelay ? 2 : 0)));
    });
  }

  @override
  IrohPath path(int port) {
    final query = DynamicLibrary.open(library)
        .lookupFunction<Int32 Function(Int32), int Function(int)>(
            'clover_iroh_path');
    return IrohPath.values[query(port)];
  }

  @override
  void close(int port) => DynamicLibrary.open(library)
      .lookupFunction<Void Function(Int32), void Function(int)>(
          'clover_iroh_close')(port);
}
