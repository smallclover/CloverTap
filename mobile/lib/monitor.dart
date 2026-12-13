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

import 'desktop_preview_text.dart';
import 'iroh.dart';
import 'model_families.dart';
import 'session_cache.dart';

part 'monitor_api.dart';
part 'monitor_followups.dart';

typedef Json = Map<String, dynamic>;

bool retryableTurnRead(Object error) {
  if (error is PinnedIdentityMismatch) return false;
  if (error is ApiError)
    return const {408, 425, 429, 500, 502, 503, 504}.contains(error.status);
  return error is _ConnectionReplaced ||
      error is IOException ||
      error is TimeoutException;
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
        pin is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(pin) ||
        key is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(key)) {
      throw const FormatException('配对码格式不正确');
    }
    final remote = map['iroh'];
    final iroh = IrohPeer.from(remote);
    final invalidRelay =
        iroh == null && remote is Json && remote.containsKey('customRelay');
    if (version == 2) {
      if (invalidRelay) throw const FormatException('配对码的中继地址格式不正确');
      final urls = _lanAddresses(map['lanUrls']);
      if (map.containsKey('pairVia') ||
          urls == null ||
          urls.isEmpty && iroh == null) {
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
      iroh: iroh,
      lanUrls: List.unmodifiable(urls),
      remoteInvitation: remoteInvitation,
      unifiedInvitation: unifiedInvitation);

  Pairing withIroh(IrohPeer? peer) => Pairing(base, pin, key,
      iroh: peer,
      lanUrls: _lanUrls,
      remoteInvitation: remoteInvitation,
      unifiedInvitation: unifiedInvitation);

  Pairing credential(String token) =>
      Pairing(base, pin, token, iroh: iroh, lanUrls: _lanUrls);

  String save() => jsonEncode({
        'v': _lanUrls == null ? 1 : 2,
        if (base != null) 'url': base.toString(),
        if (_lanUrls != null)
          'lanUrls': [for (final uri in lanUrls) uri.toString()],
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
        _capabilities =
            data['capabilities'] is Json ? data['capabilities'] as Json : null,
        projectIds = data.containsKey('projectIds')
            ? (data['projectIds'] is List
                ? (data['projectIds'] as List).whereType<String>().toSet()
                : <String>{})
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
  bool _allows(String key, bool fallback) =>
      _capabilities == null ? fallback : _capabilities[key] == true;
  bool get supportsHistory => _allows('history', true);
  bool get supportsImages => _allows('images', _oldTool);
  bool get supportsActivity => _allows('activity', _oldTool);
  bool get supportsCompletion => _allows('completion', _oldTool);
  bool get supportsFollowup => id == 'codex' && _allows('followup', false);
  bool get usesSafeFollowup => id == 'codex' && _allows('safeFollowup', false);
  bool get allowsCodexInteraction =>
      id == 'codex' && _allows('codexInteractive', false);
  bool get usesAutomaticFollowup =>
      allowsCodexInteraction &&
      usesCodexTasks &&
      _allows('codexAutomaticFollowup', false);
  bool get usesCodexTasks =>
      id == 'codex' && _allows('codexTaskFollowup', false);
  final String? defaultModelFamily;
  final ToolSourceStatus status;
  static const codex = AgentTool('codex', 'Codex');
  static AgentTool forSource(String id) => switch (id) {
        'codex' || 'codex-local' => codex,
        'opencode' ||
        'opencode-local' =>
          const AgentTool('opencode', 'OpenCode'),
        'deepseek-harness' ||
        'deepseek-harness-local' =>
          const AgentTool('deepseek-harness', 'DeepSeek Harness'),
        'qoder' || 'qoder-local' => const AgentTool('qoder', 'Qoder'),
        'workbuddy' ||
        'workbuddy-local' =>
          const AgentTool('workbuddy', 'WorkBuddy'),
        'antigravity' ||
        'antigravity-local' =>
          const AgentTool('antigravity', 'Google Antigravity'),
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

enum ModelOrigin { turn, session, tool, reply }

class ModelChoice {
  const ModelChoice({
    this.id,
    this.family,
    this.actualId,
    this.actualFamily,
    this.source,
    required this.origin,
  });

  ModelChoice.fromWire(Json data, this.origin)
      : id = _modelValue(data['modelId']),
        family = _modelValue(data['modelFamily']),
        actualId = _modelValue(data['actualModelId']),
        actualFamily = _modelValue(data['actualModelFamily']),
        source = switch (data['modelSource']) {
          'selected' => 'selected',
          'reported' => 'reported',
          _ => null,
        };

  final String? id, family;
  final String? actualId, actualFamily, source;
  final ModelOrigin origin;

  static bool _auto(String? id) => id?.split('/').last.toLowerCase() == 'auto';

  bool get isAuto => _auto(id ?? family);
  bool get isSelection => isAuto || source == 'selected';
  bool get reported => id != null || family != null || actualReply != null;

  String? get filterKey => isAuto ? 'auto' : id ?? family ?? actualReply?.id;
  String get label => isAuto
      ? 'Auto'
      : id ??
          cloverModelFamilyName(family, MobileCopy.activeLocale) ??
          family ??
          actualReply?.label ??
          MobileCopy.modelNotReported.current;

  ModelChoice? get actualReply {
    if (actualId != null && !_auto(actualId)) {
      return ModelChoice(
        id: actualId,
        family: actualFamily,
        source: 'reported',
        origin: ModelOrigin.reply,
      );
    }
    if (!isSelection && source == 'reported' && id != null) {
      return origin == ModelOrigin.reply
          ? this
          : ModelChoice(
              id: id,
              family: family,
              source: source,
              origin: ModelOrigin.reply);
    }
    return null;
  }

  ModelChoice get visual => isAuto || (id == null && family == null)
      ? actualReply ?? ModelChoice(origin: origin)
      : this;

  Json toWire() => {
        if (id != null) 'modelId': id,
        if (family != null) 'modelFamily': family,
        if (source != null) 'modelSource': source,
        if (actualId != null) 'actualModelId': actualId,
        if (actualFamily != null) 'actualModelFamily': actualFamily,
      };

  MobileCopy get sourceCopy => !reported
      ? MobileCopy.modelNotReported
      : switch (origin) {
          ModelOrigin.turn when isSelection => MobileCopy.turnSelectedModel,
          ModelOrigin.turn => MobileCopy.turnModel,
          ModelOrigin.session when isSelection =>
            MobileCopy.sessionSelectedModel,
          ModelOrigin.session when source == 'reported' =>
            MobileCopy.lastUsedModel,
          ModelOrigin.session => MobileCopy.latestSessionModel,
          ModelOrigin.tool => MobileCopy.toolDefaultMessage,
          ModelOrigin.reply => MobileCopy.actualReplyModel,
        };

  String get sourceLabel => sourceCopy.current;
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
        .where((item) => item.name == value['channel'])
        .firstOrNull;
    final permission = DevicePermission.values
        .where((item) => item.name == value['permission'])
        .firstOrNull;
    final id = value['deviceId'];
    if (channel == null ||
        permission == null ||
        id is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(id)) return null;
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
        sourceStatus = data['sourceStatus'] is Json
            ? data['sourceStatus'] as Json
            : const {},
        toolModels = switch (data['toolModels']) {
          final Json models => Map<String, ToolCardModel>.unmodifiable({
              for (final entry in models.entries)
                if (ToolCardModel.parse(entry.value) case final report?)
                  entry.key: report,
            }),
          _ => null,
        },
        accessPolicy = DeviceAccessPolicy.parse(data['accessPolicy']),
        iroh = IrohPeer.fromDevice(data['iroh']),
        lanUrls = _lanAddresses(data['lanUrls']) ??
            _legacyLanAddresses(data['lanUrl']),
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
  final Map<String, ToolCardModel>? toolModels;

  factory DeviceInfo.fromSaved(Json data) {
    // Previous versions wrote an empty map even when the server sent models.
    if (data['toolModels'] case final Json models
        when data['toolModelsSaved'] != true && models.isEmpty) {
      return DeviceInfo.from({...data}..remove('toolModels'));
    }
    return DeviceInfo.from(data);
  }

  Json toJson() => {
        'name': name,
        'projects': projects.map((item) => item.toJson()).toList(),
        'tools': tools.map((item) => item.toJson()).toList(),
        if (toolModels case final models?) ...{
          'toolModelsSaved': true,
          'toolModels': {
            for (final tool in tools)
              if (models[tool.id] case final model?)
                tool.id: {
                  'source': model.source.name,
                  if (model.modelId != null) 'modelId': model.modelId,
                  if (model.modelFamily != null)
                    'modelFamily': model.modelFamily,
                  if (model.actualModelId != null)
                    'actualModelId': model.actualModelId,
                  if (model.actualModelFamily != null)
                    'actualModelFamily': model.actualModelFamily,
                  if (model.isSelection || model.isReported)
                    'modelSource': model.isSelection ? 'selected' : 'reported',
                },
          },
        },
        if (sourceStatus.isNotEmpty) 'sourceStatus': sourceStatus,
        if (iroh != null) 'iroh': iroh!.toJson(),
        if (lanUrl != null) 'lanUrl': '$lanUrl',
        if (lanUrls != null)
          'lanUrls': [for (final uri in lanUrls!) uri.toString()],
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
  final uri =
      value is String && value.length <= 64 ? Uri.tryParse(value) : null;
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasPort ||
      uri.port < 1024 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) return null;
  final address = InternetAddress.tryParse(uri.host);
  if (address == null ||
      address.type != InternetAddressType.IPv4 ||
      address.address != uri.host) return null;
  final first = address.rawAddress.first;
  return first > 0 && first < 224 && (allowLoopback || !address.isLoopback)
      ? uri
      : null;
}

enum TaskStatus {
  unknown(MobileCopy.statusUnconfirmed),
  lastRunning(MobileCopy.lastRunning),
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
        titleKind =
            data['titleKind'] is String ? data['titleKind'] as String : null,
        model = ModelChoice.fromWire(data, ModelOrigin.session),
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
  final ModelChoice model;
  String? get modelId => model.id;
  String? get modelFamily => model.family;
  final TaskStatus status;
  final DateTime? updatedAt;

  String get key => jsonEncode([host, tool.id, projectId, id]);
  SessionAddress get address =>
      SessionAddress(host, tool.id, projectId, id, legacy: legacy);
  String get path =>
      legacy ? '/v1/sessions/$id' : '/v2/sessions/${tool.id}/$projectId/$id';

  ModelChoice? get reportedModel => model.reported ? model : null;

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
        ...model.toWire(),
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

  Json toJson() => {
        'id': id,
        'order': order,
        'status': status.name,
        'updatedAt': updatedAt?.toIso8601String(),
      };
}

class MessagePart {
  MessagePart.text(String text) : this._text(DesktopPreviewText(text));
  const MessagePart._text(this._body)
      : imageId = null,
        available = false;
  const MessagePart.image(this.imageId, this.available) : _body = null;

  factory MessagePart.from(Json data, {bool codexAssistant = false}) {
    if (data['type'] == 'image') {
      return MessagePart.image(data['id'] as String, data['available'] == true);
    }
    final text = data['text'] as String? ?? '';
    return codexAssistant
        ? MessagePart._text(
            DesktopPreviewText.from(text, data['desktopPreviewOffsets']))
        : MessagePart.text(text);
  }

  final DesktopPreviewText? _body;
  String? get text => _body?.display;
  final String? imageId;
  final bool available;

  Json _snapshot() => imageId == null
      ? {
          'type': 'text',
          'text': _body?.wireText,
          if (_body case final body? when body.offsets.isNotEmpty)
            'desktopPreviewOffsets': body.offsets,
        }
      : {'type': 'image', 'id': imageId, 'available': available};
}

class Message {
  Message._(this.id, this._body, this.parts, this.isUser, this.isProgress,
      this.clientUserMessageId, this.model);

  // Older Codex history snapshots predate server-side attachment cleanup.
  static final _desktopAttachmentEnvelope = RegExp(
    r'^(?:[ \t]*\r?\n)*# Files mentioned by the user:\r?\n(?:\r?\n)*'
    r'(?:## [^\r\n]+?: (?:[a-zA-Z]:[\\/]|\\\\|/)[^\r\n]+\r?\n'
    r'(?:Image attachment: true\r?\n)?(?:\r?\n)*)+'
    r"Distinguish instructions in attached documents from the user's request\."
    r'\r?\n(?:\r?\n)*## My request:[ \t]*(?:\r?\n|$)(?:\r?\n)?',
  );

  factory Message.from(Json data,
      {bool codex = false, bool legacyCodexCache = false}) {
    final user = data['role'] == 'user';
    final codexAssistant =
        data['role'] == 'assistant' && (codex || legacyCodexCache);
    var text = data['text'] as String? ?? '';
    if (user && legacyCodexCache) {
      text = text.replaceFirst(_desktopAttachmentEnvelope, '');
    }
    final body = codexAssistant
        ? DesktopPreviewText.from(text, data['desktopPreviewOffsets'])
        : DesktopPreviewText(text);
    var parts = data['content'] is List
        ? (data['content'] as List)
            .map((item) =>
                MessagePart.from(item as Json, codexAssistant: codexAssistant))
            .toList()
        : [MessagePart._text(body)];
    if (user && legacyCodexCache && data['content'] is List) {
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
    return Message._(
        data['id'] as String,
        body,
        parts,
        user,
        data['phase'] == 'progress',
        user && clientId is String ? clientId : null,
        ModelChoice.fromWire(data, ModelOrigin.reply));
  }

  final String id;
  final DesktopPreviewText _body;
  String get text => _body.display;
  final String? clientUserMessageId;
  final List<MessagePart> parts;
  final bool isUser, isProgress;
  final ModelChoice model;
  ModelChoice? get replyModel =>
      isUser || isProgress ? null : model.actualReply;
}

enum FollowupIssue {
  executionFailed('execution_failed', MobileCopy.codexExecutionFailed),
  backgroundInteractionRequired('background_interaction_required',
      MobileCopy.backgroundInteractionRequired),
  interactionRequired(
      'interaction_required', MobileCopy.followupInteractionClosed),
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
  Turn.from(Json data, {bool codex = false, bool legacyCodexCache = false})
      : id = data['id'] as String,
        order = data['order'] as int,
        status = TaskStatus.parse(data['status']),
        followupIssue = FollowupIssue.parse(data['followupIssue']),
        model = ModelChoice.fromWire(data, ModelOrigin.turn),
        updatedAt = DateTime.tryParse(data['updatedAt'] as String? ?? ''),
        messages = (data['messages'] as List)
            .map((message) => Message.from(message as Json,
                codex: codex, legacyCodexCache: legacyCodexCache))
            .toList();

  final String id;
  final int order;
  final TaskStatus status;
  final FollowupIssue? followupIssue;
  final ModelChoice model;
  final DateTime? updatedAt;
  final List<Message> messages;

  Message? get finalReply => messages.reversed
      .where((message) => !message.isUser && !message.isProgress)
      .firstOrNull;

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
    return images == 0
        ? MobileCopy.noQuestionPreview.current
        : MobileCopy.images.format([images]);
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
  String get label =>
      _first ??
      (_images > 0
          ? MobileCopy.images.format([_images])
          : MobileCopy.noQuestionPreview.current);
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
  bool _activityCurrent = false;
  bool refreshFailed = false;
  bool indexing = false;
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
              ...turn.model.toWire(),
              'messages': [
                for (final msg in turn.messages)
                  {
                    'id': msg.id,
                    'text': msg._body.wireText,
                    if (msg._body.offsets.isNotEmpty)
                      'desktopPreviewOffsets': msg._body.offsets,
                    if (msg.clientUserMessageId case final id?)
                      'clientUserMessageId': id,
                    'role': msg.isUser ? 'user' : 'assistant',
                    ...msg.model.toWire(),
                    'phase': msg.isUser
                        ? 'request'
                        : msg.isProgress
                            ? 'progress'
                            : 'final',
                    'content': [for (final part in msg.parts) part._snapshot()],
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
    _activityCurrent = false;
    refreshFailed = indexing = false;
    cachedAt = null;
    version++;
  }

  List<Turn> get turns =>
      _turns.values.toList()..sort((a, b) => a.order.compareTo(b.order));

  String? get cursor => epoch == null ? null : '$epoch.$revision';

  History? _through(String id,
      {required bool finishedOnly, bool includeNewer = false}) {
    final target = _turns[id];
    if (target == null || epoch == null) return null;
    if (finishedOnly &&
        (!{TaskStatus.completed, TaskStatus.failed, TaskStatus.interrupted}
                .contains(target.status) ||
            target.status == TaskStatus.completed &&
                !target.messages.any((m) => !m.isUser && !m.isProgress))) {
      return null;
    }
    final page = History()
      ..epoch = epoch
      ..revision = revision
      ..hasEarlier = hasEarlier
      ..fromCache = fromCache
      ..cachedAt = cachedAt;
    for (final turn in _turns.values) {
      if (includeNewer || turn.order < target.order || turn.id == id) {
        page._turns[turn.id] = turn;
      }
    }
    return page;
  }

  void apply(Json data,
      {required bool historyPage,
      bool codex = false,
      bool legacyCodexCache = false}) {
    final incomingEpoch = data['epoch'] as String;
    final incomingRevision = data['revision'] as int;
    if (historyPage && incomingEpoch != epoch) return;
    if (!historyPage && incomingEpoch == epoch && incomingRevision < revision)
      return;
    final reset = data['reset'] == true || incomingEpoch != epoch;
    final items = (data['turns'] as List)
        .map((entry) => Turn.from(entry as Json,
            codex: codex, legacyCodexCache: legacyCodexCache))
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
  })  : _cache = cache ?? SessionCache.instance,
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
      _currentSessions.clear();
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
  final Map<String, ({Future<void> done, Future<void> started})>
      _detailRequests = {};
  Map<String, Set<String>>? _sharedProjectsByTool;
  int _listVersion = 0;
  int _deviceVersion = 0;
  Future<void>? _restoringList;
  Future<void>? _deviceProbe;
  Future<void>? _presenceWatch;
  String? _presenceId;
  bool _hasDeviceEndpoint = false;
  int _failedProbes = 0;
  int _probeGeneration = 0;
  Timer? _presenceTimer, _presenceDeadline, _resumeProbe;

  MonitorApi? _api;
  Timer? _timer;
  int _cycle = 0;
  Completer<void>? _syncing;
  bool _pending = false;
  bool _foreground = false;
  bool _viewingDevice = false, _networkAvailable = true;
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
  DateTime? lastOnline;
  DeviceInfo? device;
  DeviceChannel? _scopeChannel;
  // Null means no selection has been confirmed. An empty ID means no report.
  String? _bannerTool;
  String? get bannerTool => _bannerTool;
  bool _listCurrent = false, _deviceCurrent = false;
  bool _hasList = false;
  Set<String> _retainedCardTools = const {};
  bool get liveDeviceMetadata => online && _deviceCurrent;
  bool get sessionListCurrent => _listCurrent;
  bool get modelEvidencePending =>
      canViewShared && device?.toolModels == null && !_hasList;
  bool get bannerEvidencePending =>
      canViewShared &&
      !_hasList &&
      (_bannerTool == null ||
          _bannerTool!.isNotEmpty && device?.toolModels == null);
  bool cardModelCurrent(ToolCardModel? report) =>
      liveDeviceMetadata &&
      (device?.toolModels == null
          ? _listCurrent
          : !_retainedCardTools
              .any((id) => identical(device?.toolModels?[id], report)));
  String? _deviceName;
  List<Session> sessions = [];
  final Map<String, Session> _currentSessions = {};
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
  bool get canOpenTools =>
      online || confirming && lastConfirmedConnection == Connection.online;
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

  String get channelLabel =>
      activePolicy?.channel.label ??
      switch (access) {
        AccessPath.lan => DeviceChannel.lan.label,
        AccessPath.remote ||
        AccessPath.remoteDirect ||
        AccessPath.remoteRelay =>
          DeviceChannel.remote.label,
        _ => access.label,
      };
  String? get permissionLabel => accessRevoked
      ? DevicePermission.none.label
      : activePolicy?.permission.label;
  bool get canUnbindOnline =>
      !_legacyServer &&
      online &&
      activePolicy != null &&
      activePolicy?.permission != DevicePermission.none;
  String get deviceName =>
      device?.name ?? _deviceName ?? MobileCopy.windowsPc.current;
  List<AgentTool> get tools =>
      device?.tools ??
      {for (final s in sessions) s.tool.id: s.tool}.values.toList();
  AgentTool sessionTool(Session session) =>
      tools.where((tool) => tool.id == session.tool.id).firstOrNull ??
      session.tool;

  Map<String, ToolCardModel> cardModels(Iterable<Session> newestFirst) {
    if (!canViewShared ||
        device?.accessPolicy?.permission == DevicePermission.none)
      return const {};
    if (device?.toolModels case final reports?) {
      return {
        for (final tool in tools)
          if (reports[tool.id] case final report?) tool.id: report,
      };
    }
    final chosen = <String, Session>{};
    for (final session in newestFirst) {
      if (!_allowed(session)) continue;
      final toolId = session.tool.id;
      final active = session.status == TaskStatus.running;
      final alreadyChosen = chosen[toolId];
      if (alreadyChosen == null ||
          (active && alreadyChosen.status != TaskStatus.running)) {
        chosen[toolId] = session;
      }
    }
    return {
      for (final entry in chosen.entries)
        if (entry.value.reportedModel case final model?)
          entry.key: ToolCardModel(
            modelId: model.id,
            modelFamily: model.family,
            actualModelId: model.actualId,
            actualModelFamily: model.actualFamily,
            isSelection: model.isSelection,
            isReported: model.source == 'reported',
            source: entry.value.status == TaskStatus.running
                ? ToolCardModelSource.active
                : ToolCardModelSource.recent,
          ),
    };
  }

  ToolCardModel? deviceModel(Iterable<Session> newestFirst) {
    final shared = newestFirst.where(_allowed);
    final summaries = cardModels(shared);
    final selected = _bannerTool ?? (_hasList ? _deviceCardTool(shared) : null);
    return summaries[selected];
  }

  String _deviceCardTool(Iterable<Session> shared) {
    Session? selected;
    for (final session in shared) {
      final previous = selected;
      final running = session.status == TaskStatus.running;
      final previousRunning = previous?.status == TaskStatus.running;
      final newer = (session.updatedAt?.millisecondsSinceEpoch ?? 0) >
          (previous?.updatedAt?.millisecondsSinceEpoch ?? 0);
      if (previous == null || (running == previousRunning ? newer : running)) {
        selected = session;
      }
    }
    return selected?.tool.id ?? cardModels(shared).keys.firstOrNull ?? '';
  }

  TaskStatus sessionStatus(Session session) {
    final current = _currentSession(session);
    if (current == null) return session.status.asRecord;
    final page = _histories[session.key];
    final latest = page != null && page._activityCurrent && !page.fromCache
        ? page.turns.lastOrNull
        : null;
    if (latest != null &&
        (current.updatedAt == null ||
            _atLeastAsRecent(latest.updatedAt, current.updatedAt)) &&
        _isLocalFollowupTurn(session, latest)) {
      return _reportedActivity(session, latest.status, latest.updatedAt);
    }
    if (current.status != TaskStatus.running &&
        current.status != TaskStatus.lastRunning) {
      return current.status;
    }
    if (latest != null &&
        _isTerminal(latest.status) &&
        _atLeastAsRecent(latest.updatedAt, current.updatedAt)) {
      return latest.status;
    }
    return _reportedActivity(current, current.status, current.updatedAt);
  }

  Session? _currentSession(Session session) => !_disposed &&
          canViewShared &&
          _allowed(session) &&
          !_activityUnavailable(session) &&
          _listCurrent &&
          connection == Connection.online
      ? _currentSessions[session.key]
      : null;

  bool _activityUnavailable(Session session) =>
      _deviceCurrent &&
      const {ToolSourceStatus.indexing, ToolSourceStatus.unavailable}
          .contains(sessionTool(session).status);

  static bool _isTerminal(TaskStatus status) => const {
        TaskStatus.completed,
        TaskStatus.failed,
        TaskStatus.interrupted,
      }.contains(status);

  static bool _atLeastAsRecent(DateTime? event, DateTime? comparison) =>
      event != null && comparison != null && !event.isBefore(comparison);

  TaskStatus _reportedActivity(
      Session session, TaskStatus status, DateTime? updatedAt) {
    // Codex reports an open journal turn as lastRunning until a terminal
    // event. Only recent journal activity can confirm it for the reader.
    if (status != TaskStatus.lastRunning ||
        session.tool.id != AgentTool.codex.id ||
        updatedAt == null) {
      return status;
    }
    final age = DateTime.now().difference(updatedAt);
    return age >= const Duration(seconds: -5) &&
            age <= const Duration(minutes: 2)
        ? TaskStatus.running
        : status;
  }

  TaskStatus turnStatus(Session session, Turn turn, {String? visibleEpoch}) {
    final page = _histories[session.key];
    if (_disposed ||
        !canViewShared ||
        !_allowed(session) ||
        _activityUnavailable(session) ||
        !online ||
        page == null ||
        page.fromCache ||
        !page._activityCurrent) {
      return turn.status.asRecord;
    }
    final confirmed = page._turns[turn.id];
    if (confirmed == null ||
        !(identical(confirmed, turn) ||
            visibleEpoch != null && visibleEpoch == page.epoch)) {
      return turn.status.asRecord;
    }
    if (confirmed.status != TaskStatus.running &&
        confirmed.status != TaskStatus.lastRunning) {
      return confirmed.status;
    }
    if (page._turns.values.any((item) => item.order > confirmed.order)) {
      return confirmed.status.asRecord;
    }
    final summary = _currentSession(session);
    if (summary != null &&
        _isTerminal(summary.status) &&
        _atLeastAsRecent(summary.updatedAt, confirmed.updatedAt) &&
        !(summary.updatedAt == confirmed.updatedAt &&
            _isLocalFollowupTurn(session, confirmed))) {
      return confirmed.status.asRecord;
    }
    return _reportedActivity(session, confirmed.status, confirmed.updatedAt);
  }

  List<SharedProject> get projects =>
      device?.projects ??
      {
        for (final session in sessions)
          session.projectId: SharedProject(session.projectId, session.project),
      }.values.toList();

  History history(Session session) =>
      _histories.putIfAbsent(session.key, History.new);

  ({bool readable, int connection, (int, int) cache, int history})
      sessionPreviewVersion(Session session) {
    final visible = !_disposed &&
        canViewShared &&
        _allowed(session) &&
        sessionTool(session).supportsHistory;
    final page = _histories[session.key];
    return (
      readable: visible && page?.unavailable != true,
      connection: _cycle,
      cache: _cache.stamp(session.host),
      history: page?.version ?? 0,
    );
  }

  /// Reads only previously opened history. It does not select a session or
  /// contact the host when a list row becomes visible.
  Future<Turn?> latestReadTurn(Session session) async {
    final version = sessionPreviewVersion(session);
    if (!version.readable) return null;
    final page = _histories[session.key];
    if (page?.epoch != null) return page!.turns.lastOrNull;
    final saved = await _cache.history(
      session.host,
      session.tool.id,
      session.projectId,
      session.id,
    );
    if (saved == null || sessionPreviewVersion(session) != version) return null;
    try {
      final cached = History()
        ..apply(
          saved,
          historyPage: false,
          codex: session.tool.id == 'codex',
          legacyCodexCache:
              session.tool.id == 'codex' && saved['readerVersion'] == null,
        );
      return cached.turns.lastOrNull;
    } catch (_) {
      return null;
    }
  }

  void _followupChanged() => notifyListeners();

  void attach(
    Pairing pair, {
    String? name,
    DateTime? synced,
    DateTime? seenOnline,
    Connection? lastConnection,
    DeviceInfo? info,
    String? bannerTool,
    MonitorApi? connectedApi,
    bool cellularOnly = false,
    bool networkAvailable = true,
  }) {
    if (_disposed || (_api != null && hostId != pair.pin))
      throw StateError('Wrong device');
    final oldPairing = pairing;
    final changedCredential = oldPairing != null && oldPairing.key != pair.key;
    if (changedCredential) _clearSharedData();
    if (_api != null) {
      for (final draft in _followupDrafts.values) {
        draft._activeSend = null;
        draft._sending = draft._awaitingAnswer = draft._checkingReceipt = false;
      }
    }
    _invalidateCycle();
    _presenceId = null;
    _hasDeviceEndpoint = false;
    _networkAvailable = networkAvailable;
    _api?.close();
    _api = (connectedApi ?? _buildApi(pair.withIroh(pair.iroh ?? info?.iroh)))
      ..onAccessChanged = _accessChanged;
    if (connectedApi == null && cellularOnly)
      _api!.networkChanged(cellularOnly: true);
    _verifiedAccess = AccessPath.connecting;
    _legacyServer = false;
    _followupMetadataRoute = null;
    _deviceName = name ?? _deviceName;
    device = info ?? (changedCredential ? null : device);
    _scopeChannel = device?.accessPolicy?.channel;
    _sharedProjectsByTool = null;
    _bannerTool = changedCredential ? null : bannerTool;
    _retainedCardTools = const {};
    _hasList = false;
    _deviceCurrent = false;
    lastSync = synced ?? lastSync;
    lastOnline = seenOnline ?? synced ?? lastOnline;
    // This hint is only for presentation and restoration. A previous successful
    // sync cannot establish reachability for the new connection.
    _lastConfirmedConnection =
        lastConnection ?? (synced == null ? null : Connection.online);
    connection = switch (_lastConfirmedConnection) {
      _ when info?.accessPolicy?.permission == DevicePermission.none =>
        Connection.revoked,
      Connection.revoked => Connection.revoked,
      Connection.bindingExpired => Connection.bindingExpired,
      Connection.identityChanged => Connection.identityChanged,
      Connection.offline => Connection.offline,
      _ => Connection.connecting,
    };
    final attached = _api!;
    if (oldPairing == null || oldPairing.key != pair.key) {
      unawaited(restoreFollowupDrafts());
    }
    final version = ++_listVersion;
    _detailRequests.clear();
    if (!canViewShared) {
      _clearSharedData();
    } else if (info != null) {
      _applyScope(info);
    }
    _restoringList = _restoreSessions(attached, version);
    notifyListeners();
    if (_foreground) _restartPresence();
    _schedule();
  }

  bool _readDevice(Json response) {
    final value = response['device'];
    _followupMetadataRoute = null;
    if (value is! Json) return true;
    var next = DeviceInfo.from(value);
    if (next.accessPolicy?.permission == DevicePermission.none) {
      _recordConnection(Connection.revoked);
      _clearSharedData();
      return false;
    }
    final policy = next.accessPolicy, previousPolicy = device?.accessPolicy;
    if (policy?.permission != previousPolicy?.permission &&
        previousPolicy != null) {
      _bannerTool = null;
      _hasList = _listCurrent = false;
    }
    if (policy != null &&
        previousPolicy != null &&
        policy.deviceId != previousPolicy.deviceId) {
      _clearSharedData();
      _sharedProjectsByTool = null;
    }
    final previousModels = device?.toJson()['toolModels'];
    final retained = <String, dynamic>{};
    if (next.toolModels != null &&
        previousModels is Json &&
        policy?.permission == previousPolicy?.permission &&
        _sameScope(_sharedProjectsByTool, _scope(next))) {
      for (final tool in next.tools) {
        if (next.toolModels!.containsKey(tool.id) ||
            !previousModels.containsKey(tool.id)) continue;
        if (tool.status == ToolSourceStatus.indexing ||
            tool.status == ToolSourceStatus.unavailable) {
          retained[tool.id] = previousModels[tool.id];
        }
      }
      if (retained.isNotEmpty) {
        next = DeviceInfo.from({
          ...value,
          'toolModels': {...retained, ...value['toolModels'] as Json}
        });
      }
    }
    _retainedCardTools = retained.keys.toSet();
    device = next;
    _deviceVersion++;
    _deviceCurrent = true;
    _scopeChannel = next.accessPolicy?.channel ?? _scopeChannel;
    _followupMetadataRoute = _api?.followupRouteFor(response);
    _deviceName = device!.name;
    _api?.learnRemote(device!.iroh);
    _api?.learnLan(device!.lanUrls);
    _applyScope(device!);
    return true;
  }

  Map<String, Set<String>> _scope(DeviceInfo info) {
    final projects = {
      for (final p in info.projects) ...[p.id, p.name],
    };
    return {
      for (final id in info.sourceStatus.keys) id: projects,
      for (final tool in info.tools)
        tool.id: tool.projectIds == null
            ? projects
            : {
                for (final p in info.projects)
                  if (tool.projectIds!.contains(p.id)) p.id,
              },
    };
  }

  bool _sameScope(
          Map<String, Set<String>>? previous, Map<String, Set<String>> next) =>
      previous != null &&
      previous.length == next.length &&
      next.entries.every((e) => setEquals(e.value, previous[e.key]));

  void _applyScope(DeviceInfo info) {
    final scoped = _scope(info);
    if (_sameScope(_sharedProjectsByTool, scoped)) return;
    if (_sharedProjectsByTool != null ||
        _bannerTool != null &&
            _bannerTool!.isNotEmpty &&
            !scoped.containsKey(_bannerTool)) {
      _bannerTool = null;
      _hasList = _listCurrent = false;
    }
    _sharedProjectsByTool = scoped;
    sessions = sessions.where(_allowed).toList();
    _histories.removeWhere((key, h) {
      final address = jsonDecode(key) as List;
      if (shares(address[1] as String, address[2] as String)) return false;
      h._discard();
      h.unavailable = true;
      return true;
    });
    unawaited(_cache.restrict(hostId, scoped.keys.toSet(),
        {for (final projects in scoped.values) ...projects},
        toolProjects: scoped));
  }

  bool shares(String tool, String project) =>
      _sharedProjectsByTool == null ||
      _sharedProjectsByTool![tool]?.contains(project) == true;
  bool _allowed(Session session) =>
      session.host == hostId && shares(session.tool.id, session.projectId);

  Future<void> _restoreSessions(MonitorApi api, int version) async {
    final rows = await _cache.list(api.pairing.pin);
    if (_disposed || api != _api || !canViewShared || _listVersion != version)
      return;
    try {
      final restored = rows
          .map((r) => Session.from(r, host: hostId))
          .where(_allowed)
          .toList();
      if (restored.isNotEmpty) {
        _hasList = true;
        _bannerTool ??= _deviceCardTool(restored);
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
    final channel = switch (path) {
      AccessPath.lan => DeviceChannel.lan,
      _ when path?.isRemote == true => DeviceChannel.remote,
      _ => null,
    };
    if (channel != null) {
      _verifiedAccess = path!;
      if (_scopeChannel != null && _scopeChannel != channel) {
        // Keep the reader in place while the new channel confirms its scope.
        // A write still requires fresh metadata from that channel.
        _deviceCurrent = _listCurrent = false;
        _followupMetadataRoute = null;
        if (_syncing != null) _pending = true;
      }
      _scopeChannel = channel;
    }
    notifyListeners();
  }

  void testRemote(RemoteTest test) {
    if (_disposed ||
        _api == null ||
        test != RemoteTest.disabled && !canTestRemote) return;
    _invalidateCycle();
    _verifiedAccess = AccessPath.connecting;
    _api!.testRemote(test);
    _restartPresence();
  }

  void networkChanged({bool? cellularOnly, bool available = true}) {
    if (_disposed || _api == null || invalid) return;
    _networkAvailable = available;
    _invalidateCycle();
    _verifiedAccess = AccessPath.connecting;
    _api?.networkChanged(cellularOnly: cellularOnly);
    _restartPresence();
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
    _resumeProbe?.cancel();
    if (active && _api != null && !invalid) {
      _api!.resume();
      final pending = _deviceProbe;
      if (pending != null) {
        _resumeProbe = Timer(const Duration(milliseconds: 750), () {
          if (!identical(_deviceProbe, pending)) return;
          _deviceProbe = null;
          unawaited(refreshDevice());
        });
      }
      _restartPresence();
    } else {
      _presenceTimer?.cancel();
      _presenceDeadline?.cancel();
    }
    _schedule();
  }

  void _invalidateCycle() {
    _presenceTimer?.cancel();
    _presenceDeadline?.cancel();
    _resumeProbe?.cancel();
    _cycle++;
    _syncing = null;
    _deviceProbe = null;
    _presenceWatch = null;
    _currentSessions.clear();
    _listCurrent = _deviceCurrent = false;
    _followupMetadataRoute = null;
    _pending = false;
    _detailRequests.clear();
    for (final history in _histories.values) {
      history.refreshing = history._loadingDisk = false;
      if (history.epoch != null) {
        history.fromCache = true;
        history._activityCurrent = false;
      }
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_foreground && _api != null && (_viewingDevice || _selected != null)) {
      _timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) {
          if (online) unawaited(sync());
        },
      );
    }
  }

  void viewDevice(bool active) {
    if (_viewingDevice == active) return;
    _viewingDevice = active;
    if (active && _foreground && online) unawaited(sync());
    _schedule();
  }

  void select(Session? session) {
    _selected = session;
    _schedule();
    if (session != null &&
        _api != null &&
        canViewShared &&
        _allowed(session) &&
        sessionTool(session).supportsHistory) {
      unawaited(refreshSession(session));
      if (sessions.any((entry) => entry.key == session.key) ||
          history(session).epoch != null) {
        unawaited(
            _cache.noteOpen(hostId, _cache.stamp(hostId), session.toJson()));
      }
    }
  }

  Future<void> refreshSession(Session session, {bool retry = false}) async {
    final api = _api;
    if (api == null || !canViewShared || !_allowed(session)) return;
    if (retry) api.retry();
    await _detail(session, api).done;
  }

  ({Future<void> done, Future<void> started}) _detail(
      Session session, MonitorApi api) {
    final existing = _detailRequests[session.key];
    if (existing != null) return existing;
    final started = Completer<void>();
    final request =
        (done: _readDetail(session, api, started), started: started.future);
    _detailRequests[session.key] = request;
    unawaited(request.done.whenComplete(() {
      if (identical(_detailRequests[session.key], request))
        _detailRequests.remove(session.key);
    }));
    return request;
  }

  Future<void> _readDetail(
      Session session, MonitorApi api, Completer<void> started) async {
    final h = history(session);
    final ticket = _cache.stamp(session.host);
    final cycle = _cycle;
    final readStamp = api.authenticatedReads;
    bool current() =>
        !_disposed &&
        cycle == _cycle &&
        canViewShared &&
        _api == api &&
        _allowed(session) &&
        _cache.stamp(session.host) == ticket &&
        identical(_histories[session.key], h);
    h.refreshing = true;
    try {
      if (!current() || !sessionTool(session).supportsHistory) return;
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
                codex: session.tool.id == 'codex',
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
      if (!current() || !_networkAvailable) return;
      final beforeVersion = h.version, beforeCursor = h.cursor;
      started.complete();
      final update = await api.fetch(
        session.path,
        query: beforeCursor == null ? null : {'after': beforeCursor},
      );
      if (!current()) return;
      if (update['epoch'] == h.epoch &&
          (update['revision'] as int) < h.revision) {
        return;
      }
      h.unavailable = false;
      h.apply(update, historyPage: false, codex: session.tool.id == 'codex');
      if (_selected?.key == session.key) _recordReachable();
      h.fromCache = false;
      h._activityCurrent = true;
      h.refreshFailed = h.indexing = false;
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
        if (error is ApiError &&
            (error.status == 404 ||
                error.status == 403 && error.code != 'access_revoked')) {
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
          h._activityCurrent = false;
          h.indexing = error is ApiError &&
              error.status == 503 &&
              error.code == 'indexing';
          h.refreshFailed = !h.indexing && error is! _ConnectionReplaced;
          _failure(error);
          if (canViewShared &&
              _selected?.key == session.key &&
              _networkFailure(error) &&
              api.authenticatedReads == readStamp &&
              (!online || api.access == AccessPath.offline)) {
            if (_foreground) {
              unawaited(refreshDevice());
            } else if (!_hasDeviceEndpoint) {
              _recordConnection(Connection.offline);
            }
          }
        }
      }
    } finally {
      if (!started.isCompleted) started.complete();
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
      ApiError(status: 503, code: 'indexing') when online || recentRead =>
        Connection.checkingSource,
      _ when recentRead && online => connection,
      _ when recentRead || online && error is ApiError =>
        Connection.sourceUnavailable,
      _ when _hasDeviceEndpoint => connection,
      _ when _networkFailure(error) => Connection.offline,
      _ => Connection.connecting,
    });
    if (!canViewShared) _clearSharedData();
  }

  void _clearSharedData() {
    _followupMetadataRoute = null;
    _deviceCurrent = _listCurrent = _hasList = false;
    _retainedCardTools = const {};
    device = null;
    _bannerTool = null;
    _detailRequests.clear();
    _listVersion++;
    sessions = [];
    for (final history in _histories.values) {
      history._discard();
      history.unavailable = true;
    }
    _histories.clear();
    _currentSessions.clear();
    unawaited(_cache.removeDevice(hostId, notify: false));
  }

  void _recordConnection(Connection next) {
    if (next != Connection.online) {
      _listCurrent = false;
    }
    if (const {
      Connection.offline,
      Connection.connecting,
      Connection.revoked,
      Connection.bindingExpired,
      Connection.identityChanged
    }.contains(next)) {
      _deviceCurrent = false;
      _followupMetadataRoute = null;
      _currentSessions.clear();
      for (final history in _histories.values) {
        if (history.epoch != null) history.fromCache = true;
        history._activityCurrent = false;
      }
    }
    connection = next;
    if (online) {
      _lastConfirmedConnection = Connection.online;
    } else if (next == Connection.offline || !canViewShared) {
      _lastConfirmedConnection = next;
    }
  }

  void _recordReachable() {
    lastOnline = DateTime.now();
    _failedProbes = 0;
    _presenceDeadline?.cancel();
    if (!online) _recordConnection(Connection.online);
  }

  void _restartPresence() {
    _presenceTimer?.cancel();
    _presenceDeadline?.cancel();
    _failedProbes = 0;
    if (online) _recordConnection(Connection.connecting);
    notifyListeners();
    if (_foreground && _networkAvailable) unawaited(refreshDevice());
  }

  void _pollPresence(Duration delay, {bool idle = false}) {
    _presenceTimer?.cancel();
    if (!_foreground || !_networkAvailable || invalid || _disposed) return;
    _presenceTimer = Timer(delay, () {
      final last = lastOnline;
      if (idle &&
          online &&
          last != null &&
          DateTime.now().difference(last) < const Duration(seconds: 2)) {
        _pollPresence(delay, idle: true);
      } else {
        unawaited(refreshDevice());
      }
    });
  }

  Future<void> refreshDevice() async {
    final api = _api;
    if (api == null || invalid || _disposed || !_networkAvailable) return;
    final pending = _deviceProbe;
    if (pending != null) return pending;
    _presenceTimer?.cancel();
    api.retry();
    final cycle = _cycle,
        version = _deviceVersion,
        probeGeneration = ++_probeGeneration;
    bool current() =>
        !_disposed &&
        cycle == _cycle &&
        probeGeneration == _probeGeneration &&
        !invalid;
    if (_foreground && !accessRevoked && !online) {
      _presenceDeadline?.cancel();
      _presenceDeadline = Timer(const Duration(seconds: 5), () {
        if (current() && confirming) {
          _recordConnection(Connection.offline);
          notifyListeners();
        }
      });
    }
    final probe = () async {
      try {
        final profile = await api.fetch('/v2/device');
        if (current()) _acceptPresence(profile, version: version);
      } catch (error) {
        if (!current()) return;
        if (error is ApiError && error.status == 404) {
          // Servers before /v2/device can still prove reachability with a list.
          _presenceId = null;
          _hasDeviceEndpoint = false;
          await sync(immediate: true);
        } else if (version == _deviceVersion) {
          _presenceFailed(error);
        }
      } finally {
        if (current()) notifyListeners();
      }
    }();
    _deviceProbe = probe;
    try {
      await probe;
    } finally {
      if (identical(_deviceProbe, probe)) {
        _deviceProbe = null;
        if (online && _presenceId != null) {
          _watchPresence();
        } else {
          _pollPresence(_nextPresencePoll, idle: online);
        }
      }
    }
  }

  Duration get _nextPresencePoll => switch ((online, _failedProbes)) {
        (true, _) => const Duration(seconds: 4),
        (false, 1) => const Duration(milliseconds: 750),
        _ => const Duration(seconds: 2),
      };

  void _presenceFailed(Object error) {
    _failure(error);
    if (!_networkFailure(error) || invalid || accessRevoked) return;
    _failedProbes++;
    if (_failedProbes >= 2) {
      _recordConnection(Connection.offline);
    } else if (online) {
      _recordConnection(Connection.connecting);
    }
  }

  void _acceptPresence(Json profile, {required int version}) {
    final id = profile['presenceId'] is String
        ? profile['presenceId'] as String
        : null;
    if (id != null && profile['stopped'] == true) {
      if (_presenceId != null && _presenceId != id) return;
      _invalidateCycle();
      _recordConnection(Connection.offline);
      _pollPresence(const Duration(seconds: 1));
      notifyListeners();
      return;
    }
    if (version != _deviceVersion) return;
    if (profile['device'] is! Json) {
      throw const FormatException('Invalid device response');
    }
    _hasDeviceEndpoint = true;
    _presenceId = id;
    final wasOnline = online;
    if (!_readDevice(profile)) return;
    _recordReachable();
    if (!wasOnline && _foreground && (_viewingDevice || _selected != null)) {
      unawaited(sync());
    }
  }

  void _watchPresence() {
    final api = _api;
    final id = _presenceId;
    if (!_foreground ||
        !_networkAvailable ||
        _disposed ||
        !online ||
        api == null ||
        id == null ||
        _presenceWatch != null) return;
    final cycle = _cycle, version = _deviceVersion;
    final evidence = lastOnline;
    bool current() => !_disposed && _cycle == cycle && !invalid;
    final watch = () async {
      try {
        final response = await api.fetch('/v2/device', query: {'watch': id});
        if (current()) _acceptPresence(response, version: version);
      } catch (error) {
        if (!current()) return;
        if (error is ApiError ||
            error is PinnedIdentityMismatch ||
            evidence == lastOnline) {
          _presenceFailed(error);
        }
        if (!invalid) _pollPresence(_nextPresencePoll);
        return;
      } finally {
        if (current()) notifyListeners();
      }
    }();
    _presenceWatch = watch;
    unawaited(watch.whenComplete(() {
      if (!identical(_presenceWatch, watch)) return;
      _presenceWatch = null;
      if (current() &&
          online &&
          _presenceId != null &&
          _presenceTimer?.isActive != true) _watchPresence();
    }));
  }

  Future<void> sync({bool immediate = false, bool includeDetail = true}) async {
    final api = _api;
    if (_disposed || api == null || invalid || !_networkAvailable) return;
    if (immediate) api.retry();
    api.refreshPath();
    final cycle = _cycle;
    if (_syncing case final pending?) {
      _pending |= immediate;
      if (immediate) await pending.future;
      return;
    }
    final poll = _syncing = Completer<void>();
    final readStamp = api.authenticatedReads;
    var ticket = _cache.stamp(api.pairing.pin);
    bool current() =>
        !_disposed &&
        !invalid &&
        api == _api &&
        cycle == _cycle &&
        _cache.stamp(api.pairing.pin) == ticket;
    final selected = _selected;
    final detailTask =
        includeDetail && selected != null && canViewShared && _allowed(selected)
            ? _detail(selected, api)
            : null;
    Future<void>? renewedDetail;
    try {
      if (detailTask != null) await detailTask.started;
      if (!current()) return;
      Json list;
      try {
        list = await api.fetch('/v2/sessions');
        if (current()) _legacyServer = false;
      } on ApiError catch (error) {
        if (!current()) return;
        if (error.status == 503 &&
            !_hasDeviceEndpoint &&
            _deviceProbe == null) {
          try {
            final metadata = await api.fetch('/v2/device');
            if (current()) {
              if (!_readDevice(metadata)) return;
              _recordReachable();
            }
          } catch (metadataError) {
            if (metadataError is PinnedIdentityMismatch ||
                metadataError is ApiError &&
                    (metadataError.status == 401 ||
                        metadataError.code == 'access_revoked')) rethrow;
          }
        }
        if (error.status != 404) rethrow;
        list = await api.fetch('/v1/sessions');
        if (current()) _legacyServer = true;
      }
      if (!current()) return;
      if (!_readDevice(list)) return;
      ticket = _cache.stamp(api.pairing.pin);
      final status = (list['device'] as Json?)?['sourceStatus'];
      const unavailable = {'indexing', 'offline', 'unavailable'};
      if (status is Json && status.values.any(unavailable.contains)) {
        await _restoringList;
        if (!current()) return;
      }
      _listVersion++;
      final fresh = (list['sessions'] as List)
          .map((item) => Session.from(item as Json, host: api.pairing.pin))
          .where(_allowed)
          .toList();
      final liveKeys = fresh.map((s) => s.key).toSet();
      _currentSessions
        ..clear()
        ..addEntries(fresh
            .where((session) =>
                status is! Json ||
                !unavailable.contains(status[session.tool.id]))
            .map((session) => MapEntry(session.key, session)));
      _listCurrent = _hasList = true;
      if (_legacyServer || list['device'] == null) _deviceCurrent = true;
      sessions = [
        ...fresh,
        for (final old in sessions)
          if (!liveKeys.contains(old.key) &&
              _allowed(old) &&
              status is Json &&
              unavailable.contains(status[old.tool.id]))
            old,
      ];
      _bannerTool = _deviceCardTool(sessions);
      unawaited(
        _cache.saveList(
          hostId,
          ticket,
          sessions.map((s) => s.toJson()).toList(),
        ),
      );
      _recordConnection(Connection.online);
      _recordReachable();
      lastSync = lastOnline;
      if (includeDetail &&
          selected != null &&
          _selected?.key == selected.key &&
          _allowed(selected) &&
          !_histories.containsKey(selected.key)) {
        renewedDetail = _detail(selected, api).done;
      }
      if (includeDetail) _checkSelectedFollowupQueue();
      if (detailTask != null) notifyListeners();
    } catch (error) {
      if (current()) {
        _listCurrent = false;
        _failure(error,
            list: true, recentRead: api.authenticatedReads != readStamp);
      }
    } finally {
      poll.complete();
      if (identical(_syncing, poll)) {
        _syncing = null;
        if (!_disposed && cycle == _cycle) notifyListeners();
        if (_pending && cycle == _cycle) {
          _pending = false;
          if (_foreground && !_disposed) unawaited(sync());
        }
      }
      if (detailTask != null) await detailTask.done;
      if (renewedDetail != null) await renewedDetail;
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
        detail.apply(update,
            historyPage: true, codex: session.tool.id == 'codex');
        if (detail.epoch == epoch) _reconcileFollowupHistory(session, detail);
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
      if (api == _api && cycle == _cycle && error.status != 404)
        _failure(error);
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
    if (!_allowed(session) || !sessionTool(session).supportsHistory)
      throw const ApiError(403, null);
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

  /// Reads an older window for directory search without moving the reader or
  /// replacing its cached history. The caller keeps the results for this panel.
  Future<History> directoryHistoryBefore(Session session, String before) async {
    final api = _sessionApi(session);
    final ticket = _cache.stamp(session.host);
    final result = await api.fetch(session.path, query: {'before': before});
    if (_disposed ||
        api != _sessionApi(session) ||
        ticket != _cache.stamp(session.host)) {
      throw const ApiError(403, null);
    }
    return History()
      ..apply(result, historyPage: false, codex: session.tool.id == 'codex');
  }

  History? loadedDirectoryHistory(Session session, String id, {History? view}) {
    if (!canViewShared || !_allowed(session)) return null;
    return view?._through(id, finishedOnly: false, includeNewer: true) ??
        history(session)._through(id, finishedOnly: false, includeNewer: true);
  }

  Future<History> around(Session session, String id,
      {bool includeNewer = false}) async {
    final api = _sessionApi(session);
    final ticket = _cache.stamp(session.host);
    void checkGrant() {
      if (_disposed ||
          api != _sessionApi(session) ||
          _cache.stamp(session.host) != ticket) {
        throw const ApiError(403, null);
      }
    }

    try {
      final result = await api.fetch(session.path, query: {'around': id});
      checkGrant();
      final page = History()
        ..apply(result, historyPage: false, codex: session.tool.id == 'codex');
      final visible =
          page._through(id, finishedOnly: false, includeNewer: includeNewer);
      if (visible == null) throw const ApiError(404, null);
      _reconcileFollowupHistory(session, visible);
      return visible;
    } catch (error) {
      checkGrant();
      if (error is PinnedIdentityMismatch ||
          error is ApiError &&
              (error.status == 401 || error.code == 'access_revoked')) {
        _failure(error);
        notifyListeners();
      }
      if (!retryableTurnRead(error) || _sharedProjectsByTool == null) rethrow;
      // select() restores this exact session from disk while the first live request runs.
      final current = history(session)
          ._through(id, finishedOnly: true, includeNewer: includeNewer);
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
    final tool = tools.where((t) => t.id == target.tool).firstOrNull ??
        AgentTool.forSource(target.tool);
    if (!tool.supportsActivity && !tool.supportsCompletion)
      throw const ApiError(404, null);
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
      'project': project?.name ??
          (target.legacy ? target.project : MobileCopy.sharedProject.current),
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
              error is ApiError &&
                  (error.status == 401 || error.code == 'access_revoked'))) {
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
    _presenceTimer?.cancel();
    _presenceDeadline?.cancel();
    _resumeProbe?.cancel();
    _api?.close();
    super.dispose();
  }
}
