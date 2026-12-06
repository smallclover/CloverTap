import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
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
          'bindingExpired' => Connection.bindingExpired,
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
    Future<Json> Function(Pairing)? pairingBody,
  })  : _pairingBody = pairingBody ?? MonitorApi.pairingBody,
        _storage = storage ?? const FlutterSecureStorage(),
        _cache = cache ?? SessionCache.instance,
        _buildApi = buildApi ?? MonitorApi.new;

  static const storageKey = 'clovertap_devices_v3';
  static const legacyKey = 'agent_monitor_pairing_v1';
  static const legacyNameKey = 'clovertap_device_name_v2';
  final FlutterSecureStorage _storage;
  final SessionCache _cache;
  final MonitorApi Function(Pairing) _buildApi;
  final Future<Json> Function(Pairing) _pairingBody;
  ({String pin, String code, Json body, DateTime until})? _pendingPairProof;
  final Map<String, Monitor> _devices = {};
  Map<String, SavedDevice> _saved = {};
  Future<void> _pending = Future.value();
  final Set<String> _checkpointing = {};
  String _language = 'system';
  String get language => _language;
  CloverTheme _theme = CloverTheme.moe;
  bool _active = true, _cellularOnly = false;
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
        _language = switch (data['language']) {
          'en' => 'en', 'ja' => 'ja', 'zh' => 'zh', _ => 'system',
        };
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
    CloverTheme theme, {
    String? language,
  }) =>
      _storage.write(
        key: storageKey,
        value: jsonEncode({
          'devices': devices.values.map((item) => item.toJson()).toList(),
          'theme': theme.name,
          'language': language ?? _language,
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
      cellularOnly: _cellularOnly,
    );
    monitor.foreground(_active);
  }

  Future<Json> _proofFor(Pairing invite) async {
    if (_pendingPairProof case final pending?
        when pending.pin == invite.pin && pending.code == invite.key &&
            DateTime.now().isBefore(pending.until)) {
      return pending.body;
    }
    _pendingPairProof = null;
    final body = await _pairingBody(invite);
    if (invite.unifiedInvitation) {
      _pendingPairProof = (pin: invite.pin, code: invite.key, body: body,
          until: DateTime.now().add(const Duration(minutes: 5)));
    }
    return body;
  }

  Future<Monitor> pair(String input) async =>
      pairInvitation(Pairing.parse(input.trim(), saved: false));

  Future<Monitor> pairInvitation(Pairing invite) => _serialize(() async {
        final api = _buildApi(invite);
        if (_cellularOnly) api.networkChanged(cellularOnly: true);
        var adopted = false;
        try {
          final body = await _proofFor(invite);
          final (answer, channel) = await api.redeemInvitation(body);
          final info = answer['device'] is Json
              ? DeviceInfo.from(answer['device'] as Json)
              : null;
          final policy = info?.accessPolicy;
          if (policy == null ||
              policy.channel != channel ||
              policy.deviceId != sha256.convert(base64Url.decode(
                base64Url.normalize(body['pairPublicKey'] as String),
              )).toString()) {
            throw const FormatException('Invalid paired device identity');
          }
          final previous = _saved[invite.pin];
          var pairing = invite.credential(answer['token'] as String)
              .withIroh(info?.iroh ?? invite.iroh ?? previous?.pairing.iroh);
          if (info?.lanUrls case final urls? when urls.isNotEmpty || pairing.iroh != null) {
            pairing = pairing.withLanUrls(urls);
          }
          pairing = Pairing.parse(pairing.save(), saved: true);
          api.adoptPairing(pairing, channel);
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
          _attach(entry, info: info, connectedApi: api);
          adopted = true;
          _pendingPairProof = null;
          notifyListeners();
          return _devices[pairing.pin]!;
        } finally {
          if (!adopted) api.close();
        }
      });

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

  Future<void> setLanguage(String value) => _serialize(() async {
        if (!const {'system', 'zh', 'en', 'ja'}.contains(value)) {
          throw ArgumentError.value(value, 'language');
        }
        if (value == _language) return;
        await _write(_saved, _theme, language: value);
        _language = value;
        if (!_disposed) notifyListeners();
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
        pairing.save() == current.pairing.save() &&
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

  void networkChanged({bool? cellularOnly}) {
    if (_disposed) return;
    _cellularOnly = cellularOnly ?? _cellularOnly;
    for (final monitor in _devices.values) {
      monitor.networkChanged(cellularOnly: _cellularOnly);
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
