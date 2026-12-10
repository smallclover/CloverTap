part of 'monitor.dart';

enum FollowupAvailability {
  hidden,
  offline,
  remote,
  pairingRequired,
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
  DateTime? createdAt,
  String? clientUserMessageId,
  String? previousTurnId,
});

enum FollowupMessageState {
  sending(MobileCopy.sending),
  answering(MobileCopy.sending),
  checking(MobileCopy.checkingDelivery),
  checkingQueue(MobileCopy.checkingQueueStatus),
  queued(MobileCopy.queuedForExecution),
  uncertain(MobileCopy.deliveryUnconfirmed),
  rejected(MobileCopy.computerDidNotReceiveTheTask),
  answerMissing(MobileCopy.receivedButNoReplyGenerated),
  accepted(MobileCopy.receivedByComputer);

  const FollowupMessageState(this._copy);
  final MobileCopy _copy;
  String get label => _copy.current;
}

typedef FollowupTimelineMessage = ({
  String id,
  String text,
  FollowupMessageState state,
  String? detail,
  DateTime? createdAt,
  String? turnId,
  String? previousTurnId,
  String? clientUserMessageId,
  bool canRestore,
});

typedef _FollowupReceipt = ({
  _FollowupRequest request,
  String? turnId,
  String? echoTurnId,
});

typedef _FailedFollowup = ({
  _FollowupRequest request,
  String detail,
  bool answerMissing,
});

class FollowupDraft {
  static const maxLength = 2000;
  static bool validText(String text) =>
      text.trim().isNotEmpty && text.runes.length <= maxLength;

  String _text = '';
  _FollowupRequest? _recoverable;
  String? _restoredId;
  _FollowupRequest? _pending;
  final Map<String, _FollowupReceipt> _accepted = {};
  final Map<String, _FailedFollowup> _failed = {};
  Object? _activeSend;
  String? _notice;
  DateTime? _nextQueueCheck;
  bool _sending = false;
  bool _discarding = false;
  bool _awaitingAnswer = false;
  bool _checkingReceipt = false;

  String get text => _text;
  String? get notice =>
      _notice == null ? null : _displayFollowupNotice(_notice!);
  bool get received => _accepted.isNotEmpty;
  bool get sending => _sending;
  bool get awaitingAnswer => _awaitingAnswer;
  bool get checkingReceipt => _checkingReceipt;
  String? get submittedText => _pending?.text;
  String? get submittedId => _pending?.id;
  bool get canRestoreText => _recoverable != null;
  bool get hasDraft => text.isNotEmpty || canRestoreText;
  bool get queued => _pending?.queuedSubmissionId != null;
  bool get needsRetry => _pending != null && !queued && !_sending;
  bool get canDiscard => _pending != null && !_sending && !_discarding;
  bool get discarding => _discarding;
}

