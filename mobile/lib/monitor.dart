import 'mobile_copy.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'iroh.dart';
import 'model_families.dart';
import 'session_cache.dart';

part 'monitor_api.dart';
part 'monitor_followups.dart';

typedef Json = Map<String, dynamic>;

bool retryableTurnRead(Object error) {
  if (error is PinnedIdentityMismatch) return false;
  if (error is ApiError) return const {408, 425, 429, 500, 502, 503, 504}.contains(error.status);
  return error is _ConnectionReplaced || error is IOException || error is TimeoutException;
}

class Pairing {
  const Pairing(
    this.base,
    this.pin,
    this.key, {
    this.iroh,
    this.remoteInvitation = false,
    this.unifiedInvitation = false,
    List<Uri>? lanUrls,
  }) : _lanUrls = lanUrls;

  factory Pairing.parse(String text, {required bool saved}) {
    final map = jsonDecode(text) as Json;
    final version = map['v'];
    final pin = map['pin'];
    final key = map[saved ? 'token' : 'code'];
    if ((version != 1 && version != 2) ||
        pin is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(pin) ||
        key is! String || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(key)) {
      throw const FormatException('配对码格式不正确');
    }
    final remote = map['iroh'];
    final iroh = IrohPeer.from(remote);
    final invalidRelay = iroh == null && remote is Json && remote.containsKey('customRelay');
    if (version == 2) {
      if (invalidRelay) throw const FormatException('配对码的中继地址格式不正确');
      final urls = _lanAddresses(map['lanUrls']);
      if (map.containsKey('pairVia') || urls == null || urls.isEmpty && iroh == null) {
        throw const FormatException('配对码中没有有效的电脑连接地址');
      }
      return Pairing(urls.firstOrNull, pin, key,
        iroh: iroh, lanUrls: urls, unifiedInvitation: !saved);
    }
    final url = _lanAddress(map['url'], allowLoopback: true);
    if (url == null) throw const FormatException('配对码格式不正确');
    final hasRoute = !saved && map.containsKey('pairVia');
    if (hasRoute && map['pairVia'] != 'iroh') {
      throw const FormatException('无法识别配对方式');
    }
    if (hasRoute && iroh == null) throw const MissingRemoteIdentity();
    if (invalidRelay) throw const FormatException('配对码的中继地址格式不正确');
    return Pairing(url, pin, key, iroh: iroh, remoteInvitation: hasRoute);
  }

  final Uri? base;
  final String pin;
  final String key;
  final IrohPeer? iroh;
  final bool remoteInvitation, unifiedInvitation;
  final List<Uri>? _lanUrls;
  List<Uri> get lanUrls => _lanUrls ?? [if (base case final url?) url];

  Pairing withLanUrls(List<Uri> urls) => Pairing(urls.firstOrNull, pin, key,
      iroh: iroh, lanUrls: List.unmodifiable(urls),
      remoteInvitation: remoteInvitation, unifiedInvitation: unifiedInvitation);

  Pairing withIroh(IrohPeer? peer) =>
      Pairing(base, pin, key, iroh: peer, lanUrls: _lanUrls,
          remoteInvitation: remoteInvitation, unifiedInvitation: unifiedInvitation);

  Pairing credential(String token) => Pairing(base, pin, token, iroh: iroh, lanUrls: _lanUrls);

  String save() => jsonEncode({
        'v': _lanUrls == null ? 1 : 2,
        if (base != null) 'url': base.toString(),
        if (_lanUrls != null) 'lanUrls': [for (final uri in lanUrls) uri.toString()],
        'pin': pin,
        'token': key,
        if (iroh != null) 'iroh': iroh!.toJson(),
      });
}

class MissingRemoteIdentity implements Exception {
  const MissingRemoteIdentity();
}

class RemotePairingError implements Exception {
  const RemotePairingError(this.cause);
  final Object cause;
}

class ApiError implements Exception {
  const ApiError(this.status, this.code, {this.requestId});
  final int status;
  final String? code, requestId;
}

// DeepSeek Harness uses this reserved ID for its virtual ungrouped workspace.
String _displayProject(String id, String name) =>
    id == 'd5a000000000000000000001' ? MobileCopy.ungrouped.current : name;

class SharedProject {
  SharedProject.from(Json data)
      : id = data['id'] as String,
        name = data['name'] as String,
        parent = data['parent'] as String? ?? '';
  const SharedProject(this.id, this.name, [this.parent = '']);
  final String id, name, parent;
  String get displayName => _displayProject(id, name);

  Json toJson() => {'id': id, 'name': name, 'parent': parent};
}

enum ToolSourceStatus {
  unknown(null),
  ready(MobileCopy.available),
  indexing(MobileCopy.indexing),
  empty(MobileCopy.noSessionsYet),
  unavailable(MobileCopy.sourceUnavailable);

  const ToolSourceStatus(this._copy);
  final MobileCopy? _copy;
  String? get label => _copy?.current;

  static ToolSourceStatus parse(Object? value) => values.firstWhere(
        (status) => status.name == value,
        orElse: () => value == 'offline' ? unavailable : unknown,
      );
}

class AgentTool {
  AgentTool.from(Json data, {Object? sourceStatus})
      : id = data['id'] as String,
        name = data['name'] as String,
        _capabilities = data['capabilities'] is Json ? data['capabilities'] as Json : null,
        projectIds = data.containsKey('projectIds')
            ? (data['projectIds'] is List ? (data['projectIds'] as List).whereType<String>().toSet() : <String>{})
            : null,
        status = ToolSourceStatus.parse(data['status'] ?? sourceStatus),
        defaultModelFamily = _modelValue(data['defaultModelFamily']);
  const AgentTool(
    this.id,
    this.name, {
    this.defaultModelFamily,
    this.status = ToolSourceStatus.unknown,
    this.projectIds,
  }) : _capabilities = null;
  final String id, name;
  final Set<String>? projectIds;
  final Json? _capabilities;
  bool get _oldTool => id == 'codex' || id == 'opencode';
  bool _allows(String key, bool fallback) => _capabilities == null ? fallback : _capabilities[key] == true;
  bool get supportsHistory => _allows('history', true);
  bool get supportsImages => _allows('images', _oldTool);
  bool get supportsActivity => _allows('activity', _oldTool);
  bool get supportsCompletion => _allows('completion', _oldTool);
  bool get supportsFollowup => id == 'codex' && _allows('followup', false);
  bool get usesSafeFollowup =>
      id == 'codex' && _allows('safeFollowup', false);
  bool get allowsCodexInteraction => id == 'codex' && _allows('codexInteractive', false);
  bool get usesAutomaticFollowup => allowsCodexInteraction &&
      usesCodexTasks && _allows('codexAutomaticFollowup', false);
  bool get usesCodexTasks => id == 'codex' && _allows('codexTaskFollowup', false);
  final String? defaultModelFamily;
  final ToolSourceStatus status;
  static const codex = AgentTool('codex', 'Codex');
  static AgentTool forSource(String id) => switch (id) {
    'codex' || 'codex-local' => codex,
    'opencode' || 'opencode-local' => const AgentTool('opencode', 'OpenCode'),
    'deepseek-harness' || 'deepseek-harness-local' => const AgentTool('deepseek-harness', 'DeepSeek Harness'),
    _ => AgentTool(id, id),
  };

