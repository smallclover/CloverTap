import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'monitor.dart';
import 'session_cache.dart';

enum CloverTheme { moe, minimal }

typedef DeviceRoute = ({String host, String? tool});

class SavedDevice {
  const SavedDevice(this.pairing,
      {this.name, this.lastSync, this.lastConnection, this.info});
  factory SavedDevice.from(Json json) => SavedDevice(
        Pairing.parse(jsonEncode(json['pairing']), saved: true),
        name: json['name'] as String?,
        lastSync: DateTime.tryParse(json['lastSync'] as String? ?? ''),
        lastConnection: switch (json['lastConnection']) {
          'online' => Connection.online,
          'offline' => Connection.offline,
          'revoked' => Connection.revoked,
          'identityChanged' => Connection.identityChanged,
          _ => null,
        },
        info: json['device'] is Json
            ? DeviceInfo.from(json['device'] as Json)
            : null,
      );

  final Pairing pairing;
  final String? name;
  final DateTime? lastSync;
  final Connection? lastConnection;
  final DeviceInfo? info;

  Json toJson() => {
        'pairing': jsonDecode(pairing.save()),
        'name': name,
        'lastSync': lastSync?.toIso8601String(),
        if (lastConnection != null) 'lastConnection': lastConnection!.name,
        if (info != null) 'device': info!.toJson(),
      };
}

