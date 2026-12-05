part of 'monitor.dart';

enum FollowupAvailability {
  hidden,
  offline,
  remote,
  pairingRequired,
  authorization,
  storageUnavailable,
  checking,
  busy,
  awaitingTurn,
  ready,
}

typedef _FollowupRequest = ({
  String id,
  String text,
  String? queuedSubmissionId,
  bool statusOnly,
});

enum FollowupMessageState {
  sending('正在发送'),
  answering('正在等待 Codex 回答'),
  checking('正在查询送达状态'),
  checkingQueue('正在查看排队状态'),
  queued('已排队，等待执行'),
  uncertain('送达待确认'),
  rejected('未发送'),
  accepted('电脑已接收，等待同步');

  const FollowupMessageState(this.label);
  final String label;
}

typedef FollowupTimelineMessage = ({
  String id,
  String text,
  FollowupMessageState state,
});

class FollowupDraft {
  static const maxLength = 2000;
  static bool validText(String text) =>
      text.trim().isNotEmpty && text.runes.length <= maxLength;

  String _text = '';
  String? _recoverableText;
  String? _recoverableId;
  _FollowupRequest? _pending;
  final Map<String, String> _accepted = {};
  Object? _activeSend;
  String? _acceptedTurnId;
  String? _notice;
  DateTime? _nextQueueCheck;
  bool _sending = false;
  bool _discarding = false;
  bool _awaitingAnswer = false;
  bool _checkingReceipt = false;
  bool _receiptVisible = false;

  String get text => _text;
  String? get notice => _notice;
  bool get sending => _sending;
  bool get awaitingAnswer => _awaitingAnswer;
  bool get received => _receiptVisible;
  String? get submittedText => _pending?.text;
  String? get submittedId => _pending?.id;
  bool get canRestoreText => _recoverableText != null;
  bool get hasDraft => text.isNotEmpty || canRestoreText;
  bool get queued => _pending?.queuedSubmissionId != null;
  bool get needsRetry => _pending != null && !queued && !_sending;
  bool get needsStatus => _pending?.statusOnly == true;
  bool get canDiscard => _pending != null && !_sending && !_discarding;
  bool get discarding => _discarding;
}

final _followupId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
final _followupCode = RegExp(r'^[0-9]{6}$');

String _newFollowupId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

bool _finished(TaskStatus? status) => switch (status) {
      TaskStatus.completed ||
      TaskStatus.failed ||
      TaskStatus.interrupted =>
        true,
      _ => false,
    };

bool _running(TaskStatus? status) =>
    status == TaskStatus.running || status == TaskStatus.lastRunning;

extension MonitorFollowups on Monitor {
  String get _followupStorageKey => 'clovertap_pending_followups_v1_$hostId';

  bool get _localFollowups =>
      !testingRemote &&
      (_api?.access == AccessPath.lan || _api?.access == AccessPath.usb);

  bool get _remoteFollowups =>
      _api?.access == AccessPath.remoteDirect ||
      _api?.access == AccessPath.remoteRelay;

  bool get _currentFollowupMetadata =>
      _followupMetadataRoute != null &&
      identical(_followupMetadataRoute, _api?.followupRoute);

  AgentTool? get _followupTool =>
      device?.tools.where((tool) => tool.id == 'codex').firstOrNull;

  bool get canPairForRemoteFollowup =>
      _currentFollowupMetadata && _followupTool?.offersRemoteFollowupPairing == true;

  bool followupRetryChecksStatus(Session session) =>
      _remoteFollowups ||
      _followupTool?.usesSafeFollowup == true ||
      followupDraft(session).needsStatus;

  bool _followupScope(Session session) =>
      !invalid &&
      !_legacyServer &&
      !session.legacy &&
      session.tool.id == 'codex' &&
      session.source == 'codex-local' &&
      _allowed(session) &&
      sessionTool(session).supportsHistory;

  FollowupDraft followupDraft(Session session) =>
      _followupDrafts.putIfAbsent(session.key, FollowupDraft.new);