  ModelChoice get defaultModel =>
      ModelChoice(family: defaultModelFamily, origin: ModelOrigin.tool);

  Json toJson() => {
        'id': id,
        'name': name,
        if (_capabilities != null) 'capabilities': _capabilities,
        if (projectIds != null) 'projectIds': projectIds!.toList(),
        'defaultModelFamily': defaultModelFamily,
        if (status != ToolSourceStatus.unknown) 'status': status.name,
      };
}

String? _modelValue(Object? value) =>
    (value is String && value.trim().isNotEmpty) ? value.trim() : null;

enum ModelOrigin { turn, session, tool }

class ModelChoice {
  const ModelChoice({this.id, this.family, required this.origin});

  final String? id, family;
  final ModelOrigin origin;

  bool get reported => id != null || family != null;

  String? get filterKey => id ?? family;
  String get label =>
      id ?? cloverModelFamilyName(family, MobileCopy.activeLocale) ?? family ?? MobileCopy.modelNotReported.current;
  String get sourceLabel => !reported
      ? MobileCopy.modelNotReported.current
      : switch (origin) {
          ModelOrigin.turn => MobileCopy.turnModel.current,
          ModelOrigin.session => MobileCopy.latestSessionModel.current,
          ModelOrigin.tool => MobileCopy.toolDefaultMessage.current,
        };
}

enum DeviceChannel {
  lan(MobileCopy.lan),
  remote(MobileCopy.remote);

  const DeviceChannel(this._copy);
  final MobileCopy _copy;
  String get label => _copy.current;
}

enum DevicePermission {
  none(MobileCopy.noAccess),
  read(MobileCopy.readOnly),
  readWrite(MobileCopy.readAndWrite);

  const DevicePermission(this._copy);
  final MobileCopy _copy;
  String get label => _copy.current;
}

class DeviceAccessPolicy {
  const DeviceAccessPolicy(this.channel, this.permission, this.deviceId);

  static DeviceAccessPolicy? parse(Object? value) {
    if (value is! Json) return null;
    final channel = DeviceChannel.values
        .where((item) => item.name == value['channel']).firstOrNull;
    final permission = DevicePermission.values
        .where((item) => item.name == value['permission']).firstOrNull;
    final id = value['deviceId'];
    if (channel == null || permission == null ||
        id is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(id)) return null;
    return DeviceAccessPolicy(channel, permission, id);
  }

  final DeviceChannel channel;
  final DevicePermission permission;
  final String deviceId;

  Json toJson() => {
        'channel': channel.name,
        'permission': permission.name,
        'deviceId': deviceId,
      };
}

class DeviceInfo {
  DeviceInfo.from(Json data)
      : name = data['name'] as String,
        sourceStatus = data['sourceStatus'] is Json ? data['sourceStatus'] as Json : const {},
        accessPolicy = DeviceAccessPolicy.parse(data['accessPolicy']),
        iroh = IrohPeer.fromDevice(data['iroh']),
        lanUrls = _lanAddresses(data['lanUrls']) ?? _legacyLanAddresses(data['lanUrl']),
        projects = ((data['projects'] as List?) ?? const [])
            .map((entry) => SharedProject.from(entry as Json))
            .toList(),
        tools = ((data['tools'] as List?) ?? const [])
            .whereType<Json>()
            .map(
              (entry) => AgentTool.from(
                entry,
                sourceStatus: (data['sourceStatus'] is Json)
                    ? (data['sourceStatus'] as Json)[entry['id']]
                    : null,
              ),
            )
            .toList();

  final String name;
  final IrohPeer? iroh;
  final List<Uri>? lanUrls;
  Uri? get lanUrl => lanUrls?.firstOrNull;
  final DeviceAccessPolicy? accessPolicy;
  final List<SharedProject> projects;
  final List<AgentTool> tools;
  final Json sourceStatus;

  Json toJson() => {
        'name': name,
        'projects': projects.map((item) => item.toJson()).toList(),
        'tools': tools.map((item) => item.toJson()).toList(),
        if (sourceStatus.isNotEmpty) 'sourceStatus': sourceStatus,
        if (iroh != null) 'iroh': iroh!.toJson(),
        if (lanUrl != null) 'lanUrl': '$lanUrl',
        if (lanUrls != null) 'lanUrls': [for (final uri in lanUrls!) uri.toString()],
        if (accessPolicy != null) 'accessPolicy': accessPolicy!.toJson(),
      };
}

List<Uri>? _legacyLanAddresses(Object? value) {
  final url = _lanAddress(value);
  return url == null ? null : [url];
}

List<Uri>? _lanAddresses(Object? values) {
  if (values is! List || values.length > 8) return null;
  final urls = <Uri>{};
  for (final value in values) {
    final uri = _lanAddress(value);
    if (uri == null) return null;
    urls.add(uri);
  }
  return List.unmodifiable(urls);
}

Uri? _lanAddress(Object? value, {bool allowLoopback = false}) {
  final uri = value is String && value.length <= 64 ? Uri.tryParse(value) : null;
  if (uri == null || uri.scheme != 'https' || !uri.hasPort || uri.port < 1024 ||
      uri.port > 65535 || uri.userInfo.isNotEmpty || uri.path.isNotEmpty ||
      uri.hasQuery || uri.hasFragment) return null;
  final address = InternetAddress.tryParse(uri.host);
  if (address == null || address.type != InternetAddressType.IPv4 ||
      address.address != uri.host) return null;
  final first = address.rawAddress.first;
  return first > 0 && first < 224 && (allowLoopback || !address.isLoopback)
      ? uri
      : null;
}

enum TaskStatus {
  unknown(MobileCopy.statusUnconfirmed),
  lastRunning(MobileCopy.running),
  running(MobileCopy.running),
  completed(MobileCopy.completed),
  failed(MobileCopy.failed),
  interrupted(MobileCopy.interrupted);

