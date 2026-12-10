import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

typedef _Json = Map<String, dynamic>;

/// Locally read content only. The directory is private to the application and
/// may be reclaimed by Android; the authorized server remains authoritative.
class SessionCache {
  SessionCache({
    Future<Directory> Function()? directory,
    this.maxBytes = 24 * 1024 * 1024,
    this.maxEntryBytes = 3 * 1024 * 1024,
  }) : _directory = directory ?? getApplicationCacheDirectory;

  static final instance = SessionCache();
  final Future<Directory> Function() _directory;
  final int maxBytes, maxEntryBytes;
  final _cleared = StreamController<String?>.broadcast(sync: true);
  Stream<String?> get cleared => _cleared.stream;
  final _hosts = <String, int>{};
  int _generation = 0;
  Future<void> _queue = Future.value();
  final _lastLists = <String, String>{};
  final _recent = <String, int>{};
  static const thumbnailLimit = 512 * 1024;
  (int, int) stamp(String host) => (_generation, _hosts[host] ?? 0);

  String _hash(String text) =>
      base64Url.encode(sha256.convert(utf8.encode(text)).bytes.sublist(0, 24));
  String _dir(String host) => _hash(host);
  String _page(String host, String tool, String project, String id) =>
      '${_dir(host)}/${_hash(tool)}/${_hash(project)}/${_hash(id)}.json';

