import 'mobile_copy.dart';
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'devices.dart';
import 'follow_state.dart';
import 'monitor.dart';
import 'notifications.dart';

typedef _ToolKey = ({String host, String tool});
typedef _ToolRule = ({DateTime since, Set<String> receipts});

class SessionFollows extends ChangeNotifier {
  SessionFollows(this.book, this.notices, {FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage() {
    book.addListener(_deviceChanged);
  }

  static const storageKey = 'clovertap_session_follows_v1';
  final DeviceBook book;
  final FollowNotices notices;
  final FlutterSecureStorage _storage;
  Map<String, FollowEntry> _entries = {};
  Map<_ToolKey, _ToolRule> _tools = {};
  final _discovering = <String>{};
  final _summariesRead = <String, (DateTime?, TaskStatus)>{};
  final _toolReadOrder = <String, int>{};
  final _busyByHost = <String, int>{};
  int _nextRead = 0;
  final Map<String, TurnActivity?> _recent = {};
  Future<void> _queue = Future.value();
  Timer? _timer;
  NoticeTarget? _running;
  final _inFlight = <String>{};
  bool _cardUpdating = false;
  bool _ready = false, _foreground = true, _disposed = false;
  bool loadFailed = false, _pruneQueued = false;
  NoticeCapabilities capabilities = const NoticeCapabilities();

  bool get ready => _ready && !loadFailed;
  int get followedCount => _entries.length;
  int get watchedToolCount => _tools.length;
  bool watchesTool(String host, String tool) =>
      _tools.containsKey((host: host, tool: tool));
  bool get backgroundWatching => _running != null && capabilities.watching;
  bool _eligible(FollowEntry entry) =>
      !_gone(entry) &&
      (entry.live || entry.completion && capabilities.completedEnabled);

  FollowEntry forSession(SessionAddress address) =>
      _entries[address.key] ?? FollowEntry(address);

  TaskStatus? liveTaskStatus(SessionAddress address) =>
      _recent[address.key]?.status;

  String liveStatus(SessionAddress address) {
    if (!_recent.containsKey(address.key))
      return MobileCopy.waitingForFirstSync.current;
    final recent = _recent[address.key];
    if (recent == null) return MobileCopy.waitingForComputerSync.current;
    return recent.status.label;
  }

  bool systemWatching(SessionAddress address) =>
      backgroundWatching &&
      _entries[address.key] != null &&
      _eligible(_entries[address.key]!);

  SessionAddress? resolve(NoticeTarget target) {
    final address = _entries[target.address.key]?.address ?? target.address;
    final monitor = book.device(address.host);
    if (target.isTool) {
      return monitor != null &&
              !monitor.invalid &&
              watchesTool(address.host, address.tool)
          ? address
          : null;
    }
    if (!address.valid ||
        monitor == null ||
        monitor.invalid ||
        !monitor.shares(address.tool, address.project)) return null;
    return address;
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _queue.then((_) => operation());
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> restore() async {
    if (_ready || _disposed) return;
    try {
      final raw = await _storage.read(key: storageKey);
      if (_disposed) return;
      final stored = raw == null ? [] : jsonDecode(raw);
      final rows = (stored is List ? stored : stored['sessions']) as List;
      if (stored is Map) {
        for (final row in (stored['tools'] as List).whereType<Json>()) {
          final host = row['host'] as String, tool = row['tool'] as String;
          final since = DateTime.tryParse(row['since'] as String);
          if (since != null) {
            _tools[(host: host, tool: tool)] = (
              since: since,
              receipts:
                  (row['receipts'] as List?)?.whereType<String>().toSet() ??
                      <String>{}
            );
          }
        }
      }
      final entries = rows.whereType<Json>().map(FollowEntry.from);
      _entries = {
        for (final entry in entries)
          if (entry.enabled && entry.address.valid) entry.address.key: entry,
      };
    } catch (_) {
      loadFailed = true;
    }
    if (_disposed) return;
    _ready = true;
    await refreshCapabilities();
    _deviceChanged();
    await _resumeSaved();
    _schedule();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _save(Map<String, FollowEntry> entries,
      {Map<_ToolKey, _ToolRule>? rules}) async {
    final tools = rules ?? _tools;
    await _storage.write(
      key: storageKey,
      value: jsonEncode({
        'sessions': [for (final entry in entries.values) entry.toJson()],
        'tools': [
          for (final rule in tools.entries)
            {
              'host': rule.key.host,
              'tool': rule.key.tool,
              'since': rule.value.since.toUtc().toIso8601String(),
              if (rule.value.receipts.isNotEmpty)
                'receipts': rule.value.receipts.toList(),
            }
        ],
      }),
    );
    if (_disposed) return;
    _entries = entries;
    _tools = tools;
    _notify();
  }

  Future<void> refreshCapabilities() async {
    try {
      final result = await notices.capabilities();
      if (_disposed) return;
      capabilities = result;
      _schedule();
      _notify();
    } catch (_) {}
  }

  Future<void> setToolWatch(Monitor monitor, AgentTool tool, bool enabled) =>
      _serialize(() async {
        final key = (host: monitor.hostId, tool: tool.id);
        if (!ready ||
            _disposed ||
            !identical(book.device(key.host), monitor) ||
            _tools.containsKey(key) == enabled) return;
        if (enabled &&
            (monitor.invalid ||
                !tool.supportsActivity && !tool.supportsCompletion)) return;
        final rules = {..._tools};
        if (enabled) {
          rules[key] = (since: DateTime.now().toUtc(), receipts: <String>{});
          await _askPermission();
        } else {
          rules.remove(key);
        }
        final entries = _reconcile(rules);
        if (enabled)
          await _updateWatch(
              start: true, entries: entries.values, rules: rules);
        try {
          await _save(entries, rules: rules);
        } catch (_) {
          if (enabled) await _updateWatch();
          rethrow;
        }
        if (!enabled) await _updateWatch();
        _schedule();
      });

  AgentTool? _tool(_ToolKey key) => book
      .device(key.host)
      ?.tools
      .where((tool) => tool.id == key.tool)
      .firstOrNull;

  bool _ruleGone(_ToolKey key) {
    final device = book.device(key.host);
    if (device == null || device.invalid) return true;
    if (device.device == null) return false;
    final tool = _tool(key);
    return tool == null || !tool.supportsActivity && !tool.supportsCompletion;
  }

  Map<String, FollowEntry> _reconcile(Map<_ToolKey, _ToolRule> rules) {
    final entries = {..._entries};
    final listed = <_ToolKey, Set<String>>{};
    for (final scope in rules.keys) {
      final device = book.device(scope.host);
      final status = _tool(scope)?.status;
      if (device?.connection == Connection.online &&
          (status == ToolSourceStatus.ready ||
              status == ToolSourceStatus.empty)) {
        listed[scope] = {
          for (final session in device!.sessions)
            if (session.tool.id == scope.tool) session.key
        };
      }
    }
    for (final item in _entries.entries) {
      final entry = item.value, address = entry.address;
      final key = (host: address.host, tool: address.tool);
      final tool =
          rules.containsKey(key) && listed[key]?.contains(item.key) != false
              ? _tool(key)
              : null;
      final live = tool?.supportsActivity == true,
          done = tool?.supportsCompletion == true;
      final next = live == entry.toolLive && done == entry.toolCompletion
          ? entry
          : entry.settings(fromToolLive: live, fromToolCompletion: done);
      if (!next.enabled || _gone(next)) {
        entries.remove(item.key);
      } else {
        entries[item.key] = next;
      }
    }
    for (final scope in rules.keys) {
      final device = book.device(scope.host);
      final tool = _tool(scope);
      if (device == null ||
          device.invalid ||
          tool == null ||
          !tool.supportsActivity && !tool.supportsCompletion) continue;
      for (final s in device.sessions) {
        if (s.tool.id == scope.tool &&
            s.address.valid &&
            device.shares(scope.tool, s.projectId)) {
          entries.putIfAbsent(
              s.key,
              () => FollowEntry(s.address,
                  toolLive: tool.supportsActivity,
                  toolCompletion: tool.supportsCompletion));
        }
      }
    }
    return entries;
  }

  Future<void> setOptions(Session session, {bool? live, bool? completion}) =>
      _serialize(() async {
        final address = session.address;
        if (_disposed ||
            !ready ||
            !address.valid ||
            book.device(address.host) == null) return;
        final monitor = book.device(address.host)!;
        final tool = monitor.sessionTool(session);
        if (!monitor.shares(address.tool, address.project) ||
            live == true && !tool.supportsActivity ||
            completion == true && !tool.supportsCompletion) return;
        var next = forSession(
          address,
        ).settings(live: live, completion: completion);
        if (completion == true && next.seen == null) {
          final history = monitor.history(session);
          if (history.epoch != null &&
              !history.fromCache &&
              !history.unavailable) {
            next = next.observe([
              for (final turn in history.turns)
                TurnActivity(turn.id, turn.order, turn.status, turn.updatedAt)
            ]);
          }
        }
        final entries = {..._entries};
        if (next.enabled) {
          entries[address.key] = next;
        } else {
          entries.remove(address.key);
          _recent.remove(address.key);
        }
        final enabling = live == true || completion == true;
        final hadWatch = backgroundWatching;
        if (enabling) {
          await _askPermission();
          // Android may refuse the start after Home. Request it while the switch
          // is still visible, before the asynchronous secure-storage write.
          await _updateWatch(
              start: true, preferred: address, entries: entries.values);
        }
        try {
          await _save(entries);
        } catch (_) {
          if (enabling) {
            await _updateWatch(entries: hadWatch ? _entries.values : const []);
          }
          rethrow;
        }
        if (_disposed) return;
        if (!enabling) await _updateWatch();
        _schedule();
        _notify();
      });

  Future<void> restartSystemWatch(Session session) => _serialize(() async {
        if (_disposed || !forSession(session.address).enabled || !_foreground)
          return;
        await _askPermission();
        await _updateWatch(start: true, preferred: session.address);
        _schedule();
        _notify();
      });

  Future<void> _askPermission() async {
    if (!_foreground || capabilities.enabled) return;
    try {
      capabilities = await notices.requestPermission();
    } catch (_) {}
  }

  Future<void> _resumeSaved() async {
    if (!_foreground ||
        !ready ||
        _entries.isEmpty && _tools.isEmpty ||
        _disposed ||
        capabilities.paused ||
        backgroundWatching) return;
    await _updateWatch(start: true);
  }

  Future<void> _updateWatch({
    bool start = false,
    SessionAddress? preferred,
    Iterable<FollowEntry>? entries,
    Map<_ToolKey, _ToolRule>? rules,
  }) async {
    if (_disposed) return;
    final eligible = (entries ?? _entries.values).where(_eligible).toList();
    final scopes =
        (rules ?? _tools).keys.where((key) => !_ruleGone(key)).toList();
    final current = _running;
    if (eligible.isEmpty && scopes.isEmpty || !capabilities.runningEnabled) {
      if (current != null) {
        _running = null;
        try {
          await notices.clearRunning(current);
          capabilities = await notices.capabilities();
        } catch (_) {}
      }
      return;
    }
    if (current == null && !start) return;
    final active = eligible.where((e) =>
        e.live &&
        _recent[e.address.key]?.status == TaskStatus.running &&
        book.device(e.address.host)?.connection == Connection.online);
    final scopedActive = active.where(
        (e) => scopes.contains((host: e.address.host, tool: e.address.tool)));
    final anchor = scopedActive.firstOrNull ??
        eligible
            .where((e) =>
                e.address.key == (current?.address.key ?? preferred?.key))
            .firstOrNull ??
        eligible.firstOrNull;
    final latest = anchor == null ? null : _recent[anchor.address.key];
    final confirmed =
        scopedActive.isNotEmpty || eligible.length == 1 && active.isNotEmpty;
    final target = scopes.isNotEmpty && !confirmed
        ? NoticeTarget.forTool(scopes.first.host, scopes.first.tool)
        : NoticeTarget.forSession(anchor!.address, latest?.id);
    try {
      final result = await notices.showRunning(target,
          userInitiated: start && (current == null || !capabilities.watching),
          confirmedRunning: confirmed,
          status: latest?.status,
          followedCount: eligible.length);
      if (_disposed) return;
      capabilities = result;
      _running =
          result.watching && result.reason != 'notWatching' ? target : null;
    } catch (_) {}
  }

  void nativeStopped(NoticeTarget target, String? reason) {
    unawaited(_serialize(() async {
      if (_disposed || _running?.address.key != target.address.key) return;
      _running = null;
      await refreshCapabilities();
      _schedule();
      _notify();
    }).catchError((Object _) {}));
  }

  bool _gone(FollowEntry entry) {
    final device = book.device(entry.address.host);
    if (device == null ||
        device.connection == Connection.revoked ||
        !device.shares(entry.address.tool, entry.address.project)) return true;
    final tool =
        device.tools.where((t) => t.id == entry.address.tool).firstOrNull;
    return tool != null &&
        !(entry.live && tool.supportsActivity ||
            entry.completion && tool.supportsCompletion);
  }

  void _deviceChanged() {
    if (_disposed ||
        !ready ||
        book.loading ||
        book.loadFailed ||
        _pruneQueued ||
        _tools.isEmpty && !_entries.values.any(_gone)) return;
    _pruneQueued = true;
    unawaited(
      _serialize(() async {
        if (_disposed) return;
        final rules = {..._tools}..removeWhere((key, _) => _ruleGone(key));
        final entries = _reconcile(rules);
        if (rules.length == _tools.length && mapEquals(entries, _entries))
          return;
        await _save(entries, rules: rules);
        _recent.removeWhere((key, _) => !entries.containsKey(key));
        _summariesRead.removeWhere((key, _) => !entries.containsKey(key));
        _toolReadOrder.removeWhere((key, _) => !entries.containsKey(key));
        await _updateWatch();
        _schedule();
      }).catchError((Object _) {}).whenComplete(() => _pruneQueued = false),
    );
  }

  void foreground(bool active) {
    _foreground = active;
    if (active) {
      unawaited(_serialize(() async {
        await refreshCapabilities();
        await _resumeSaved();
        _schedule();
      }).catchError((Object _) {}));
    }
    _schedule();
  }

  bool get _canPoll =>
      ready &&
      !_disposed &&
      !book.loading &&
      !book.loadFailed &&
      (_entries.isNotEmpty || _tools.isNotEmpty) &&
      (_foreground || backgroundWatching);

  void _schedule() {
    if (!_canPoll) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(poll()),
    );
    unawaited(poll());
  }

  Future<void> poll() async {
    if (!_canPoll) return;
    // Each session advances independently while another device reconnects.
    final work = <Future<void>>[];
    // The normal device-list timer sleeps in the background. Discover new sessions
    // with one list request per watched computer, including tools with no sessions yet.
    if (!_foreground) {
      for (final host in _tools.keys.map((key) => key.host).toSet()) {
        final device = book.device(host);
        if (device != null && !device.invalid && _discovering.add(host)) {
          work.add(device
              .sync(includeDetail: false)
              .whenComplete(() => _discovering.remove(host)));
        }
      }
    }
    if (backgroundWatching && !_cardUpdating) {
      _cardUpdating = true;
      work.add(_serialize(() => _updateWatch())
          .whenComplete(() => _cardUpdating = false));
    }
    final summaries = {
      for (final host in _tools.keys.map((key) => key.host).toSet())
        for (final session in book.device(host)?.sessions ?? const <Session>[])
          session.key: session
    };
    // Earlier attempts go to the back so an unavailable session cannot starve
    // newer ones. Independent manual follows retain their own polling cadence.
    final candidates = _entries.values.toList()
      ..sort((a, b) => (_toolReadOrder[a.address.key] ?? -1)
          .compareTo(_toolReadOrder[b.address.key] ?? -1));
    for (final entry in candidates) {
      final key = entry.address.key;
      final summary = summaries[key];
      final inheritedOnly = !entry.sessionLive && !entry.sessionCompletion;
      if (inheritedOnly && summary != null && entry.pending.isEmpty) {
        final updated = summary.updatedAt;
        if (updated != null &&
            (!entry.completion || entry.seen != null) &&
            _summariesRead[key] == (updated, summary.status) &&
            summary.status != TaskStatus.running &&
            _recent[key]?.status != TaskStatus.running) continue;
      }
      final host = entry.address.host;
      if (inheritedOnly && (summary == null || (_busyByHost[host] ?? 0) >= 4))
        continue;
      if ((!_foreground && !_eligible(entry)) || !_inFlight.add(key)) continue;
      if (inheritedOnly) {
        _toolReadOrder[key] = _nextRead++;
        _busyByHost[host] = (_busyByHost[host] ?? 0) + 1;
      }
      work.add(_readActivity(entry, summary).whenComplete(() {
        _inFlight.remove(key);
        if (inheritedOnly) _busyByHost[host] = _busyByHost[host]! - 1;
      }));
    }
    try {
      await Future.wait(work);
    } catch (_) {
      // Keep the last durable baseline on storage or transport failure.
    }
  }

  Future<void> _readActivity(FollowEntry entry, Session? summary) async {
    List<TurnActivity>? turns;
    final monitor = book.device(entry.address.host);
    if (monitor != null && !monitor.invalid) {
      try {
        turns = await monitor.activity(entry.address);
      } catch (_) {}
    }
    await _serialize(() async {
      if (_disposed ||
          (!_foreground && !backgroundWatching) ||
          _gone(entry) ||
          !identical(_entries[entry.address.key], entry)) return;
      await _record(entry, turns);
      if (turns != null && turns.isNotEmpty && summary != null) {
        _summariesRead[entry.address.key] = (summary.updatedAt, summary.status);
      }
    });
  }

  Future<void> _record(FollowEntry observed, List<TurnActivity>? turns) async {
    final key = observed.address.key;
    if (_disposed ||
        (!_foreground && !backgroundWatching) ||
        _gone(observed) ||
        !identical(_entries[key], observed)) return;
    final latest = turns?.lastOrNull;
    final previousStatus = _recent[key]?.status;
    _recent[key] = latest;
    var entry = observed;
    final scope = (host: entry.address.host, tool: entry.address.tool);
    final rule = entry.toolCompletion ? _tools[scope] : null;
    if (turns != null) {
      entry = entry.observe(turns, since: rule?.since);
    }
    if (!identical(entry, observed)) await _save({..._entries, key: entry});
    if (_disposed) return;
    if ((_running?.address.key == key || entry.toolLive) &&
        latest?.status != previousStatus) {
      await _updateWatch();
    }
    if (_disposed || _gone(entry)) return;
    final monitor = book.device(entry.address.host);
    if (entry.pending.isEmpty || monitor == null || !monitor.canViewShared) {
      _notify();
      return;
    }
    final delivered = <String>{};
    final queued = <String, String?>{};
    for (final turn in entry.pending) {
      // Fingerprints keep deliveries deduplicated across changes to shared projects.
      final receipt = rule == null
          ? null
          : sha256.convert(utf8.encode(jsonEncode([key, turn]))).toString();
      if (receipt != null && rule!.receipts.contains(receipt)) {
        delivered.add(turn);
      } else {
        queued[turn] = receipt;
      }
    }
    final session = monitor.sessionAt(entry.address);
    final activities = {
      for (final turn in turns ?? const <TurnActivity>[]) turn.id: turn
    };
    final title = session.displayTitle.trim();
    final source = '${session.tool.name} · ${monitor.deviceName}';
    final newReceipts = <String>{};
    if (queued.isNotEmpty) {
      try {
        capabilities = await notices.showCompleted(
          CompletionNotice(
            entry.address,
            {
              for (final turn in queued.keys)
                turn: activities[turn] ?? entry.pendingActivity[turn],
            },
            title:
                session.titleKind == 'followed' || title.isEmpty ? null : title,
            source: source,
            legacyTurns: entry.seen?.difference(entry.pending) ?? const {},
          ),
        );
        if (capabilities.enabled && capabilities.completedEnabled) {
          delivered.addAll(queued.keys);
          newReceipts.addAll(queued.values.whereType<String>());
        }
      } catch (_) {}
    }
    if (delivered.isNotEmpty) {
      await _save({..._entries, key: entry.acknowledge(delivered)},
          rules: rule == null || newReceipts.isEmpty
              ? null
              : {
                  ..._tools,
                  scope: (
                    since: rule.since,
                    receipts: {...rule.receipts, ...newReceipts}
                  ),
                });
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    book.removeListener(_deviceChanged);
    super.dispose();
  }
}