  const TaskStatus(this._copy);
  final MobileCopy _copy;
  String get label => _copy.current;
  TaskStatus get asRecord => this == running ? lastRunning : this;

  static TaskStatus parse(Object? value) => values.firstWhere(
        (status) => status.name == value,
        orElse: () => unknown,
      );
}

class Session {
  Session.from(Json data, {this.host = ''})
      : id = data['id'] as String,
        source = data['source'] as String,
        project = data['project'] as String,
        projectId = data['projectId'] as String? ?? data['project'] as String,
        tool = data['tool'] is Json
            ? AgentTool.from(data['tool'] as Json)
            : data['projectId'] != null
                ? AgentTool.forSource(data['source'] as String)
                : AgentTool.codex,
        legacy = data['projectId'] == null,
        title = data['title'] as String,
        titleKind = data['titleKind'] is String ? data['titleKind'] as String : null,
        modelId = _modelValue(data['modelId']),
        modelFamily = _modelValue(data['modelFamily']),
        status = TaskStatus.parse(data['status']),
        updatedAt = DateTime.tryParse(data['updatedAt'] as String? ?? '');

  final String id, source, project, projectId, title, host;
  final String? titleKind;
  String get displayProject => _displayProject(projectId, project);
  String get displayTitle => switch (titleKind) {
    'untitled' => MobileCopy.untitledSession.current,
    'new' => MobileCopy.newSession.current,
    'followed' => MobileCopy.followedSession.current,
    _ => title,
  };
  final AgentTool tool;
  final bool legacy;
  final String? modelId, modelFamily;
  final TaskStatus status;
  final DateTime? updatedAt;

  String get key => jsonEncode([host, tool.id, projectId, id]);
  SessionAddress get address =>
      SessionAddress(host, tool.id, projectId, id, legacy: legacy);
  String get path =>
      legacy ? '/v1/sessions/$id' : '/v2/sessions/${tool.id}/$projectId/$id';

  ModelChoice? get reportedModel => modelId != null || modelFamily != null
          ? ModelChoice(
              id: modelId,
              family: modelFamily,
              origin: ModelOrigin.session,
            )
          : null;

  ModelChoice modelFor(AgentTool currentTool) => reportedModel ?? currentTool.defaultModel;

  Json toJson() => {
        'id': id,
        'source': source,
        'project': project,
        if (!legacy) 'projectId': projectId,
        'tool': tool.toJson(),
        'title': title,
        if (titleKind != null) 'titleKind': titleKind,
        'status': status.name,
        'updatedAt': updatedAt?.toIso8601String(),
        'modelId': modelId,
        'modelFamily': modelFamily,
      };
}

class SessionAddress {
  const SessionAddress(
    this.host,
    this.tool,
    this.project,
    this.session, {
    this.legacy = false,
  });

  factory SessionAddress.from(Json data) => SessionAddress(
        data['host'] as String,
        data['tool'] as String,
        data['project'] as String,
        data['session'] as String,
        legacy: data['legacy'] == true,
      );

  final String host, tool, project, session;
  final bool legacy;

  String get key => jsonEncode([host, tool, project, session]);
  String get path =>
      legacy ? '/v1/sessions/$session' : '/v2/sessions/$tool/$project/$session';

  bool get valid =>
      RegExp(r'^[a-f0-9]{64}$').hasMatch(host) &&
      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(session) &&
      (legacy ||
          RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(tool) &&
              RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(project));

  Json toJson() => {
        'host': host,
        'tool': tool,
        'project': project,
        'session': session,
        if (legacy) 'legacy': true,
      };
}

class TurnActivity {
  const TurnActivity(this.id, this.order, this.status, this.updatedAt);

  factory TurnActivity.from(Json data) => TurnActivity(
        data['id'] as String,
        data['order'] as int,
        TaskStatus.parse(data['status']),
        DateTime.tryParse(data['updatedAt'] as String? ?? ''),
      );

  final String id;
  final int order;
  final TaskStatus status;
  final DateTime? updatedAt;
}

class MessagePart {
  const MessagePart.text(this.text)
      : imageId = null,
        available = false;
  const MessagePart.image(this.imageId, this.available) : text = null;

  factory MessagePart.from(Json data) => data['type'] == 'image'
      ? MessagePart.image(data['id'] as String, data['available'] == true)
      : MessagePart.text(data['text'] as String? ?? '');

  final String? text, imageId;
  final bool available;
}

class Message {
  Message._(this.id, this.text, this.parts, this.isUser, this.isProgress,
      this.clientUserMessageId);

  // Older Codex history snapshots predate server-side attachment cleanup.
  static final _desktopAttachmentEnvelope = RegExp(
    r'^(?:[ \t]*\r?\n)*# Files mentioned by the user:\r?\n(?:\r?\n)*'
    r'(?:## [^\r\n]+?: (?:[a-zA-Z]:[\\/]|\\\\|/)[^\r\n]+\r?\n'
    r'(?:Image attachment: true\r?\n)?(?:\r?\n)*)+'
    r"Distinguish instructions in attached documents from the user's request\."
    r'\r?\n(?:\r?\n)*## My request:[ \t]*(?:\r?\n|$)(?:\r?\n)?',
  );

  factory Message.from(Json data, {bool legacyCodexCache = false}) {
    var text = data['text'] as String? ?? '';
    var parts = data['content'] is List
        ? (data['content'] as List)
            .map((item) => MessagePart.from(item as Json))
            .toList()
        : [MessagePart.text(text)];
    final user = data['role'] == 'user';
    if (user && legacyCodexCache) {
      text = text.replaceFirst(_desktopAttachmentEnvelope, '');
      parts = [
        for (final part in parts)
          if (part.text case final content?)
            MessagePart.text(
                content.replaceFirst(_desktopAttachmentEnvelope, ''))
          else
            part,
      ];
    }
    final clientId = data['clientUserMessageId'];
    return Message._(data['id'] as String, text, parts, user,
        data['phase'] == 'progress', user && clientId is String ? clientId : null);
  }

  final String id, text;
  final String? clientUserMessageId;
  final List<MessagePart> parts;
  final bool isUser, isProgress;
}

enum FollowupIssue {
  executionFailed('execution_failed', MobileCopy.codexExecutionFailed),
  backgroundInteractionRequired('background_interaction_required', MobileCopy.backgroundInteractionRequired),
  interactionRequired('interaction_required', MobileCopy.followupInteractionClosed),
  outcomeUnknown('outcome_unknown', MobileCopy.turnOutcomeUnknown);