  String? _followupClientId(Session session, String id) {
    final token = pairing?.key;
    if (token == null) return null;
    // Matches followupClientMessageId on the server, without sending the
    // bearer outside the authenticated HTTP request.
    final device = sha256.convert(utf8.encode(token)).toString();
    final bytes = sha256.convert(utf8.encode(jsonEncode([
      device, session.projectId, session.id, id.toLowerCase(),
    ]))).bytes.take(16).toList();
    bytes[6] = (bytes[6] & 0x0f) | 0x80;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8), hex.substring(8, 12), hex.substring(12, 16),
      hex.substring(16, 20), hex.substring(20),
    ].join('-');
  }

  Turn? _followupEcho(Session session, String id, Iterable<Turn> turns) {
    final expected = _followupClientId(session, id);
    if (expected == null) return null;
    return turns.where((turn) => turn.messages.any((message) =>
        message.isUser &&
        (message.clientUserMessageId == expected ||
            message.id == 'clover-local-q-$expected' ||
            message.id == 'clover-remote-q-$expected'))).firstOrNull;
  }

  List<FollowupTimelineMessage> followupTimeline(
    Session session,
    List<Turn> visibleTurns,
  ) {
    final draft = _followupDrafts[session.key];
    if (draft == null || !_followupScope(session)) return const [];
    return [
      for (final accepted in draft._accepted.entries)
        if (_followupEcho(session, accepted.key, visibleTurns) == null)
          (id: accepted.key, text: accepted.value, state: FollowupMessageState.accepted),
      if (draft._pending case final request?)
        if (_followupEcho(session, request.id, visibleTurns) == null)
          (
            id: request.id,
            text: request.text,
            state: switch (draft) {
              _ when draft.queued => draft.sending
                  ? FollowupMessageState.checkingQueue
                  : FollowupMessageState.queued,
              _ when draft.awaitingAnswer => FollowupMessageState.answering,
              _ when draft.sending => draft._checkingReceipt
                  ? FollowupMessageState.checking
                  : FollowupMessageState.sending,
              _ => FollowupMessageState.uncertain,
            },
          ),
      if (draft._recoverableId case final id?)
        if (draft._recoverableText case final text?)
          (id: id, text: text, state: FollowupMessageState.rejected),
    ];
  }

  void _reconcileFollowupHistory(Session session, History history) {
    final draft = _followupDrafts[session.key];
    if (draft == null || !_followupScope(session)) return;
    final turns = history.turns;
    final before = draft._accepted.length;
    draft._accepted.removeWhere((id, _) => _followupEcho(session, id, turns) != null);
    final pending = draft._pending;
    final echo = pending == null ? null : _followupEcho(session, pending.id, turns);
    if (echo != null) {
      draft._pending = null;
      draft._activeSend = null;
      draft._sending = draft._awaitingAnswer = draft._checkingReceipt = false;
      draft._acceptedTurnId = echo.id;
      draft._receiptVisible = true;
      draft._notice = null;
    }
    if (echo != null || before != draft._accepted.length) {
      unawaited(_saveFollowupDrafts().catchError((Object _) {}));
    }
  }

  FollowupAvailability followupAvailability(Session session) {
    if (!_followupScope(session)) return FollowupAvailability.hidden;
    final tool = _followupTool;
    final draft = _followupDrafts[session.key];
    if (tool?.supportsFollowup != true &&
        tool?.offersFollowupAuthorization != true &&
        tool?.offersRemoteFollowupPairing != true &&
        !_remoteFollowups &&
        (draft == null ||
            !draft.hasDraft && draft._pending == null && draft._acceptedTurnId == null)) {
      return FollowupAvailability.hidden;
    }
    if (!online) return FollowupAvailability.offline;
    if (!_currentFollowupMetadata) return FollowupAvailability.checking;
    if (!_localFollowups && !_remoteFollowups) {
      return FollowupAvailability.offline;
    }
    if (tool == null || !tool.supportsFollowup) {
      if (_localFollowups && tool?.offersFollowupAuthorization == true) {
        return FollowupAvailability.authorization;
      }
      if (tool?.offersRemoteFollowupPairing == true) {
        return FollowupAvailability.pairingRequired;
      }
      if (_remoteFollowups) return FollowupAvailability.remote;
      return draft?._pending != null || draft?.hasDraft == true
          ? FollowupAvailability.offline
          : FollowupAvailability.hidden;
    }
    if (_followupStorageFailed) return FollowupAvailability.storageUnavailable;
    if (!_followupDraftsLoaded || connection != Connection.online) {
      return FollowupAvailability.checking;
    }

    final live = sessions.where((item) => item.key == session.key).firstOrNull;
    final page = _histories[session.key];
    if (live == null ||
        page == null ||
        page.epoch == null ||
        page.fromCache ||
        page.unavailable ||
        tool.status == ToolSourceStatus.indexing ||
        tool.status == ToolSourceStatus.unavailable) {
      return FollowupAvailability.checking;
    }
    final latest = page.turns.lastOrNull;
    if (_running(live.status) || _running(latest?.status)) {
      return FollowupAvailability.busy;
    }
    final accepted = draft?._acceptedTurnId;
    if (accepted != null && !_finished(page._turns[accepted]?.status)) {
      return FollowupAvailability.awaitingTurn;
    }
    return _finished(live.status) && _finished(latest?.status)
        ? FollowupAvailability.ready
        : FollowupAvailability.checking;
  }

  bool canRetryFollowup(Session session) =>
      _followupScope(session) &&
      online &&
      (_localFollowups || _remoteFollowups) &&
      _currentFollowupMetadata &&
      _followupDraftsLoaded &&
      _followupTool?.supportsFollowup == true;

  void editFollowupDraft(Session session, String text) {
    final draft = followupDraft(session);
    if (draft._pending != null || draft.canRestoreText) return;
    draft._text = text;
    draft._notice = null;
    draft._receiptVisible = false;
    if (_followupDraftsLoaded) {
      unawaited(_saveFollowupDrafts().catchError((Object _) {}));
    }
  }

  void restoreFollowupText(Session session) {
    final draft = followupDraft(session);
    if (!_followupScope(session) || draft._recoverableText == null) return;
    draft._text = draft._recoverableText!;
    draft._recoverableText = null;
    draft._recoverableId = null;
    unawaited(_saveFollowupDrafts().catchError((Object _) {}));
    _followupChanged();
  }

  Future<void> authorizeFollowup(Session session, String code) async {
    final api = _api;
    if (api == null ||
        followupAvailability(session) != FollowupAvailability.authorization) {
      throw const ApiError(405, 'iroh_read_only');
    }
    if (!_followupCode.hasMatch(code)) {
      throw const ApiError(403, 'invalid_or_expired_followup_code');
    }
    try {
      final result = await api.authorizeFollowup(code);
      if (_disposed || api != _api || invalid) return;
      if (result['authorized'] != true || result['device'] is! Json) {
        throw const FormatException('Missing followup authorization');
      }
      _readDevice(result);
      _followupChanged();
      unawaited(sync(immediate: true));
    } catch (error) {
      _applyFollowupSecurityError(api, error);
      rethrow;
    }
  }

  Future<void> submitFollowup(Session session, {bool selectedOnly = false}) async {
    final api = _api;
    final draft = followupDraft(session);
    final retry = draft._pending != null;
    final route = api?.followupRoute;
    if (api == null ||
        draft.sending ||
        draft.discarding ||
        (retry
            ? !canRetryFollowup(session)
            : followupAvailability(session) != FollowupAvailability.ready ||
                !FollowupDraft.validText(draft.text))) {
      return;
    }
    final safeMode = _remoteFollowups || _followupTool?.usesSafeFollowup == true;
    final request = draft._pending ??
        (
          id: _newFollowupId(),
          text: draft.text,
          queuedSubmissionId: null,
          statusOnly: safeMode,
        );
    final attempt = Object();
    bool current() =>
        !_disposed &&
        api == _api &&
        !invalid &&
        identical(_followupDrafts[session.key], draft) &&
        identical(draft._activeSend, attempt);
    final checkQueue = request.queuedSubmissionId != null ||
        retry && (request.statusOnly || safeMode);
    draft._activeSend = attempt;
    draft._pending = request;
    draft._text = '';
    draft._sending = true;
    draft._receiptVisible = false;
    draft._awaitingAnswer = safeMode && !retry;
    draft._checkingReceipt = checkQueue;
    draft._notice = null;
    _followupChanged();
    try {
      // Persist before the first POST so a restart can only replay this ID.
      await _saveFollowupDrafts();
    } catch (_) {
      if (!current()) return;
      if (!retry) {
        draft._pending = null;
        draft._recoverableText = request.text;
        draft._recoverableId = request.id;
      }
      draft._activeSend = null;
      draft._sending = false;
      draft._awaitingAnswer = false;
      draft._checkingReceipt = false;
      draft._notice = '无法保存草稿，请重试';
      _followupChanged();
      return;
    }

    if (!current()) return;
    try {
      final allowed = retry
          ? canRetryFollowup(session)
          : followupAvailability(session) == FollowupAvailability.ready;
      if (selectedOnly && (!_foreground || _selected?.key != session.key)) {
        return;
      }
      api.refreshPath();
      if (!allowed || !identical(route, api.followupRoute)) {
        throw const ApiError(409, 'followup_state_changed');
      }
      if (checkQueue) _deferQueueCheck(draft);
      final result = await api.sendFollowup(
        session.path,
        request.id,
        request.text,
        checkQueue: checkQueue,
        safeMode: safeMode,
      );
      if (!current()) return;
      if (result['requestId'] != request.id) {
        throw const FormatException('Mismatched followup receipt');
      }
      final clientId = result['clientUserMessageId'];
      if (clientId != null && clientId != _followupClientId(session, request.id)) {
        throw const FormatException('Mismatched followup message identity');
      }
      final turn = result['turnId'];
      final submission = result['queuedSubmissionId'];
      if (result['status'] == 'accepted' && turn is String && turn.isNotEmpty) {
        draft._pending = null;
        draft._acceptedTurnId = turn;
        draft._receiptVisible = true;
        if (clientId != null &&
            _followupEcho(session, request.id, _histories[session.key]?.turns ?? const []) == null) {
          draft._accepted[request.id] = request.text;
        }
      } else if (result['status'] == 'queued' &&
          submission is String &&
          submission.isNotEmpty &&
          (request.queuedSubmissionId == null ||
              request.queuedSubmissionId == submission)) {
        draft._pending = (
          id: request.id,
          text: request.text,
          queuedSubmissionId: submission,
          statusOnly: request.statusOnly,
        );
        _deferQueueCheck(draft);
        if (request.queuedSubmissionId == null) {
          try {
            await _saveFollowupDrafts();
          } catch (_) {
            if (current()) draft._notice = '无法保存排队状态，已保留原请求编号';
          }
        }
      } else {
        throw const FormatException('Missing followup receipt');
      }
    } catch (error) {
      if (!current()) return;
      final notice =
          draft.queued && error is ApiError && error.code == 'invalid_followup'
              ? '电脑暂不支持查看排队状态'
              : _followupRejection(error);
      final definite = notice != null &&
          (error is! ApiError ||
              error.requestId == null ||
              error.requestId == request.id);
      final rejectionReceipt = error is ApiError && error.requestId == request.id;
      if (definite && (!retry || rejectionReceipt)) {
        draft._pending = null;
        draft._recoverableText = request.text;
        draft._recoverableId = request.id;
      }
      draft._notice = (definite ? notice : null) ?? (draft.queued
          ? '暂时无法确认排队进度，请稍后查看'
          : request.statusOnly || _remoteFollowups
              ? '暂时无法确认送达，请查看会话记录或稍后查询状态'
              : '可查看会话记录，或重试同一条');
      _applyFollowupSecurityError(api, error);
    } finally {
      if (current()) {
        draft._sending = false;
        draft._awaitingAnswer = false;
        draft._checkingReceipt = false;
        _followupChanged();
        if (draft._pending == null) {
          unawaited(_saveFollowupDrafts().catchError((Object _) {
            if (current() && draft.hasDraft) {
              draft._notice = '草稿仍可恢复，暂时无法保存到手机';
              _followupChanged();
            }
          }));
        }
        if (!draft.queued || !retry) unawaited(sync(immediate: true));
      }
    }
  }

  void _deferQueueCheck(FollowupDraft draft) {
    draft._nextQueueCheck = DateTime.now().add(const Duration(seconds: 15));
  }

  void _checkSelectedFollowupQueue() {
    final session = _selected;
    if (!_foreground || session == null || connection != Connection.online) {
      return;
    }
    final draft = _followupDrafts[session.key];
    if (draft == null || !draft.queued || draft.sending) return;
    final next = draft._nextQueueCheck;
    if (next != null && DateTime.now().isBefore(next)) return;
    if (canRetryFollowup(session)) {
      _deferQueueCheck(draft);
      unawaited(submitFollowup(session, selectedOnly: true));
    }
  }

  Future<void> discardPendingFollowup(Session session) async {
    final draft = followupDraft(session);
    if (!draft.canDiscard || !_followupScope(session)) return;
    draft._discarding = true;
    _followupChanged();
    try {
      await _saveFollowupDrafts();
      draft._pending = null;
      draft._text = '';
      draft._notice = null;
    } catch (_) {
      draft._notice = '无法结束等待，请重试';
    } finally {
      draft._discarding = false;
      if (!_disposed) _followupChanged();
    }
  }

  void _applyFollowupSecurityError(MonitorApi api, Object error) {
    if (_disposed || api != _api) return;
    if (error is PinnedIdentityMismatch ||
        error is ApiError && error.status == 401) {
      _failure(error);
      _followupChanged();
    }
  }

  Future<T> _withFollowupStorage<T>(Future<T> Function() action) {
    final result = _followupStorageQueue.then((_) => action());
    _followupStorageQueue =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> restoreFollowupDrafts() async {
    final key = _followupStorageKey;
    final credential = pairing?.key;
    final generation = ++_followupStorageGeneration;
    _followupDraftsLoaded = _followupStorageFailed = false;
    bool current() =>
        !_disposed &&
        !invalid &&
        credential == pairing?.key &&
        generation == _followupStorageGeneration;
    try {
      final raw = await _withFollowupStorage(() => _storage.read(key: key));
      if (!current()) return;
      if (raw != null) {
        final saved = jsonDecode(raw) as Json;
        for (final item in saved.entries) {
          final scope = jsonDecode(item.key);
          final value = item.value;
          if (scope is! List ||
              scope.length != 4 ||
              scope[0] != hostId ||
              scope[1] != 'codex' ||
              value is! Json) continue;
          final id = value['requestId'], message = value['text'];
          final draft =
              _followupDrafts.putIfAbsent(item.key, FollowupDraft.new);
          final accepted = value['accepted'];
          if (accepted is Json) {
            draft._accepted.addEntries(accepted.entries
                .where((entry) =>
                    _followupId.hasMatch(entry.key) &&
                    entry.value is String &&
                    FollowupDraft.validText(entry.value as String))
                .map((entry) => MapEntry(entry.key, entry.value as String)));
          }
          if (message is! String || !FollowupDraft.validText(message)) continue;
          final submission = value['queuedSubmissionId'];
          if (draft._pending != null) continue;
          if (id == null) {
            if (draft.hasDraft) continue;
            if (value['recoverable'] == true) {
              draft._recoverableText = message;
              final id = value['recoverableId'];
              if (id is String && _followupId.hasMatch(id)) {
                draft._recoverableId = id;
              }
            } else {
              draft._text = message;
            }
            continue;
          }
          if (id is! String || !_followupId.hasMatch(id)) continue;
          draft._pending = (
            id: id,
            text: message,
            queuedSubmissionId:
                submission is String && submission.isNotEmpty ? submission : null,
            statusOnly: value['statusOnly'] == true,
          );
          draft._text = '';
          if (!draft.queued) {
            draft._notice = draft.needsStatus
                ? '暂时无法确认送达，请查看会话记录或稍后查询状态'
                : '可查看会话记录，或重试同一条';
          }
        }
      }
      _followupDraftsLoaded = true;
    } catch (_) {
      if (!current()) return;
      _followupStorageFailed = true;
    }
    _followupChanged();
  }

  Future<void> _saveFollowupDrafts() {
    final key = _followupStorageKey;
    final entries = <String, Json>{};
    for (final entry in _followupDrafts.entries) {
      final draft = entry.value;
      final request = draft._discarding ? null : draft._pending;
      final saved = <String, dynamic>{
        if (draft._accepted.isNotEmpty)
          'accepted': Map<String, String>.of(draft._accepted),
        if (request != null) ...{
          'requestId': request.id,
          'text': request.text,
          if (request.statusOnly) 'statusOnly': true,
          if (request.queuedSubmissionId case final submission?)
            'queuedSubmissionId': submission,
        } else if (draft._recoverableText case final text?) ...{
          'text': text,
          'recoverable': true,
          if (draft._recoverableId case final id?) 'recoverableId': id,
        } else if (FollowupDraft.validText(draft.text))
          'text': draft.text,
      };
      if (saved.isNotEmpty) entries[entry.key] = saved;
    }
    return _withFollowupStorage(() => entries.isEmpty
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: jsonEncode(entries)));
  }

  Future<void> clearFollowupDrafts() {
    _followupStorageGeneration++;
    _followupDrafts.clear();
    _followupDraftsLoaded = false;
    return _saveFollowupDrafts();
  }
}