final _followupId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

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

  bool get _localFollowups => !testingRemote && _api?.access == AccessPath.lan;

  bool get _remoteFollowups => _api?.access.isRemote == true;

  bool get _currentFollowupMetadata =>
      _followupMetadataRoute != null &&
      identical(_followupMetadataRoute, _api?.followupRoute);

  AgentTool? get _followupTool =>
      device?.tools.where((tool) => tool.id == 'codex').firstOrNull;

  bool get _canWrite =>
      online && activePolicy?.permission == DevicePermission.readWrite;

  bool _followupScope(Session session) =>
      !_disposed &&
      canViewShared &&
      !_legacyServer &&
      !session.legacy &&
      session.tool.id == 'codex' &&
      session.source == 'codex-local' &&
      _allowed(session) &&
      sessionTool(session).supportsHistory;

  FollowupDraft followupDraft(Session session) =>
      _followupDrafts.putIfAbsent(session.key, FollowupDraft.new);

  String? _followupClientId(Session session, String id) {
    final device = this.device?.accessPolicy?.deviceId;
    if (device == null) return null;
    final bytes = sha256
        .convert(utf8.encode(jsonEncode([
          device,
          session.projectId,
          session.id,
          id.toLowerCase(),
        ])))
        .bytes
        .take(16)
        .toList();
    bytes[6] = (bytes[6] & 0x0f) | 0x80;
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

  String? _expectedClientId(Session session, _FollowupRequest request) =>
      request.clientUserMessageId ?? _followupClientId(session, request.id);

  Turn? _followupEcho(
      Session session, _FollowupRequest request, Iterable<Turn> turns) {
    final expected = _expectedClientId(session, request);
    if (expected == null) return null;
    return turns
        .where((turn) => turn.messages.any((message) =>
            message.isUser &&
            (message.clientUserMessageId == expected ||
                message.id == 'clover-local-q-$expected' ||
                message.id == 'clover-remote-q-$expected')))
        .firstOrNull;
  }

  FollowupTimelineMessage _timelineMessage(
    Session session,
    _FollowupRequest request,
    FollowupMessageState state, {
    String? detail,
    String? turnId,
    bool canRestore = false,
  }) =>
      (
        id: request.id,
        text: request.text,
        state: state,
        detail: detail,
        createdAt: request.createdAt,
        turnId: turnId,
        previousTurnId: request.previousTurnId,
        clientUserMessageId: _expectedClientId(session, request),
        canRestore: canRestore,
      );

  List<FollowupTimelineMessage> followupTimeline(
    Session session,
    List<Turn> visibleTurns,
  ) {
    final draft = _followupDrafts[session.key];
    if (draft == null ||
        !_followupScope(session) ||
        _histories[session.key]?.unavailable == true) {
      return const [];
    }
    final result = <FollowupTimelineMessage>[];
    final canRecover = draft.canRestoreText && canEditFollowupDraft(session);
    for (final failure in draft._failed.values) {
      result.add(_timelineMessage(
        session,
        failure.request,
        failure.answerMissing
            ? FollowupMessageState.answerMissing
            : FollowupMessageState.rejected,
        detail: _displayFollowupNotice(failure.detail),
        canRestore: canRecover && draft._recoverable?.id == failure.request.id,
      ));
    }
    for (final receipt in draft._accepted.values) {
      final echo = _followupEcho(session, receipt.request, visibleTurns);
      if (receipt.echoTurnId != null && echo == null) continue;
      result.add(_timelineMessage(
        session,
        receipt.request,
        FollowupMessageState.accepted,
        turnId: echo?.id,
      ));
    }
    if (draft._pending case final request?) {
      final echo = _followupEcho(session, request, visibleTurns);
      final state = switch (draft) {
        _ when echo != null => FollowupMessageState.accepted,
        _ when draft.queued => draft.sending
            ? FollowupMessageState.checkingQueue
            : FollowupMessageState.queued,
        _ when draft.sending => draft.checkingReceipt
            ? FollowupMessageState.checking
            : FollowupMessageState.sending,
        _ => FollowupMessageState.uncertain,
      };
      result.add(_timelineMessage(
        session,
        request,
        state,
        detail: echo != null ? null : draft.notice,
        turnId: echo?.id,
      ));
    }
    if (draft._recoverable case final request?
        when !draft._failed.containsKey(request.id)) {
      result.add(_timelineMessage(
        session,
        request,
        FollowupMessageState.rejected,
        detail: draft.notice ?? MobileCopy.restoreRejectedDraft.current,
        canRestore: canRecover,
      ));
    }
    final indexed = result.indexed.toList()
      ..sort((a, b) {
        final left = a.$2.createdAt?.microsecondsSinceEpoch ?? 0;
        final right = b.$2.createdAt?.microsecondsSinceEpoch ?? 0;
        return left == right ? a.$1.compareTo(b.$1) : left.compareTo(right);
      });
    return indexed.map((item) => item.$2).toList();
  }

  FollowupTimelineMessage? latestLocalFollowup(Session session) {
    final turns = _histories[session.key]?.turns ?? const <Turn>[];
    final draft = _followupDrafts[session.key];
    if (draft == null) return null;
    final outgoing = followupTimeline(session, turns).lastOrNull;
    if (outgoing == null || outgoing.turnId != null) return null;

    final linked = draft._accepted.values.lastOrNull;
    if (linked?.echoTurnId != null &&
        linked!.request.id != outgoing.id &&
        (outgoing.createdAt == null ||
            linked.request.createdAt?.isAfter(outgoing.createdAt!) == true)) {
      return null;
    }
    final request = draft._pending?.id == outgoing.id
        ? draft._pending
        : draft._accepted[outgoing.id]?.request ??
            draft._failed[outgoing.id]?.request ??
            draft._recoverable;
    final latestTurn = turns.lastOrNull;
    final previousTurn =
        turns.where((turn) => turn.id == request?.previousTurnId).firstOrNull;
    if (latestTurn != null &&
        previousTurn != null &&
        latestTurn.order > previousTurn.order) return null;
    final latestServerUpdate = previousTurn == null
        ? latestTurn?.updatedAt ?? session.updatedAt
        : null;
    final createdAt = outgoing.createdAt;
    if (createdAt != null && latestServerUpdate?.isAfter(createdAt) == true) {
      return null;
    }
    return outgoing;
  }

  bool _isLocalFollowupTurn(Session session, Turn turn) {
    final draft = _followupDrafts[session.key];
    return draft != null &&
        _followupScope(session) &&
        draft._accepted.values.any(
          (receipt) => _followupEcho(session, receipt.request, [turn]) != null,
        );
  }

  void _reconcileFollowupHistory(Session session, History history) {
    final draft = _followupDrafts[session.key];
    if (draft == null || !_followupScope(session)) return;
    final turns = history.turns;
    var changed = false;
    for (final entry in draft._accepted.entries) {
      final receipt = entry.value;
      final echo = _followupEcho(session, receipt.request, turns);
      if (echo != null && echo.id != receipt.echoTurnId) {
        draft._accepted[entry.key] = (
          request: receipt.request,
          turnId: receipt.turnId,
          echoTurnId: echo.id
        );
        changed = true;
      }
    }
    final pending = draft._pending;
    if (pending != null) {
      final echo = _followupEcho(session, pending, turns);
      if (echo != null) {
        _acceptFollowup(draft, pending, echo.id, echoTurnId: echo.id);
        draft._activeSend = null;
        draft._sending = draft._awaitingAnswer = draft._checkingReceipt = false;
        draft._notice = null;
        changed = true;
      }
    }
    if (changed) {
      unawaited(_saveFollowupDrafts().catchError((Object _) {}));
    }
  }

  void _acceptFollowup(
    FollowupDraft draft,
    _FollowupRequest request,
    String turnId, {
    String? echoTurnId,
  }) {
    draft._pending = null;
    draft._accepted[request.id] =
        (request: request, turnId: turnId, echoTurnId: echoTurnId);
    if (draft._accepted.length > 20) {
      draft._accepted.remove(draft._accepted.keys.first);
    }
  }

  FollowupAvailability followupAvailability(Session session) {
    if (!_followupScope(session)) return FollowupAvailability.hidden;
    final tool = _followupTool;
    final draft = _followupDrafts[session.key];
    if (online && _currentFollowupMetadata && !_canWrite) {
      return FollowupAvailability.pairingRequired;
    }
    if (!online && device?.accessPolicy?.permission == DevicePermission.read) {
      return FollowupAvailability.pairingRequired;
    }
    if (tool?.supportsFollowup != true &&
        !_remoteFollowups &&
        (draft == null ||
            !draft.hasDraft &&
                draft._pending == null &&
                !draft._accepted.values
                    .any((receipt) => receipt.echoTurnId == null))) {
      return FollowupAvailability.hidden;
    }
    if (_followupStorageFailed) return FollowupAvailability.storageUnavailable;
    if (!online) return FollowupAvailability.offline;
    if (!_currentFollowupMetadata) return FollowupAvailability.checking;
    if (!_localFollowups && !_remoteFollowups) {
      return FollowupAvailability.offline;
    }
    if (tool == null || !tool.supportsFollowup) {
      if (activePolicy != null) return FollowupAvailability.pairingRequired;
      if (_remoteFollowups) return FollowupAvailability.remote;
      return draft?._pending != null || draft?.hasDraft == true
          ? FollowupAvailability.offline
          : FollowupAvailability.hidden;
    }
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
    final status = sessionStatus(live);
    if (tool.usesCodexTasks && _running(latest?.status) && _running(status)) {
      return FollowupAvailability.ready;
    }
    if (_running(status) || _running(latest?.status)) {
      return FollowupAvailability.busy;
    }
    final accepted = draft?._accepted.values.lastOrNull;
    if (accepted != null && accepted.turnId != null) {
      final echo = _followupEcho(session, accepted.request, page.turns);
      if (echo == null && accepted.echoTurnId == null) {
        return FollowupAvailability.awaitingTurn;
      }
      if (echo?.id == latest?.id && !_finished(latest?.status)) {
        return FollowupAvailability.awaitingTurn;
      }
    }
    return _finished(status) && _finished(latest?.status)
        ? FollowupAvailability.ready
        : FollowupAvailability.checking;
  }

  bool canRetryFollowup(Session session) =>
      _followupScope(session) &&
      online &&
      (_localFollowups || _remoteFollowups) &&
      _currentFollowupMetadata &&
      _followupDraftsLoaded &&
      activePolicy?.permission != null &&
      activePolicy?.permission != DevicePermission.none;

  bool canEditFollowupDraft(Session session) =>
      _followupDraftsLoaded &&
      switch (followupAvailability(session)) {
        FollowupAvailability.hidden ||
        FollowupAvailability.pairingRequired ||
        FollowupAvailability.remote ||
        FollowupAvailability.storageUnavailable =>
          false,
        _ => true,
      };

  void editFollowupDraft(Session session, String text) {
    final draft = followupDraft(session);
    if (!canEditFollowupDraft(session) ||
        draft._pending != null ||
        draft.canRestoreText) return;
    draft._text = text;
    draft._notice = null;
    if (text.isEmpty) draft._restoredId = null;
    _saveEditedFollowup(session, draft, text);
  }

  void restoreFollowupText(Session session, {String? requestId}) {
    final draft = followupDraft(session);
    final request = draft._recoverable;
    if (!canEditFollowupDraft(session) ||
        request == null ||
        requestId != null && requestId != request.id) {
      return;
    }
    draft._text = request.text;
    draft._recoverable = null;
    draft._restoredId = request.id;
    draft._notice = null;
    _saveEditedFollowup(session, draft, request.text);
    _followupChanged();
  }

  void _saveEditedFollowup(Session session, FollowupDraft draft, String text) {
    unawaited(_saveFollowupDrafts().catchError((Object _) {
      if (_disposed ||
          !identical(_followupDrafts[session.key], draft) ||
          draft.text != text ||
          draft._pending != null) return;
      draft._notice = MobileCopy.draftSaveFailed.zh;
      _followupChanged();
    }));
  }

  bool canHandleCodexInteractions(Session session) =>
      _followupScope(session) &&
      _currentFollowupMetadata &&
      _canWrite &&
      _followupTool?.allowsCodexInteraction == true;

  Future<List<Json>> codexInteractions(Session session) async {
    final api = _api;
    if (api == null || !_foreground || !canHandleCodexInteractions(session))
      return const [];
    final response = await api.fetch('${session.path}/interactions');
    return (response['pending'] as List).whereType<Json>().toList();
  }

  Future<String> codexInteractionStatus(Session session, String id) async {
    final api = _api;
    if (api == null || !canHandleCodexInteractions(session)) {
      throw const ApiError(403, 'interaction_not_authorized');
    }
    final result =
        await api.fetch('${session.path}/interactions', query: {'id': id});
    return result['status'] as String;
  }

  Future<void> answerCodexInteraction(Session session, Json answer) async {
    final api = _api;
    if (api == null || !canHandleCodexInteractions(session)) {
      throw const ApiError(403, 'interaction_not_authorized');
    }
    try {
      await api.answerCodexInteraction(session.path, answer);
    } catch (error) {
      _applyFollowupSecurityError(api, error);
      unawaited(sync(immediate: true));
      rethrow;
    }
  }

  Future<void> submitFollowup(Session session) =>
      _sendFollowup(session, checkOnly: false);

  Future<void> checkFollowupStatus(Session session, {String? requestId}) =>
      _sendFollowup(session, checkOnly: true, expectedId: requestId);

  Future<void> _sendFollowup(
    Session session, {
    required bool checkOnly,
    bool selectedOnly = false,
    String? expectedId,
  }) async {
    final api = _api;
    final draft = followupDraft(session);
    final pending = draft._pending;
    final route = api?.followupRoute;
    if (api == null ||
        draft.sending ||
        draft.discarding ||
        (checkOnly
            ? pending == null ||
                expectedId != null && pending.id != expectedId ||
                !canRetryFollowup(session)
            : followupAvailability(session) != FollowupAvailability.ready ||
                pending != null ||
                draft.canRestoreText ||
                !FollowupDraft.validText(draft.text))) {
      return;
    }
    final taskMode = _followupTool?.usesCodexTasks == true;
    final automatic =
        !checkOnly && _followupTool?.usesAutomaticFollowup == true;
    final safeMode = !taskMode &&
        (_remoteFollowups || _followupTool?.usesSafeFollowup == true);
    final id = pending?.id ?? _newFollowupId();
    final request = pending ??
        (
          id: id,
          text: draft.text,
          queuedSubmissionId: null,
          createdAt: DateTime.now(),
          clientUserMessageId: _followupClientId(session, id),
          previousTurnId: _histories[session.key]?.turns.lastOrNull?.id,
        );
    final attempt = Object();
    bool current() =>
        !_disposed &&
        api == _api &&
        !invalid &&
        identical(_followupDrafts[session.key], draft) &&
        identical(draft._activeSend, attempt);
    final restoredId = draft._restoredId;
    final restoredFailure = draft._failed.remove(restoredId);
    draft._restoredId = null;
    draft._activeSend = attempt;
    draft._pending = request;
    draft._text = '';
    draft._sending = true;
    draft._awaitingAnswer = safeMode && !checkOnly;
    draft._checkingReceipt = checkOnly;
    draft._notice = null;
    _followupChanged();
    if (!checkOnly) {
      try {
        // Persist before the first POST so a restart can only check this ID.
        await _saveFollowupDrafts();
      } catch (_) {
        if (!current()) return;
        draft._pending = null;
        draft._recoverable = request;
        if (restoredId != null && restoredFailure != null) {
          draft._failed[restoredId] = restoredFailure;
        }
        draft._activeSend = null;
        draft._sending = false;
        draft._awaitingAnswer = false;
        draft._checkingReceipt = false;
        draft._notice = MobileCopy.draftSaveFailed.zh;
        _followupChanged();
        return;
      }
    }

    if (!current()) return;
    try {
      final allowed = checkOnly
          ? canRetryFollowup(session)
          : followupAvailability(session) == FollowupAvailability.ready;
      api.refreshPath();
      if (!allowed ||
          !identical(route, api.followupRoute) ||
          selectedOnly && (!_foreground || _selected?.key != session.key)) {
        throw const ApiError(409, 'followup_state_changed');
      }
      if (checkOnly) _deferQueueCheck(draft);
      final result = await api.sendFollowup(
        session.path,
        request.id,
        request.text,
        checkQueue: checkOnly,
        safeMode: safeMode,
        taskMode: taskMode,
        interactionMode: automatic ? 'auto' : null,
      );
      if (!current()) return;
      if (result['requestId'] != request.id) {
        throw const FormatException('Mismatched followup receipt');
      }
      final clientId = result['clientUserMessageId'];
      if (clientId != null && clientId != _expectedClientId(session, request)) {
        throw const FormatException('Mismatched followup message identity');
      }
      final turn = result['turnId'];
      final submission = result['queuedSubmissionId'];
      if (result['status'] == 'accepted' && turn is String && turn.isNotEmpty) {
        final echo = _followupEcho(
            session, request, _histories[session.key]?.turns ?? const []);
        _acceptFollowup(draft, request, turn, echoTurnId: echo?.id);
      } else if (result['status'] == 'queued' &&
          submission is String &&
          submission.isNotEmpty &&
          (request.queuedSubmissionId == null ||
              request.queuedSubmissionId == submission)) {
        draft._pending = (
          id: request.id,
          text: request.text,
          queuedSubmissionId: submission,
          createdAt: request.createdAt,
          clientUserMessageId: request.clientUserMessageId,
          previousTurnId: request.previousTurnId,
        );
        _deferQueueCheck(draft);
        if (request.queuedSubmissionId == null) {
          try {
            await _saveFollowupDrafts();
          } catch (_) {
            if (current()) draft._notice = MobileCopy.queueStateSaveFailed.zh;
          }
        }
      } else {
        throw const FormatException('Missing followup receipt');
      }
    } catch (error) {
      if (!current()) return;
      final code = error is ApiError ? error.code : null;
      final matchingReceipt =
          error is ApiError && error.requestId == request.id;
      final notice = _followupRejection(error);
      final canRestore = code != 'request_conflict' &&
          code != 'access_revoked' &&
          !(error is ApiError && error.status == 401) &&
          notice != null &&
          (matchingReceipt ||
              (!checkOnly && error is ApiError && error.requestId == null));
      final errorCode =
          code != null && RegExp(r'^[a-z0-9_]{1,64}$').hasMatch(code)
              ? '（$code）'
              : '';
      if (canRestore) {
        draft._pending = null;
        draft._recoverable = request;
        final detail = '$notice$errorCode';
        draft._failed[request.id] = (
          request: request,
          detail: detail,
          answerMissing: code == 'remote_text_only' ||
              code == 'remote_provider_unavailable'
        );
        if (draft._failed.length > 20)
          draft._failed.remove(draft._failed.keys.first);
      }
      draft._notice = canRestore
          ? null
          : draft.queued && code == 'invalid_followup'
              ? MobileCopy.queueUnsupported.zh.replaceAll('{0}', errorCode)
              : draft.queued
                  ? MobileCopy.queueUnconfirmed.zh.replaceAll('{0}', errorCode)
                  : '${notice == null ? MobileCopy.deliveryNotConfirmed.zh : '$notice。'}'
                      '${MobileCopy.checkOriginalOrStatus.zh.replaceAll('{0}', errorCode)}';
      if (!canRestore) {
        unawaited(_saveFollowupDrafts().catchError((Object _) {}));
      }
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
              draft._notice = MobileCopy.recoverableDraftSaveFailed.zh;
              _followupChanged();
            }
          }));
        }
        if (!draft.queued || !checkOnly) unawaited(sync(immediate: true));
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
      unawaited(_sendFollowup(session, checkOnly: true, selectedOnly: true));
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
      draft._notice = MobileCopy.couldNotStopWaitingTryAgain.zh;
    } finally {
      draft._discarding = false;
      if (!_disposed) _followupChanged();
    }
  }

  void _applyFollowupSecurityError(MonitorApi api, Object error) {
    if (_disposed || api != _api) return;
    if (error is ApiError &&
        (error.code == 'access_revoked' ||
            error.code == 'followup_not_authorized' ||
            error.code == 'followup_state_changed')) {
      _followupMetadataRoute = null;
      _followupChanged();
      unawaited(sync(immediate: true));
    } else if (error is PinnedIdentityMismatch ||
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
          final Object? scope;
          try {
            scope = jsonDecode(item.key);
          } on FormatException {
            continue;
          }
          final value = item.value;
          if (scope is! List ||
              scope.length != 4 ||
              scope[0] != hostId ||
              scope[1] != 'codex' ||
              scope[2] is! String ||
              scope[3] is! String ||
              value is! Json) continue;
          final id = value['requestId'], message = value['text'];
          final draft =
              _followupDrafts.putIfAbsent(item.key, FollowupDraft.new);
          final failures = value['failed'];
          if (failures is Json) {
            for (final failure in failures.entries.take(20)) {
              final row = failure.value;
              if (row is! Json) continue;
              final request = _readFollowupRequest(failure.key, row);
              final detail = _savedFollowupString(row['detail']);
              if (request != null && detail != null) {
                draft._failed.putIfAbsent(
                    failure.key,
                    () => (
                          request: request,
                          detail: detail,
                          answerMissing: row['answerMissing'] == true,
                        ));
              }
            }
          }
          final accepted = value['accepted'];
          if (accepted is Json) {
            for (final entry in accepted.entries.take(20)) {
              final row = entry.value is Json
                  ? entry.value as Json
                  : <String, dynamic>{'text': entry.value};
              final request = _readFollowupRequest(entry.key, row);
              if (request == null) continue;
              draft._accepted.putIfAbsent(
                  entry.key,
                  () => (
                        request: request,
                        turnId: _savedFollowupString(row['turnId']),
                        echoTurnId: _savedFollowupString(row['echoTurnId']),
                      ));
            }
          }
          if (message is! String ||
              message.isEmpty ||
              draft._pending != null ||
              draft.hasDraft) continue;
          if (id == null) {
            if (value['recoverable'] == true) {
              final recoveryId = value['recoverableId'];
              draft._recoverable = _readFollowupRequest(
                recoveryId is String && _followupId.hasMatch(recoveryId)
                    ? recoveryId
                    : _newFollowupId(),
                value,
              );
            } else {
              draft._text = message;
              final restored = value['restoredId'];
              if (restored is String && _followupId.hasMatch(restored)) {
                draft._restoredId = restored;
              }
            }
            continue;
          }
          if (id is! String) continue;
          final request = _readFollowupRequest(id, value);
          if (request == null ||
              draft._accepted.containsKey(id) ||
              draft._failed.containsKey(id)) continue;
          draft._pending = request;
          draft._notice = _savedFollowupString(value['pendingNotice']);
        }
      }
      _followupDraftsLoaded = true;
      for (final session in sessions) {
        final history = _histories[session.key];
        if (history != null && history._activityCurrent) {
          _reconcileFollowupHistory(session, history);
        }
      }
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
        if (draft._failed.isNotEmpty)
          'failed': {
            for (final failure in draft._failed.entries)
              failure.key: {
                ..._writeFollowupRequest(failure.value.request),
                'detail': failure.value.detail,
                'answerMissing': failure.value.answerMissing
              },
          },
        if (draft._accepted.isNotEmpty)
          'accepted': {
            for (final entry in draft._accepted.entries)
              entry.key: {
                ..._writeFollowupRequest(entry.value.request),
                if (entry.value.turnId case final turn?) 'turnId': turn,
                if (entry.value.echoTurnId case final echo?) 'echoTurnId': echo,
              },
          },
        if (request != null) ...{
          'requestId': request.id,
          ..._writeFollowupRequest(request),
          if (draft._notice != null) 'pendingNotice': draft._notice,
        } else if (draft._recoverable case final recoverable?) ...{
          ..._writeFollowupRequest(recoverable),
          'recoverable': true,
          'recoverableId': recoverable.id,
        } else if (draft.text.isNotEmpty) ...{
          'text': draft.text,
          if (draft._restoredId case final restored?) 'restoredId': restored,
        },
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

