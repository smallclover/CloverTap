import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef Json = Map<String, dynamic>;
List<Json> rows(dynamic value) =>
    value is List ? value.whereType<Json>().toList() : [];

class DesktopBridge {
  DesktopBridge({this.programDirectory});
  final Directory? programDirectory;
  Process? _process;
  Socket? _wire;
  final _pending = <int, Completer<dynamic>>{};
  int _counter = 0;

  Future<void> open(List<String> args) async {
    final root = programDirectory ?? File(Platform.resolvedExecutable).parent;
    final exe = File('${root.path}/libexec/CloverTapBridge.exe');
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final ready = Completer<Socket>();
    final random = Random.secure();
    final nonce = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final candidates = <Socket>{};
    listener.listen((socket) {
      if (ready.isCompleted || candidates.length >= 8) {
        socket.destroy();
        return;
      }
      candidates.add(socket);
      var authenticated = false;
      final timer = Timer(const Duration(seconds: 2), () {
        if (!authenticated) socket.destroy();
      });
      var first = <int>[];
      final incoming = StreamController<List<int>>();
      incoming.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              try {
                final msg = jsonDecode(line) as Json;
                final pending = _pending.remove(msg['id']);
                if (msg['error'] is String) {
                  pending?.completeError(StateError(msg['error']));
                } else {
                  pending?.complete(msg['data']);
                }
              } catch (_) {
                socket.destroy();
              }
            },
            onError: (_) {
              socket.destroy();
            },
          );
      socket.listen(
        (bytes) {
          if (authenticated) {
            incoming.add(bytes);
            return;
          }
          final end = bytes.indexOf(10);
          if (first.length + (end < 0 ? bytes.length : end) > 65) {
            socket.destroy();
            return;
          }
          first.addAll(end < 0 ? bytes : bytes.sublist(0, end));
          if (end < 0) return;
          if (first.isNotEmpty && first.last == 13) first.removeLast();
          if (ready.isCompleted || String.fromCharCodes(first) != nonce) {
            socket.destroy();
            return;
          }
          authenticated = true;
          first = [];
          timer.cancel();
          candidates.remove(socket);
          _wire = socket;
          ready.complete(socket);
          if (end + 1 < bytes.length) incoming.add(bytes.sublist(end + 1));
        },
        onError: (_) {
          socket.destroy();
        },
        onDone: () {
          timer.cancel();
          candidates.remove(socket);
          incoming.close();
          if (identical(_wire, socket)) disconnected();
        },
        cancelOnError: true,
      );
    });
    try {
      final process = await Process.start(
        exe.path,
        [...args, '--socket-control'],
        workingDirectory: root.path,
        environment: {'CLOVERTAP_DESKTOP_OWNER_PID': pid.toString()},
      );
      _process = process;
      process.stderr.drain<void>();
      process.stdout.drain<void>();
      unawaited(
        process.exitCode.then((_) {
          if (!ready.isCompleted) ready.completeError(StateError('本机管理器启动失败。'));
          if (identical(process, _process)) {
            _process = null;
            disconnected();
          }
        }),
      );
      process.stdin.writeln(
        jsonEncode({'port': listener.port, 'nonce': nonce}),
      );
      await process.stdin.close();
      await ready.future.timeout(const Duration(seconds: 8));
    } catch (_) {
      _process?.kill();
      rethrow;
    } finally {
      await listener.close();
      for (final client in candidates.toList()) {
        client.destroy();
      }
    }
  }

  void disconnected() {
    _wire?.destroy();
    _wire = null;
    for (final request in _pending.values) {
      request.completeError(StateError('本机服务管理器已断开。'));
    }
    _pending.clear();
  }

  Future<dynamic> call(String operation, [Json values = const {}]) async {
    final wire = _wire;
    if (wire == null) throw StateError('本机服务管理器未启动。');
    final id = ++_counter;
    final pending = _pending[id] = Completer<dynamic>();
    try {
      wire.add(
        utf8.encode('${jsonEncode({'op': operation, 'id': id, ...values})}\n'),
      );
      return await pending.future.timeout(
        operation == 'addProject' || operation == 'pickHome'
            ? const Duration(minutes: 30)
            : operation == 'preview' ||
                  operation == 'discover' ||
                  operation == 'identifyTool' ||
                  operation == 'configureTool' ||
                  operation == 'test'
            ? const Duration(seconds: 40)
            : const Duration(seconds: 18),
      );
    } finally {
      _pending.remove(id);
    }
  }

  Future<void> close() async {
    final p = _process;
    if (p == null) return;
    final wire = _wire;
    if (wire != null) {
      wire.add(
        utf8.encode('${jsonEncode({'op': 'quit', 'id': ++_counter})}\n'),
      );
      await wire.flush();
      await wire.close();
    }
    await p.exitCode.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        p.kill();
        return -1;
      },
    );
  }
}