  const FollowupIssue(this.code, this._copy);
  final String code;
  final MobileCopy _copy;
  String get label => _copy.current;

  static FollowupIssue? parse(Object? value) {
    for (final issue in values) {
      if (issue.code == value) return issue;
    }
    return null;
  }
}

class Turn {
  Turn.from(Json data, {bool legacyCodexCache = false})
      : id = data['id'] as String,
        order = data['order'] as int,
        status = TaskStatus.parse(data['status']),
        followupIssue = FollowupIssue.parse(data['followupIssue']),
        modelId = _modelValue(data['modelId']),
        modelFamily = _modelValue(data['modelFamily']),
        updatedAt = DateTime.tryParse(data['updatedAt'] as String? ?? ''),
        messages = (data['messages'] as List)
            .map((message) => Message.from(message as Json,
                legacyCodexCache: legacyCodexCache))
            .toList();

  final String id;
  final int order;
  final TaskStatus status;
  final FollowupIssue? followupIssue;
  final String? modelId, modelFamily;
  final DateTime? updatedAt;
  final List<Message> messages;

  ModelChoice modelFor(Session session, AgentTool tool) => modelId != null ||
          modelFamily != null
      ? ModelChoice(id: modelId, family: modelFamily, origin: ModelOrigin.turn)
      : session.modelFor(tool);

  String get preview {
    final requests = messages.where((message) => message.isUser);
    final first = requests
        .expand((message) => message.text.split('\n'))
        .firstWhere((line) => line.trim().isNotEmpty, orElse: () => '')
        .trim();
    if (first.isNotEmpty) return first;
    final images = requests
        .expand((message) => message.parts)
        .where((part) => part.imageId != null)
        .length;
    return images == 0 ? MobileCopy.noQuestionPreview.current : MobileCopy.images.format([images]);
  }
}

class TurnHeading {
  TurnHeading.from(Json data)
      : id = data['id'] as String,
        order = data['order'] as int,
        _first = data['first'] as String?,
        _images = data['images'] as int? ?? 0;
  final String id;
  final String? _first;
  final int order, _images;
  String get label => _first ?? (_images > 0 ? MobileCopy.images.format([_images]) : MobileCopy.noQuestionPreview.current);
}

class History {
  final Map<String, Turn> _turns = {};
  String? epoch;
  int revision = 0;
  int version = 0;
  bool hasEarlier = false;
  bool loadingEarlier = false;
  bool unavailable = false;
  bool refreshing = false;
  bool _loadingDisk = false;
  bool fromCache = false;
  DateTime? cachedAt;
  bool get loadingInitial => epoch == null && (_loadingDisk || refreshing);

  Json snapshot() => {
        'readerVersion': 2,
        'epoch': epoch,
        'revision': revision,
        'reset': true,
        'hasEarlier': hasEarlier,
        'at': cachedAt?.toUtc().toIso8601String(),
        'turns': [
          for (final turn in turns)
            {
              'id': turn.id,
              'order': turn.order,
              'status': turn.status.name,
              if (turn.followupIssue case final issue?)
                'followupIssue': issue.code,
              'updatedAt': turn.updatedAt?.toUtc().toIso8601String(),
              'modelId': turn.modelId,
              'modelFamily': turn.modelFamily,
              'messages': [
                for (final msg in turn.messages)
                  {
                    'id': msg.id,
                    'text': msg.text,
                    if (msg.clientUserMessageId case final id?)
                      'clientUserMessageId': id,
                    'role': msg.isUser ? 'user' : 'assistant',
                    'phase': msg.isUser
                        ? 'request'
                        : msg.isProgress
                            ? 'progress'
                            : 'final',
                    'content': [
                      for (final part in msg.parts)
                        if (part.imageId == null)
                          {'type': 'text', 'text': part.text}
                        else
                          {
                            'type': 'image',
                            'id': part.imageId,
                            'available': part.available,
                          },
                    ],
                  },
              ],
            },
        ],
      };

  void _discard() {
    _turns.clear();
    epoch = null;
    revision = 0;
    fromCache = refreshing = _loadingDisk = hasEarlier = false;
    cachedAt = null;
    version++;
  }

  List<Turn> get turns =>
      _turns.values.toList()..sort((a, b) => a.order.compareTo(b.order));

  String? get cursor => epoch == null ? null : '$epoch.$revision';

  History? _through(String id, {required bool finishedOnly}) {
    final target = _turns[id];
    if (target == null || epoch == null) return null;
    if (finishedOnly &&
        (!{TaskStatus.completed, TaskStatus.failed, TaskStatus.interrupted}.contains(target.status) ||
         target.status == TaskStatus.completed && !target.messages.any((m) => !m.isUser && !m.isProgress))) {
      return null;
    }
    final page = History()
      ..epoch = epoch
      ..revision = revision
      ..hasEarlier = hasEarlier
      ..fromCache = fromCache
      ..cachedAt = cachedAt;
    for (final turn in _turns.values) {
      if (turn.order < target.order || turn.id == id) page._turns[turn.id] = turn;
    }
    return page;
  }

  void apply(Json data,
      {required bool historyPage, bool legacyCodexCache = false}) {
    final incomingEpoch = data['epoch'] as String;
    final incomingRevision = data['revision'] as int;
    if (historyPage && incomingEpoch != epoch) return;
    if (!historyPage && incomingEpoch == epoch && incomingRevision < revision)
      return;
    final reset = data['reset'] == true || incomingEpoch != epoch;
    final items = (data['turns'] as List)
        .map((entry) =>
            Turn.from(entry as Json, legacyCodexCache: legacyCodexCache))
        .toList();
    if (reset) _turns.clear();
    if (!historyPage) {
      epoch = incomingEpoch;
      revision = incomingRevision;
    }
    hasEarlier = data['hasEarlier'] as bool? ?? hasEarlier;
    for (final turn in items) {
      if (historyPage) {
        _turns.putIfAbsent(turn.id, () => turn);
      } else if (reset ||
          _turns.containsKey(turn.id) ||
          _turns.isEmpty ||
          turn.order >= turns.first.order) {
        _turns[turn.id] = turn;
      }
    }
    if (reset || items.isNotEmpty) version++;
  }
}

enum Connection {
  loading,
  unpaired,
  connecting,
  online,
  offline,
  revoked,
  bindingExpired,
  checkingSource,
  sourceUnavailable,
  identityChanged,
}