String? _savedFollowupString(Object? value) =>
    value is String && value.isNotEmpty && value.length <= 512 ? value : null;

_FollowupRequest? _readFollowupRequest(String id, Json value) {
  final text = value['text'];
  if (!_followupId.hasMatch(id) ||
      text is! String ||
      !FollowupDraft.validText(text)) return null;
  return (
    id: id,
    text: text,
    queuedSubmissionId: _savedFollowupString(value['queuedSubmissionId']),
    createdAt:
        DateTime.tryParse(_savedFollowupString(value['createdAt']) ?? ''),
    clientUserMessageId: _savedFollowupString(value['clientUserMessageId']),
    previousTurnId: _savedFollowupString(value['previousTurnId']),
  );
}

Json _writeFollowupRequest(_FollowupRequest request) => {
      'text': request.text,
      if (request.queuedSubmissionId case final id?) 'queuedSubmissionId': id,
      if (request.createdAt case final time?)
        'createdAt': time.toUtc().toIso8601String(),
      if (request.clientUserMessageId case final id?) 'clientUserMessageId': id,
      if (request.previousTurnId case final id?) 'previousTurnId': id,
    };

// Older installations store these app-authored messages alongside the draft.
String _displayFollowupNotice(String stored) {
  final suffix = RegExp(r'（([a-z0-9_]{1,64})）$').firstMatch(stored);
  final text = suffix == null ? stored : stored.substring(0, suffix.start);
  final code = suffix == null
      ? ''
      : MobileCopy.activeLocale.languageCode == 'en'
          ? ' (${suffix[1]})'
          : suffix[0]!;
  for (final message in const [
    MobileCopy.queueUnsupported,
    MobileCopy.queueUnconfirmed
  ]) {
    if (text == message.zh.replaceAll('{0}', '')) return message.format([code]);
  }
  final instruction = MobileCopy.checkOriginalOrStatus;
  final ending = instruction.zh.replaceAll('{0}', '');
  final combined = text.endsWith(ending);
  final reason =
      combined ? text.substring(0, text.length - ending.length) : text;
  for (final message in const [
    MobileCopy.draftSaveFailed,
    MobileCopy.queueStateSaveFailed,
    MobileCopy.deliveryNotConfirmed,
    MobileCopy.recoverableDraftSaveFailed,
    MobileCopy.couldNotStopWaitingTryAgain,
    MobileCopy.threadBusy,
    MobileCopy.queueDesktopOwned,
    MobileCopy.interactionDesktopOwned,
    MobileCopy.interactionNotAuthorized,
    MobileCopy.resumeOnDesktop,
    MobileCopy.remoteSessionUnavailable,
    MobileCopy.remoteProviderUnavailable,
    MobileCopy.remoteTextOnly,
    MobileCopy.sessionStateUnknown,
    MobileCopy.handleDesktopConfirmation,
    MobileCopy.workingDirectoryUnavailable,
    MobileCopy.accessRevoked,
    MobileCopy.followupNotAuthorized,
    MobileCopy.followupUnavailable,
    MobileCopy.followupStateChanged,
    MobileCopy.followupConflict,
    MobileCopy.enterCharacters,
    MobileCopy.sessionNotShared,
    MobileCopy.followupRequiresLan,
    MobileCopy.renewPairingOnDesktop,
  ]) {
    if (reason == message.zh || reason == '${message.zh}。') {
      return combined
          ? '${message.current} ${instruction.format([code])}'
          : '${message.current}$code';
    }
  }
  return stored;
}