String? _followupRejection(Object error) => switch (error) {
      ApiError(code: 'thread_busy') => '原会话仍在运行，完成后可重试',
      ApiError(code: 'thread_desktop_owned') => '桌面仍占用原会话，暂时无法排队，请在电脑上发送',
      ApiError(code: 'desktop_resume_required') => '请在电脑端继续或释放该会话，再发送追问',
      ApiError(code: 'remote_session_unavailable' || 'remote_protocol_unavailable') =>
        '电脑上的 Codex 暂不支持这条远程纯文字追问。请更新 Codex，或在电脑上继续。',
      ApiError(code: 'remote_provider_unavailable') =>
        '电脑上的 Codex 未能生成回答。请在电脑上检查模型连接、登录状态或额度后重试。',
      ApiError(code: 'remote_text_only') =>
        'Codex 没有给出纯文字回答。请换个问法，需要使用工具时可在电脑上继续。',
      ApiError(code: 'thread_state_unknown') => '电脑尚未确认原会话已空闲',
      ApiError(code: 'interaction_required') => '请先在电脑上处理原会话中的确认',
      ApiError(code: 'cwd_unavailable') => '请在电脑上确认原会话的工作目录可用',
      ApiError(code: 'followup_not_authorized') => '请在电脑上重新授权手机追问',
      ApiError(
        code: 'codex_unavailable' || 'source_unavailable' || 'indexing'
      ) =>
        '电脑暂时无法处理追问，请稍后重试',
      ApiError(code: 'followup_state_changed') => '会话状态已变化，请稍后重试',
      ApiError(code: 'request_conflict') => '电脑上的请求与本条草稿不一致。请核对会话记录后再发送。',
      ApiError(code: 'invalid_followup') => '请输入 1–2000 个字符',
      ApiError(code: 'session_mismatch' || 'not_found') => '电脑上无法打开原会话',
      ApiError(code: 'iroh_read_only') => '请连接电脑的局域网或 USB 后发送',
      ApiError(status: 401) || PinnedIdentityMismatch() => '电脑授权已失效',
      _ => null,
    };