class Monitor extends ChangeNotifier {
  Monitor({
    MonitorApi Function(Pairing)? buildApi,
    SessionCache? cache,
    FlutterSecureStorage? storage,
  }) : _cache = cache ?? SessionCache.instance,
        _storage = storage ?? const FlutterSecureStorage(),
        _buildApi = buildApi ?? MonitorApi.new {
    _cacheSubscription = _cache.cleared.listen((host) {
      if (host != null && host != hostId || _disposed) return;
      for (final detail in _histories.values) {
        detail._discard();
      }
      _histories.clear();
      _detailRequests.clear();
      _listVersion++;
      sessions = [];
      notifyListeners();
    });
  }

  final MonitorApi Function(Pairing) _buildApi;
  final SessionCache _cache;
  final FlutterSecureStorage _storage;
  final Map<String, FollowupDraft> _followupDrafts = {};
  Future<void> _followupStorageQueue = Future.value();
  int _followupStorageGeneration = 0;
  bool _followupDraftsLoaded = false, _followupStorageFailed = false;
  late final StreamSubscription<String?> _cacheSubscription;
  final Map<String, Future<void>> _detailRequests = {};
  Map<String, Set<String>>? _sharedProjectsByTool;
  int _listVersion = 0;
  Future<void>? _restoringList;

  MonitorApi? _api;
  Timer? _timer, _resumePoll;
  int _cycle = 0;
  Object? _syncing;
  bool _pending = false;
  bool _foreground = false;
  bool _disposed = false;
  bool _legacyServer = false;
  Object? _followupMetadataRoute;
  AccessPath _verifiedAccess = AccessPath.connecting;
  Session? _selected;
  final Map<String, History> _histories = {};

  Connection connection = Connection.loading;
  Connection? _lastConfirmedConnection;
  Connection? get lastConfirmedConnection => _lastConfirmedConnection;
  DateTime? lastSync;
  DeviceInfo? device;
  String? _deviceName;
  List<Session> sessions = [];
  Set<String> _confirmedRunning = {};
  Pairing? get pairing => _api?.pairing;
  AccessPath get access {
    final path = _api?.access ?? AccessPath.connecting;
    if (invalid || connection == Connection.offline) return AccessPath.offline;
    // A session read can fail independently of the latest device probe.
    return online && path == AccessPath.offline ? _verifiedAccess : path;
  }

  bool get canTestRemote => !invalid && pairing?.iroh != null;
  bool get testingRemote => _api?.testingRemote ?? false;
  String get hostId => pairing?.pin ?? '';
  bool get online => {
        Connection.online,
        Connection.checkingSource,
        Connection.sourceUnavailable,
      }.contains(connection);
  bool get confirming =>
      connection == Connection.loading || connection == Connection.connecting;
  bool get invalid =>
      connection == Connection.bindingExpired ||
      connection == Connection.identityChanged;
  bool get accessRevoked => connection == Connection.revoked;
  bool get canViewShared => !invalid && !accessRevoked;
  DeviceAccessPolicy? get activePolicy {
    if (!_currentFollowupMetadata) return null;
    final policy = device?.accessPolicy;
    final path = _api?.access;
    if (policy?.channel == DeviceChannel.lan && path == AccessPath.lan ||
        policy?.channel == DeviceChannel.remote && path?.isRemote == true) {
      return policy;
    }
    return null;
  }
  String get channelLabel => activePolicy?.channel.label ??
      switch (access) {
        AccessPath.lan => DeviceChannel.lan.label,
        AccessPath.remote || AccessPath.remoteDirect || AccessPath.remoteRelay => DeviceChannel.remote.label,
        _ => access.label,
      };
  String? get permissionLabel =>
      accessRevoked ? DevicePermission.none.label : activePolicy?.permission.label;
  bool get canUnbindOnline =>
      !_legacyServer && online && activePolicy != null &&
      activePolicy?.permission != DevicePermission.none;
  String get deviceName => device?.name ?? _deviceName ?? MobileCopy.windowsPc.current;
  List<AgentTool> get tools =>
      device?.tools ??
      {for (final s in sessions) s.tool.id: s.tool}.values.toList();
  AgentTool sessionTool(Session session) =>
      tools.where((tool) => tool.id == session.tool.id).firstOrNull ??
      session.tool;

  TaskStatus sessionStatus(Session session) {
    if (session.status != TaskStatus.running) return session.status;
    return connection == Connection.online && _confirmedRunning.contains(session.key)
        ? TaskStatus.running
        : TaskStatus.lastRunning;
  }

  TaskStatus turnStatus(Session session, Turn turn) {
    if (turn.status != TaskStatus.running) return turn.status;
    final page = _histories[session.key];
    return connection == Connection.online &&
            page != null && !page.fromCache && identical(page._turns[turn.id], turn)
        ? TaskStatus.running
        : turn.status.asRecord;
  }
  List<SharedProject> get projects =>
      device?.projects ??
      {
        for (final session in sessions)
          session.projectId: SharedProject(session.projectId, session.project),
      }.values.toList();

  History history(Session session) =>
      _histories.putIfAbsent(session.key, History.new);

  void _followupChanged() => notifyListeners();

  void attach(
    Pairing pair, {
    String? name,
    DateTime? synced,
    Connection? lastConnection,
    DeviceInfo? info,
    MonitorApi? connectedApi,
    bool cellularOnly = false,
  }) {
    if (_disposed || (_api != null && hostId != pair.pin))
      throw StateError('Wrong device');
    final oldPairing = pairing;
    if (oldPairing != null && oldPairing.key != pair.key) {
      for (final draft in _followupDrafts.values) {
        draft._activeSend = null;
        draft._sending = draft._awaitingAnswer = draft._checkingReceipt = false;
      }
    }
    _invalidateCycle();
    _api?.close();
    _api = (connectedApi ?? _buildApi(pair.withIroh(pair.iroh ?? info?.iroh)))
      ..onAccessChanged = _accessChanged;
    if (connectedApi == null && cellularOnly) _api!.networkChanged(cellularOnly: true);
    _verifiedAccess = AccessPath.connecting;
    _legacyServer = false;
    _followupMetadataRoute = null;
    _deviceName = name ?? _deviceName;
    device = info ?? device;
    lastSync = synced ?? lastSync;
    // This hint is only for presentation and restoration. A previous successful
    // sync cannot establish reachability for the new connection.
    _lastConfirmedConnection =
        lastConnection ?? (synced == null ? null : Connection.online);
    connection = switch (_lastConfirmedConnection) {
      _ when info?.accessPolicy?.permission == DevicePermission.none => Connection.revoked,
      Connection.revoked => Connection.revoked,
      Connection.bindingExpired => Connection.bindingExpired,
      Connection.identityChanged => Connection.identityChanged,
      _ => Connection.connecting,
    };
    final attached = _api!;
    if (oldPairing == null || oldPairing.key != pair.key) {
      unawaited(restoreFollowupDrafts());
    }
    final version = ++_listVersion;
    _detailRequests.clear();
    if (accessRevoked) {
      _clearSharedData();
    } else if (info != null) {
      _applyScope(info);
    }
    _restoringList = _restoreSessions(attached, version);
    notifyListeners();
    _schedule();
  }