String? _followupRejection(Object error) => switch (error) {
      ApiError(code: 'thread_busy') => MobileCopy.threadBusy.zh,
      ApiError(code: 'thread_desktop_owned') => MobileCopy.queueDesktopOwned.zh,
      ApiError(code: 'interaction_desktop_owned') =>
        MobileCopy.interactionDesktopOwned.zh,
      ApiError(code: 'interaction_not_authorized') =>
        MobileCopy.interactionNotAuthorized.zh,
      ApiError(code: 'desktop_resume_required') =>
        MobileCopy.resumeOnDesktop.zh,
      ApiError(
        code: 'remote_session_unavailable' || 'remote_protocol_unavailable'
      ) =>
        MobileCopy.remoteSessionUnavailable.zh,
      ApiError(code: 'remote_provider_unavailable') =>
        MobileCopy.remoteProviderUnavailable.zh,
      ApiError(code: 'remote_text_only') => MobileCopy.remoteTextOnly.zh,
      ApiError(code: 'thread_state_unknown') =>
        MobileCopy.sessionStateUnknown.zh,
      ApiError(code: 'interaction_required') =>
        MobileCopy.handleDesktopConfirmation.zh,
      ApiError(code: 'cwd_unavailable') =>
        MobileCopy.workingDirectoryUnavailable.zh,
      ApiError(code: 'access_revoked') => MobileCopy.accessRevoked.zh,
      ApiError(code: 'followup_not_authorized') =>
        MobileCopy.followupNotAuthorized.zh,
      ApiError(
        code: 'codex_unavailable' || 'source_unavailable' || 'indexing'
      ) =>
        MobileCopy.followupUnavailable.zh,
      ApiError(code: 'followup_state_changed') =>
        MobileCopy.followupStateChanged.zh,
      ApiError(code: 'request_conflict') => MobileCopy.followupConflict.zh,
      ApiError(code: 'invalid_followup') => MobileCopy.enterCharacters.zh,
      ApiError(code: 'session_mismatch' || 'not_found') =>
        MobileCopy.sessionNotShared.zh,
      ApiError(code: 'iroh_read_only') => MobileCopy.followupRequiresLan.zh,
      ApiError(status: 401) ||
      PinnedIdentityMismatch() =>
        MobileCopy.renewPairingOnDesktop.zh,
      _ => null,
    };