class DeviceBook extends ChangeNotifier {
  DeviceBook({
    FlutterSecureStorage? storage,
    MonitorApi Function(Pairing)? buildApi,
    SessionCache? cache,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _cache = cache ?? SessionCache.instance,
        _buildApi = buildApi ?? MonitorApi.new;

  static const storageKey = 'clovertap_devices_v3';
  static const legacyKey = 'agent_monitor_pairing_v1';
  static const legacyNameKey = 'clovertap_device_name_v2';
  final FlutterSecureStorage _storage;
  final SessionCache _cache;
  final MonitorApi Function(Pairing) _buildApi;
  final Map<String, Monitor> _devices = {};
  Map<String, SavedDevice> _saved = {};
  Future<void> _pending = Future.value();
  final Set<String> _checkpointing = {};
  CloverTheme _theme = CloverTheme.moe;
  bool _active = true;
  bool _disposed = false;
  bool _restoring = false;

  bool loading = true;
  bool loadFailed = false;
  CloverTheme get theme => _theme;
  List<Monitor> get devices => _devices.values.toList(growable: false);
  Monitor? device(String host) => _devices[host];
  List<Session> recentFor(Monitor device) {
    final ordered = device.sessions.toList()
      ..sort(
        (a, b) => (b.updatedAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.updatedAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
    final seen = <String>{};
    return ordered.where((session) => seen.add(session.key)).toList();
  }

  Future<void> restore() async {
    if (_restoring || _disposed || !loading && !loadFailed) return;
    _restoring = true;
    loading = true;
    loadFailed = false;
    notifyListeners();
    try {
      final raw = await _storage.read(key: storageKey);
      if (_disposed) return;
      if (raw == null) {
        await _migrate();
      } else {
        final data = jsonDecode(raw) as Json;
        final saved = (data['devices'] as List).map(
          (item) => SavedDevice.from(item as Json),
        );
        _saved = {for (final item in saved) item.pairing.pin: item};
        _theme = data['theme'] == CloverTheme.minimal.name
            ? CloverTheme.minimal
            : CloverTheme.moe;
      }
      if (!_disposed) {
        for (final saved in _saved.values) {
          _attach(saved);
        }
      }
    } catch (_) {
      loadFailed = true;
    } finally {
      _restoring = false;
      loading = false;
      if (!_disposed) {
        if (loadFailed) {
          notifyListeners();
        } else {
          _monitorChanged();
        }
      }
    }
  }

  Future<void> _migrate() async {
    final raw = await _storage.read(key: legacyKey);
    if (raw == null) return;
    final pairing = Pairing.parse(raw, saved: true);
    String? name;
    try {
      final oldName =
          jsonDecode(await _storage.read(key: legacyNameKey) ?? '{}') as Json;
      if (oldName['pin'] == pairing.pin) name = oldName['name'] as String?;
    } catch (_) {
      /* Name metadata can be recovered on next sync. */
    }
    if (_disposed) return;
    final migrated = {pairing.pin: SavedDevice(pairing, name: name)};
    await _write(migrated, _theme);
    _saved = migrated;
    // The v3 entry is authoritative even when empty, so a removed host cannot return through migration.
    try {
      await _storage.delete(key: legacyKey);
    } catch (_) {}
    try {
      await _storage.delete(key: legacyNameKey);
    } catch (_) {}
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _pending.then((_) {
      if (_disposed || loading || loadFailed)
        throw StateError('Device preferences unavailable');
      return action();
    });
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _write(
    Map<String, SavedDevice> devices,
    CloverTheme theme,
  ) =>
      _storage.write(
        key: storageKey,
        value: jsonEncode({
          'devices': devices.values.map((item) => item.toJson()).toList(),
          'theme': theme.name,
        }),
      );

  void _attach(
    SavedDevice saved, {
    DeviceInfo? info,
    MonitorApi? connectedApi,
  }) {
    final host = saved.pairing.pin;
    final monitor = _devices.putIfAbsent(
      host,
      () => Monitor(buildApi: _buildApi, cache: _cache, storage: _storage)
        ..addListener(_monitorChanged),
    );
    monitor.attach(
      saved.pairing,
      name: saved.name,
      synced: saved.lastSync,
      lastConnection: saved.lastConnection,
      info: info ?? saved.info,
      connectedApi: connectedApi,
    );
    monitor.foreground(_active);
  }

  Future<Monitor> pair(String input) async =>
      pairInvitation(Pairing.parse(input.trim(), saved: false));

  Future<Monitor> pairInvitation(Pairing invite) => _serialize(() async {
        final api = _buildApi(invite);
        var adopted = false;
        try {
          final remote = invite.remoteInvitation;
          final body = await MonitorApi.pairingBody(invite.key);
          final answer = remote
              ? await api.redeemRemoteInvitation(body: body)
              : await _pairLocal(api, body);
          final info = answer['device'] is Json
              ? DeviceInfo.from(answer['device'] as Json)
              : null;
          if (remote && info == null)
            throw const FormatException('Missing paired device');
          final previous = _saved[invite.pin];
          final pairing = Pairing.parse(
            Pairing(
              invite.base,
              invite.pin,
              answer['token'] as String,
              iroh: remote
                  ? invite.iroh
                  : info?.iroh ?? invite.iroh ?? previous?.pairing.iroh,
            ).save(),
            saved: true,
          );
          if (remote) api.adoptRemotePairing(pairing);
          final entry = SavedDevice(
            pairing,
            name: info?.name ?? previous?.name,
            lastSync: previous?.lastSync,
            lastConnection: switch (previous?.lastConnection) {
              Connection.online => Connection.online,
              Connection.offline => Connection.offline,
              _ => null,
            },
            info: info ?? previous?.info,
          );
          final next = {..._saved, pairing.pin: entry};
          await _write(next, _theme);
          if (_disposed) throw StateError('Device book disposed');
          _saved = next;
          _attach(entry, info: info, connectedApi: remote ? api : null);
          adopted = remote;
          notifyListeners();
          return _devices[pairing.pin]!;
        } catch (error) {
          if (invite.remoteInvitation && error is! RemotePairingError) {
            throw RemotePairingError(error);
          }
          rethrow;
        } finally {
          if (!adopted) api.close();
        }
      });

  Future<Json> _pairLocal(MonitorApi api, Json body) async {
    try {
      return await api.fetch(
        '/v2/pair',
        body: body,
        authorized: false,
      );
    } on ApiError catch (error) {
      if (error.status != 401 && error.status != 404) rethrow;
      return api.fetch('/v1/pair', body: {'code': body['code']}, authorized: false);
    }
  }

  Future<void> remove(String host, {required bool localOnly}) =>
      _serialize(() async {
        final monitor = _devices[host];
        if (monitor == null) return;
        if (!localOnly) await monitor.revoke();
        await monitor.clearFollowupDrafts();
        final next = {..._saved}..remove(host);
        await _write(next, _theme);
        if (_disposed) return;
        _saved = next;
        _devices.remove(host)?.dispose();
        notifyListeners();
        await _cache.removeDevice(host);
      });

  Future<void> setTheme(CloverTheme theme) => _serialize(() async {
        if (_theme == theme) return;
        await _write(_saved, theme);
        _theme = theme;
        if (!_disposed) notifyListeners();
      });

  void _monitorChanged() {
    if (_disposed || loading) return;
    for (final host in _devices.keys) {
      _checkpoint(host);
    }
    notifyListeners();
  }

  void _checkpoint(String host, {bool force = false}) {
    final monitor = _devices[host];
    final current = _saved[host];
    final pairing = monitor?.pairing;
    if (monitor == null ||
        current == null ||
        pairing == null ||
        _checkpointing.contains(host)) return;
    final synced = monitor.lastSync;
    final old = current.lastSync;
    final name = monitor.device?.name ?? current.name;
    final infoChanged = monitor.device != null &&
        jsonEncode(monitor.device!.toJson()) !=
            jsonEncode(current.info?.toJson());
    if (name == current.name &&
        !infoChanged &&
        pairing.iroh == current.pairing.iroh &&
        monitor.lastConfirmedConnection == current.lastConnection &&
        (synced == null ||
            synced == old ||
            (!force &&
                old != null &&
                synced.difference(old) < const Duration(seconds: 30)))) return;
    _checkpointing.add(host);
    var written = false;
    unawaited(
      _serialize(() async {
        final livePairing = monitor.pairing;
        if (_devices[host] != monitor || livePairing == null) return;
        final latest = _saved[host]!;
        final next = {
          ..._saved,
          host: SavedDevice(
            livePairing,
            name: monitor.device?.name ?? latest.name,
            lastSync: monitor.lastSync ?? latest.lastSync,
            lastConnection: monitor.lastConfirmedConnection,
            info: monitor.device ?? latest.info,
          ),
        };
        await _write(next, _theme);
        _saved = next;
        written = true;
      }).catchError((Object _) {}).whenComplete(() {
        _checkpointing.remove(host);
        if (written && !_disposed) _checkpoint(host);
      }),
    );
  }

  void networkChanged() {
    if (_disposed) return;
    for (final monitor in _devices.values) {
      monitor.networkChanged();
    }
  }

  void foreground(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    for (final entry in _devices.entries) {
      entry.value.foreground(active);
      if (!active) _checkpoint(entry.key, force: true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final monitor in _devices.values) {
      monitor.dispose();
    }
    _devices.clear();
    super.dispose();
  }
}