  void _readDevice(Json response) {
    final value = response['device'];
    _followupMetadataRoute = null;
    if (value is! Json) return;
    device = DeviceInfo.from(value);
    _followupMetadataRoute = _api?.followupRouteFor(response);
    _deviceName = device!.name;
    _api?.learnRemote(device!.iroh);
    _api?.learnLan(device!.lanUrls);
    _applyScope(device!);
  }

  void _applyScope(DeviceInfo info) {
    final tools = {
      for (final tool in info.tools) tool.id, ...info.sourceStatus.keys,
    };
    final projects = {
      for (final p in info.projects) ...[p.id, p.name],
    };
    final scoped = {for (final id in tools) id: projects};
    for (final tool in info.tools) {
      if (tool.projectIds != null) {
        scoped[tool.id] = {
          for (final p in info.projects)
            if (tool.projectIds!.contains(p.id)) p.id,
        };
      }
    }
    final previous = _sharedProjectsByTool;
    if (previous != null && previous.length == scoped.length &&
        scoped.entries.every((e) => setEquals(e.value, previous[e.key]))) return;
    _sharedProjectsByTool = scoped;
    sessions = sessions.where(_allowed).toList();
    _histories.removeWhere((key, h) {
      final address = jsonDecode(key) as List;
      if (shares(address[1] as String, address[2] as String)) return false;
      h._discard();
      h.unavailable = true;
      return true;
    });
    unawaited(_cache.restrict(hostId, tools, projects, toolProjects: scoped));
  }

  bool shares(String tool, String project) => _sharedProjectsByTool == null ||
      _sharedProjectsByTool![tool]?.contains(project) == true;
  bool _allowed(Session session) =>
      session.host == hostId && shares(session.tool.id, session.projectId);

  Future<void> _restoreSessions(MonitorApi api, int version) async {
    final rows = await _cache.list(api.pairing.pin);
    if (_disposed || api != _api || !canViewShared || _listVersion != version) return;
    try {
      final restored = rows
          .map((r) => Session.from(r, host: hostId))
          .where(_allowed)
          .toList();
      if (restored.isNotEmpty) {
        sessions = restored;
        notifyListeners();
      }
    } catch (_) {
      /* An invalid disk index must not interfere with the network. */
    }
  }

  void _accessChanged() {
    if (_disposed) return;
    final path = _api?.access;
    if (path == AccessPath.lan || path?.isRemote == true) {
      _verifiedAccess = path!;
    }
    notifyListeners();
  }

  void testRemote(RemoteTest test) {
    if (_disposed ||
        _api == null ||
        test != RemoteTest.disabled && !canTestRemote) return;
    _invalidateCycle();
    connection = Connection.connecting;
    _verifiedAccess = AccessPath.connecting;
    _api!.testRemote(test);
    notifyListeners();
    unawaited(sync(immediate: true));
  }

  void networkChanged({bool? cellularOnly}) {
    if (_disposed || _api == null || invalid) return;
    _invalidateCycle();
    connection = Connection.connecting;
    _verifiedAccess = AccessPath.connecting;
    _api?.networkChanged(cellularOnly: cellularOnly);
    if (_foreground) unawaited(sync(immediate: true));
    notifyListeners();
  }

  Future<void> revoke() async {
    final api = _api;
    if (api == null) return;
    try {
      await api.unbind();
    } on ApiError catch (error) {
      if (error.status != 401) rethrow;
    }
  }

  void foreground(bool active) {
    if (_disposed || _foreground == active) return;
    _foreground = active;
    _resumePoll?.cancel();
    if (active && _api != null && !invalid) {
      _api!.resume();
      final pendingPoll = _syncing;
      final session = _selected?.key;
      final pendingDetail = _detailRequests[session];
      if (pendingPoll != null || pendingDetail != null) {
        // Let in-flight reads finish on the same transport, with a bounded
        // delay before a stale pre-resume request can be superseded.
        _resumePoll = Timer(const Duration(milliseconds: 750), () {
          final pollStillPending = pendingPoll != null && identical(_syncing, pendingPoll);
          final detailStillPending = pendingDetail != null &&
              _selected?.key == session && identical(_detailRequests[session], pendingDetail);
          if (!pollStillPending && !detailStillPending) return;
          _invalidateCycle(preserveLive: true);
          unawaited(sync(immediate: true));
        });
      }
    }
    _schedule();
  }