  Future<T> _run<T>(
    T fallback,
    Future<T> Function(Directory root) work, {
    bool reportFailure = false,
  }) {
    final result = _queue.then((_) async {
      try {
        final parent = await _directory();
        return await work(Directory('${parent.path}/clovertap_sessions_v1'));
      } catch (_) {
        if (reportFailure) rethrow;
        // An OS eviction, full disk, interrupted write or unavailable plugin
        // must never break the online reader.
        return fallback;
      }
    });
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<_Json?> _read(String name) => _run(null, (root) async {
        final file = File('${root.path}/$name');
        if (!await file.exists()) return null;
        try {
          if (await file.length() > maxEntryBytes)
            throw const FormatException();
          final value = jsonDecode(await file.readAsString()) as _Json;
          if (value['v'] != 1) throw const FormatException();
          await _touch(file);
          return value;
        } catch (_) {
          if (await file.exists()) await file.delete();
          return null;
        }
      });

  Future<List<_Json>> list(String host) async {
    final values = await Future.wait([
      _read('${_dir(host)}/recent.json'),
      _read('${_dir(host)}/opened.json')
    ]);
    final unique = <String, _Json>{};
    for (final value in values) {
      final rows = value?['sessions'];
      if (rows is List) {
        for (final row in rows.whereType<_Json>()) {
          unique.putIfAbsent(_sessionKey(row), () => row);
        }
      }
    }
    return unique.values.toList();
  }

  Object? _tool(_Json s) => s['tool'] is _Json ? s['tool']['id'] : 'codex';
  String _sessionKey(_Json s) =>
      jsonEncode([_tool(s), s['projectId'] ?? s['project'], s['id']]);

  Future<void> noteOpen(String host, (int, int) ticket, _Json row) =>
      _run(null, (root) async {
        if (stamp(host) != ticket) return;
        final name = '${_dir(host)}/opened.json';
        final f = File('${root.path}/$name');
        List<_Json> prior = [];
        if (await f.exists() && await f.length() <= maxEntryBytes) {
          try {
            prior = (jsonDecode(await f.readAsString())['sessions'] as List)
                .whereType<_Json>()
                .toList();
          } catch (_) {/* Replace a damaged recent-open index. */}
        }
        final key = _sessionKey(row);
        if (prior.isNotEmpty && jsonEncode(prior.first) == jsonEncode(row))
          return;
        final rows = [
          row,
          ...prior.where((s) => _sessionKey(s) != key).take(39)
        ];
        final bytes = utf8.encode(jsonEncode({'v': 1, 'sessions': rows}));
        if (bytes.length <= maxEntryBytes) await _write(root, name, bytes);
      });

  Future<_Json?> history(String host, String tool, String project, String id) =>
      _read(_page(host, tool, project, id));

  Future<void> _touch(File file) async {
    final now = DateTime.now();
    _recent[file.absolute.uri.toString()] = now.microsecondsSinceEpoch;
    await file.setLastModified(now);
  }

  bool _isPreview(List<int> b) =>
      b.length >= 12 &&
      (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47 ||
          b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff ||
          b[0] == 71 && b[1] == 73 && b[2] == 70 ||
          ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
              ascii.decode(b.sublist(8, 12), allowInvalid: true) == 'WEBP');

  Future<Uint8List?> thumbnail(String host, String tool, String project,
          String id, String attachment, String cursor) =>
      _run(null, (root) async {
        final file = File(
            '${root.path}/${_page(host, tool, project, id)}.${_hash(attachment)}.thumb');
        if (!await file.exists()) return null;
        if (await file.length() > thumbnailLimit + 32) {
          await file.delete();
          return null;
        }
        final data = await file.readAsBytes();
        if (data.length <= 32) {
          await file.delete();
          return null;
        }
        final stamp = sha256.convert(utf8.encode(cursor)).bytes;
        for (var i = 0; i < 32; i++) {
          if (data[i] != stamp[i]) return null;
        }
        final image = Uint8List.sublistView(data, 32);
        if (!_isPreview(image)) {
          await file.delete();
          return null;
        }
        await _touch(file);
        return image;
      });

  Future<void> saveThumbnail(
          String host,
          String tool,
          String project,
          String id,
          String attachment,
          String cursor,
          (int, int) ticket,
          Uint8List bytes) =>
      _run(null, (root) async {
        if (stamp(host) != ticket ||
            bytes.length > thumbnailLimit ||
            !_isPreview(bytes)) return;
        final header = sha256.convert(utf8.encode(cursor)).bytes;
        await _write(
            root,
            '${_page(host, tool, project, id)}.${_hash(attachment)}.thumb',
            [...header, ...bytes]);
      });

  Future<void> _write(Directory root, String name, List<int> data) async {
    if (data.length > maxBytes) return;
    final file = File('${root.path}/$name');
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    try {
      await temp.writeAsBytes(data, flush: true);
      await temp.rename(file.path);
      await _touch(file);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    final entries = <(File, FileStat)>[];
    var used = 0;
    await for (final entry in root.list(recursive: true, followLinks: false)) {
      if (entry is! File) continue;
      final stat = await entry.stat();
      entries.add((entry, stat));
      used += stat.size;
    }
    final live = entries.map((e) => e.$1.absolute.uri.toString()).toSet();
    _recent.removeWhere((k, _) => !live.contains(k));
    if (used <= maxBytes) return;
    int touched((File, FileStat) e) =>
        _recent[e.$1.absolute.uri.toString()] ??
        e.$2.modified.microsecondsSinceEpoch;
    entries.sort((a, b) => touched(a).compareTo(touched(b)));
    for (final entry in entries) {
      if (used <= maxBytes) break;
      await entry.$1.delete();
      used -= entry.$2.size;
      if (entry.$1.path.endsWith('recent.json')) _lastLists.clear();
    }
  }

  Future<void> saveList(String host, (int, int) ticket, List<_Json> sessions) =>
      _run(null, (root) async {
        if (stamp(host) != ticket) return;
        final rows = sessions.take(250).toList();
        List<int> bytes() =>
            utf8.encode(jsonEncode({'v': 1, 'sessions': rows}));
        var data = bytes();
        while (data.length > maxEntryBytes && rows.isNotEmpty) {
          rows.removeRange(rows.length ~/ 2, rows.length);
          data = bytes();
        }
        final digest = sha256.convert(data).toString();
        if (_lastLists[host] == digest) return;
        await _write(root, '${_dir(host)}/recent.json', data);
        _lastLists[host] = digest;
      });

  Future<void> saveHistory(
    String host,
    String tool,
    String project,
    String id,
    (int, int) ticket,
    _Json snapshot,
  ) =>
      _run(null, (root) async {
        if (stamp(host) != ticket) return;
        final data = {'v': 1, ...snapshot};
        var bytes = utf8.encode(jsonEncode(data));
        // Only trim whole leading turns. A truncated message must never be paired
        // with a revision cursor that says the whole message has been received.
        var turns = data['turns'] as List;
        while (bytes.length > maxEntryBytes && turns.length > 1) {
          turns = turns.sublist(turns.length ~/ 2);
          data['turns'] = turns;
          data['hasEarlier'] = true;
          bytes = utf8.encode(jsonEncode(data));
        }
        if (bytes.length <= maxEntryBytes) {
          await _write(root, _page(host, tool, project, id), bytes);
        }
      });

  Future<void> forgetHistory(
    String host,
    String tool,
    String project,
    String id,
  ) =>
      _run(null, (root) async {
        final file = File('${root.path}/${_page(host, tool, project, id)}');
        if (await file.exists()) await file.delete();
        if (await file.parent.exists()) {
          final prefix = file.uri.pathSegments.last + '.';
          await for (final entry in file.parent.list(followLinks: false)) {
            if (entry is File &&
                entry.uri.pathSegments.last.startsWith(prefix) &&
                entry.path.endsWith('.thumb')) await entry.delete();
          }
        }
        final key = jsonEncode([tool, project, id]);
        await _filterIndexes(root, host, (s) => _sessionKey(s) != key);
      });

  Future<void> _filterIndexes(
      Directory root, String host, bool Function(_Json) allow) async {
    for (final name in ['recent.json', 'opened.json']) {
      final path = '${_dir(host)}/$name';
      final file = File('${root.path}/$path');
      if (!await file.exists()) continue;
      try {
        if (await file.length() > maxEntryBytes) throw const FormatException();
        final value = jsonDecode(await file.readAsString()) as _Json;
        final rows = value['sessions'] as List;
        final accepted = rows.whereType<_Json>().where(allow).toList();
        if (accepted.length == rows.length) continue;
        await _write(root, path,
            utf8.encode(jsonEncode({'v': 1, 'sessions': accepted})));
      } catch (_) {
        if (await file.exists()) await file.delete();
      }
      _lastLists.remove(host);
    }
  }

  Future<void> restrict(String host, Set<String> tools, Set<String> projects,
          {Map<String, Set<String>> toolProjects = const {}}) =>
      _run(null, (root) async {
        final hostDir = Directory('${root.path}/${_dir(host)}');
        if (!await hostDir.exists()) return;
        final allowed = {for (final id in tools) _hash(id): (toolProjects[id] ?? projects).map(_hash).toSet()};
        await for (final tool in hostDir.list(followLinks: false)) {
          if (tool is! Directory) continue;
          final allowedProjects = allowed[tool.uri.pathSegments.where((s) => s.isNotEmpty).last];
          if (allowedProjects == null) {
            await tool.delete(recursive: true);
            continue;
          }
          await for (final project in tool.list(followLinks: false)) {
            if (project is Directory &&
                !allowedProjects.contains(
                  project.uri.pathSegments.where((s) => s.isNotEmpty).last,
                )) {
              await project.delete(recursive: true);
            }
          }
        }
        await _filterIndexes(
            root,
            host,
            (s) =>
                tools.contains(_tool(s)) &&
                (toolProjects[_tool(s)] ?? projects).contains(s['projectId'] ?? s['project']));
      });

  Future<int> usageBytes() => _run(0, (root) async {
        if (!await root.exists()) return 0;
        var size = 0;
        await for (final entry
            in root.list(recursive: true, followLinks: false)) {
          if (entry is File) size += await entry.length();
        }
        return size;
      }, reportFailure: true);

  Future<void> removeDevice(String host, {bool notify = true}) {
    _hosts[host] = (_hosts[host] ?? 0) + 1;
    _lastLists.remove(host);
    if (notify) _cleared.add(host);
    return _run(null, (root) async {
      final dir = Directory('${root.path}/${_dir(host)}');
      if (await dir.exists()) await dir.delete(recursive: true);
    });
  }

  Future<void> clear() {
    _generation++;
    _lastLists.clear();
    _recent.clear();
    return _run(null, (root) async {
      if (await root.exists()) await root.delete(recursive: true);
      _cleared.add(null);
    }, reportFailure: true);
  }
}