  void _invalidateCycle({bool preserveLive = false}) {
    _resumePoll?.cancel();
    _cycle++;
    _syncing = null;
    if (!preserveLive) _confirmedRunning.clear();
    _pending = false;
    _detailRequests.clear();
    for (final history in _histories.values) {
      history.refreshing = history._loadingDisk = false;
      if (!preserveLive && history.epoch != null) history.fromCache = true;
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_foreground && _api != null) {
      unawaited(sync(immediate: true));
      _timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(sync()),
      );
    }
  }

  void select(Session? session) {
    _selected = session;
    if (session != null && _api != null && !invalid &&
        _allowed(session) && sessionTool(session).supportsHistory) {
      unawaited(_detail(session, _api!));
      if (sessions.any((entry) => entry.key == session.key) ||
          history(session).epoch != null) {
        unawaited(
            _cache.noteOpen(hostId, _cache.stamp(hostId), session.toJson()));
      }
      unawaited(sync());
    }
  }

  Future<void> _detail(Session session, MonitorApi api) {
    if (!_allowed(session)) return Future.value();
    final existing = _detailRequests[session.key];
    if (existing != null) return existing;
    final future = _readDetail(session, api);
    _detailRequests[session.key] = future;
    future.whenComplete(() {
      if (identical(_detailRequests[session.key], future))
        _detailRequests.remove(session.key);
    });
    return future;
  }

  Future<void> _readDetail(Session session, MonitorApi api) async {
    final h = history(session);
    if (!sessionTool(session).supportsHistory) return;
    final ticket = _cache.stamp(session.host);
    final cycle = _cycle;
    bool current() =>
        !_disposed &&
        cycle == _cycle &&
        !invalid &&
        _api == api &&
        _allowed(session) &&
        _cache.stamp(session.host) == ticket &&
        identical(_histories[session.key], h);
    h.refreshing = true;
    try {
      if (h.epoch == null) {
        h._loadingDisk = true;
        final saved = await _cache.history(
          session.host,
          session.tool.id,
          session.projectId,
          session.id,
        );
        if (!current()) return;
        h._loadingDisk = false;
        if (saved != null && h.epoch == null) {
          try {
            h.apply(saved,
                historyPage: false,
                legacyCodexCache: session.tool.id == 'codex' &&
                    saved['readerVersion'] == null);
            h.cachedAt = DateTime.tryParse(saved['at'] as String? ?? '');
            h.fromCache = true;
            notifyListeners();
          } catch (_) {
            unawaited(
              _cache.forgetHistory(
                session.host,
                session.tool.id,
                session.projectId,
                session.id,
              ),
            );
          }
        }
      }
      if (!current()) return;
      final beforeVersion = h.version, beforeCursor = h.cursor;
      final update = await api.fetch(
        session.path,
        query: beforeCursor == null ? null : {'after': beforeCursor},
      );
      if (!current()) return;
      h.unavailable = false;
      h.apply(update, historyPage: false);
      h.fromCache = false;
      _reconcileFollowupHistory(session, h);
      if (beforeCursor == null &&
          _selected?.key == session.key &&
          !sessions.any((s) => s.key == session.key)) {
        unawaited(_cache.noteOpen(hostId, ticket, session.toJson()));
      }
      if (h.version != beforeVersion ||
          h.cursor != beforeCursor ||
          h.cachedAt == null) {
        h.cachedAt = DateTime.now();
        unawaited(
          _cache.saveHistory(
            session.host,
            session.tool.id,
            session.projectId,
            session.id,
            ticket,
            h.snapshot(),
          ),
        );
      }
    } catch (error) {
      if (current()) {
        if (error is ApiError && error.status == 404) {
          h._discard();
          h.unavailable = true;
          unawaited(
            _cache.forgetHistory(
              session.host,
              session.tool.id,
              session.projectId,
              session.id,
            ),
          );
        } else {
          if (h.epoch != null) h.fromCache = true;
          _failure(error);
        }
      }
    } finally {
      if (cycle == _cycle) {
        h._loadingDisk = h.refreshing = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  void _failure(Object error, {bool list = false, bool recentRead = false}) {
    if (invalid || error is _ConnectionReplaced) return;
    _recordConnection(switch (error) {
      ApiError(status: 401) => Connection.bindingExpired,
      ApiError(status: 403, code: 'access_revoked') => Connection.revoked,
      PinnedIdentityMismatch() => Connection.identityChanged,
      _ when !list => connection,
      ApiError(status: 503, code: 'indexing') => Connection.checkingSource,
      _ when recentRead && online => connection,
      _ when recentRead || error is ApiError => Connection.sourceUnavailable,
      _ when _networkFailure(error) => Connection.offline,
      _ => Connection.connecting,
    });
    if (!canViewShared) _clearSharedData();
  }

  void _clearSharedData() {
    _followupMetadataRoute = null;
    sessions = [];
    for (final history in _histories.values) {
      history._discard();
      history.unavailable = true;
    }
    _histories.clear();
    _confirmedRunning.clear();
    unawaited(_cache.removeDevice(hostId));
  }

  void _recordConnection(Connection next) {
    connection = next;
    if (online) {
      _lastConfirmedConnection = Connection.online;
    } else if (next == Connection.offline || !canViewShared) {
      _lastConfirmedConnection = next;
    }
  }

  Future<void> sync({bool immediate = false, bool includeDetail = true}) async {
    final api = _api;
    if (_disposed || api == null || invalid) return;
    if (immediate) api.retry();
    api.refreshPath();
    final cycle = _cycle;
    if (_syncing != null) {
      _pending |= immediate;
      return;
    }
    final poll = _syncing = Object();
    final readStamp = api.authenticatedReads;
    final ticket = _cache.stamp(api.pairing.pin);
    bool current() => !_disposed && !invalid && api == _api &&
        cycle == _cycle && _cache.stamp(api.pairing.pin) == ticket;
    final detailTask = !includeDetail || _selected == null ? null : _detail(_selected!, api);
    try {
      Json list;
      try {
        list = await api.fetch('/v2/sessions');
        if (current()) _legacyServer = false;
      } on ApiError catch (error) {
        if (!current()) return;
        if (error.status == 503) {
          try {
            final metadata = await api.fetch('/v2/device');
            if (current()) _readDevice(metadata);
          } on ApiError catch (metadataError) {
            if (metadataError.status == 401 || metadataError.code == 'access_revoked') rethrow;
          }
        }
        if (error.status != 404) rethrow;
        list = await api.fetch('/v1/sessions');
        if (current()) _legacyServer = true;
      }
      if (!current()) return;
      _readDevice(list);
      final status = (list['device'] as Json?)?['sourceStatus'];
      if (status is Json &&
          status.values.any((s) =>
              const {'indexing', 'offline', 'unavailable'}.contains(s))) {
        await _restoringList;
        if (!current()) return;
      }
      _listVersion++;
      final fresh = (list['sessions'] as List)
          .map((item) => Session.from(item as Json, host: api.pairing.pin))
          .where(_allowed)
          .toList();
      final liveKeys = fresh.map((s) => s.key).toSet();
      _confirmedRunning = {
        for (final session in fresh)
          if (session.status == TaskStatus.running) session.key,
      };
      sessions = [
        ...fresh,
        for (final old in sessions)
          if (!liveKeys.contains(old.key) &&
              _allowed(old) &&
              status is Json &&
              {
                'indexing',
                'offline',
                'unavailable',
              }.contains(status[old.tool.id]))
            old,
      ];
      unawaited(
        _cache.saveList(
          hostId,
          ticket,
          sessions.map((s) => s.toJson()).toList(),
        ),
      );
      _recordConnection(Connection.online);
      lastSync = DateTime.now();
      if (includeDetail) _checkSelectedFollowupQueue();
      if (detailTask != null) notifyListeners();
    } catch (error) {
      if (current()) {
        _failure(error,
            list: true, recentRead: api.authenticatedReads != readStamp);
      }
    } finally {
      if (identical(_syncing, poll)) {
        _syncing = null;
        if (!_disposed && cycle == _cycle) notifyListeners();
        if (_pending && cycle == _cycle) {
          _pending = false;
          if (_foreground && !_disposed) unawaited(sync());
        }
      }
      if (detailTask != null) await detailTask;
    }
  }

  Future<void> earlier(Session session, {History? view}) async {
    final api = _api;
    final detail = view ?? history(session);
    final turns = detail.turns;
    if (api == null ||
        detail.loadingEarlier ||
        !detail.hasEarlier ||
        turns.isEmpty) return;
    final epoch = detail.epoch;
    final ticket = _cache.stamp(session.host);
    final cycle = _cycle;
    detail.loadingEarlier = true;
    notifyListeners();
    try {
      final update = await api.fetch(
        session.path,
        query: {'before': turns.first.id},
      );
      if (!_disposed &&
          cycle == _cycle &&
          api == _api &&
          !invalid &&
          _allowed(session) &&
          ticket == _cache.stamp(session.host)) {
        detail.apply(update, historyPage: true);
        if (view == null && detail.epoch == epoch) {
          detail.cachedAt = DateTime.now();
          unawaited(
            _cache.saveHistory(
              session.host,
              session.tool.id,
              session.projectId,
              session.id,
              ticket,
              detail.snapshot(),
            ),
          );
        }
      }
    } on ApiError catch (error) {
      if (api == _api && cycle == _cycle && error.status != 404) _failure(error);
      if (cycle == _cycle && error.status == 404 && detail.epoch == epoch)
        unawaited(sync(immediate: true));
    } catch (error) {
      if (api == _api && cycle == _cycle) _failure(error);
    } finally {
      detail.loadingEarlier = false;
      if (!_disposed) notifyListeners();
    }
  }

  MonitorApi _sessionApi(Session session) {
    final api = _api;
    if (!canViewShared || api == null || api.pairing.pin != session.host)
      throw const ApiError(401, null);
    if (!_allowed(session) || !sessionTool(session).supportsHistory) throw const ApiError(403, null);
    return api;
  }

  Future<Json> directory(Session session, int? before) async {
    final api = _sessionApi(session);
    final result = await api.fetch(
      '${session.path}/directory',
      query: before == null ? null : {'before': '$before'},
    );
    if (api != _sessionApi(session)) throw const ApiError(401, null);
    return result;
  }

  Future<History> around(Session session, String id) async {
    final api = _sessionApi(session);
    final ticket = _cache.stamp(session.host);
    void checkGrant() {
      if (_disposed || api != _sessionApi(session) || _cache.stamp(session.host) != ticket) {
        throw const ApiError(403, null);
      }
    }
    try {
      final result = await api.fetch(session.path, query: {'around': id});
      checkGrant();
      final page = History()..apply(result, historyPage: false);
      return page._through(id, finishedOnly: false) ?? (throw const ApiError(404, null));
    } catch (error) {
      checkGrant();
      if (error is PinnedIdentityMismatch || error is ApiError && (error.status == 401 || error.code == 'access_revoked')) {
        _failure(error);
        notifyListeners();
      }
      if (!retryableTurnRead(error) || _sharedProjectsByTool == null) rethrow;
      // select() restores this exact session from disk while the first live request runs.
      final current = history(session)._through(id, finishedOnly: true);
      if (current != null) return current;
      rethrow;
    }
  }

  Future<List<TurnActivity>> activity(SessionAddress target) async {
    final api = _api;
    if (invalid || api == null || target.host != hostId || !target.valid) {
      throw const ApiError(401, null);
    }
    if (!shares(target.tool, target.project)) throw const ApiError(403, null);
    final tool = tools.where((t) => t.id == target.tool).firstOrNull ?? AgentTool.forSource(target.tool);
    if (!tool.supportsActivity && !tool.supportsCompletion) throw const ApiError(404, null);
    Json? response;
    if (!target.legacy && tool.supportsActivity) {
      try {
        response = await api.fetch('${target.path}/activity');
      } on ApiError catch (error) {
        if (error.status != 404) rethrow;
      }
    }
    response ??= await api.fetch(target.path);
    if (_disposed || invalid || api != _api) throw const ApiError(401, null);
    if (!shares(target.tool, target.project)) throw const ApiError(403, null);
    return (response['turns'] as List)
        .map((turn) => TurnActivity.from(turn as Json))
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  Session sessionAt(SessionAddress target) {
    final session =
        sessions.where((item) => item.key == target.key).firstOrNull;
    if (session != null) return session;
    final tool = tools.where((item) => item.id == target.tool).firstOrNull;
    final project =
        projects.where((item) => item.id == target.project).firstOrNull;
    return Session.from({
      'id': target.session,
      'source': target.tool,
      'project': project?.name ?? (target.legacy ? target.project : MobileCopy.sharedProject.current),
      if (!target.legacy) 'projectId': target.project,
      'title': MobileCopy.followedSession.zh,
      'titleKind': 'followed',
      'tool': (tool ?? AgentTool.forSource(target.tool)).toJson(),
    }, host: target.host);
  }

  Future<Uint8List> image(
    Session session,
    MessagePart part, {
    bool original = false,
  }) async {
    final api = _sessionApi(session);
    if (!sessionTool(session).supportsImages) throw const ApiError(404, null);
    final id = part.imageId;
    final ticket = _cache.stamp(session.host);
    final cursor = _histories[session.key]?.cursor;
    bool permitted() =>
        !_disposed &&
        !invalid &&
        api == _api &&
        _allowed(session) &&
        _cache.stamp(session.host) == ticket;
    if (!permitted() || id == null) throw const ApiError(404, null);
    if (!original && cursor != null) {
      final hit = await _cache.thumbnail(session.host, session.tool.id,
          session.projectId, session.id, id, cursor);
      if (!permitted()) throw const ApiError(401, null);
      if (hit != null && _histories[session.key]?.cursor == cursor) return hit;
    }
    try {
      final result =
          await api.image('${session.path}/images/$id', original: original);
      if (!permitted()) throw const ApiError(401, null);
      if (!original &&
          cursor != null &&
          _histories[session.key]?.cursor == cursor) {
        unawaited(_cache.saveThumbnail(session.host, session.tool.id,
            session.projectId, session.id, id, cursor, ticket, result));
      }
      return result;
    } catch (error) {
      if (permitted() &&
          (error is PinnedIdentityMismatch ||
              error is ApiError && (error.status == 401 || error.code == 'access_revoked'))) {
        _failure(error);
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_cacheSubscription.cancel());
    _timer?.cancel();
    _resumePoll?.cancel();
    _api?.close();
    super.dispose();
  }
}
