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
});

enum FollowupMessageState {
  sending(MobileCopy.sending),
  answering(MobileCopy.waitingForCodexToReply),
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
});

typedef _FailedFollowup = ({String text, String detail, bool answerMissing});

class FollowupDraft {
  static const maxLength = 2000;
  static bool validText(String text) =>
      text.trim().isNotEmpty && text.runes.length <= maxLength;

  String _text = '';
  String? _recoverableText;
  String? _recoverableId;
  _FollowupRequest? _pending;
  final Map<String, String> _accepted = {};
  final Map<String, _FailedFollowup> _failed = {};
  Object? _activeSend;
  String? _acceptedTurnId;
  String? _notice;
  DateTime? _nextQueueCheck;
  bool _sending = false;
  bool _discarding = false;
  bool _awaitingAnswer = false;
  bool _checkingReceipt = false;

  String get text => _text;
  String? get notice => _notice == null ? null : _displayFollowupNotice(_notice!);
  bool get received => _acceptedTurnId != null;
  bool get sending => _sending;
  bool get awaitingAnswer => _awaitingAnswer;
  bool get checkingReceipt => _checkingReceipt;
  String? get submittedText => _pending?.text;
  String? get submittedId => _pending?.id;
  bool get canRestoreText => _recoverableText != null;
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

  bool get _localFollowups =>
      !testingRemote &&
      _api?.access == AccessPath.lan;

  bool get _remoteFollowups => _api?.access.isRemote == true;

  bool get _currentFollowupMetadata =>
      _followupMetadataRoute != null &&
      identical(_followupMetadataRoute, _api?.followupRoute);

  AgentTool? get _followupTool =>
      device?.tools.where((tool) => tool.id == 'codex').firstOrNull;

  bool get _canWrite =>
      online && activePolicy?.permission == DevicePermission.readWrite;

  bool _followupScope(Session session) =>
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
      for (final failure in draft._failed.entries)
        (id: failure.key, text: failure.value.text, detail: _displayFollowupNotice(failure.value.detail),
            state: failure.value.answerMissing ? FollowupMessageState.answerMissing : FollowupMessageState.rejected),
      for (final accepted in draft._accepted.entries)
        if (_followupEcho(session, accepted.key, visibleTurns) == null)
          (id: accepted.key, text: accepted.value, state: FollowupMessageState.accepted, detail: null),
      if (draft._pending case final request?)
        if (_followupEcho(session, request.id, visibleTurns) == null)
          (
            id: request.id,
            text: request.text,
            detail: draft.notice ?? (draft.needsRetry
                ? MobileCopy.missingReceiptRetry.current : null),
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
      if (draft._recoverableId case final id? when !draft._failed.containsKey(id))
        if (draft._recoverableText case final text?)
          (id: id, text: text, state: FollowupMessageState.rejected,
              detail: MobileCopy.restoreRejectedDraft.current),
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
    if (online && _currentFollowupMetadata && !_canWrite) {
      return FollowupAvailability.pairingRequired;
    }
    if (tool?.supportsFollowup != true &&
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
      if (activePolicy != null) return FollowupAvailability.pairingRequired;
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
    if (tool.usesCodexTasks && _running(latest?.status) && _running(live.status)) {
      return FollowupAvailability.ready;
    }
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
      activePolicy?.permission != null &&
      activePolicy?.permission != DevicePermission.none;

  void editFollowupDraft(Session session, String text) {
    final draft = followupDraft(session);
    if (draft._pending != null || draft.canRestoreText) return;
    draft._text = text;
    draft._notice = null;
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

  bool canHandleCodexInteractions(Session session) => _followupScope(session) &&
      _currentFollowupMetadata && _canWrite && _followupTool?.allowsCodexInteraction == true;

  Future<List<Json>> codexInteractions(Session session) async {
    final api = _api;
    if (api == null || !_foreground || !canHandleCodexInteractions(session)) return const [];
    final response = await api.fetch('${session.path}/interactions');
    return (response['pending'] as List).whereType<Json>().toList();
  }

  Future<String> codexInteractionStatus(Session session, String id) async {
    final api = _api;
    if (api == null || !canHandleCodexInteractions(session)) {
      throw const ApiError(403, 'interaction_not_authorized');
    }
    final result = await api.fetch('${session.path}/interactions', query: {'id': id});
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
    final taskMode = _followupTool?.usesCodexTasks == true;
    final automatic = !retry && _followupTool?.usesAutomaticFollowup == true;
    final safeMode = !taskMode && (_remoteFollowups || _followupTool?.usesSafeFollowup == true);
    final request = draft._pending ??
        (
          id: _newFollowupId(),
          text: draft.text,
          queuedSubmissionId: null,
        );
    final attempt = Object();
    bool current() =>
        !_disposed &&
        api == _api &&
        !invalid &&
        identical(_followupDrafts[session.key], draft) &&
        identical(draft._activeSend, attempt);
    final checkQueue = retry;
    draft._activeSend = attempt;
    draft._pending = request;
    draft._text = '';
    draft._sending = true;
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
      draft._notice = MobileCopy.draftSaveFailed.zh;
      _followupChanged();
      return;
    }

    if (!current()) return;
    try {
      final allowed = retry
          ? canRetryFollowup(session)
          : followupAvailability(session) == FollowupAvailability.ready;
      api.refreshPath();
      if (!allowed || !identical(route, api.followupRoute) ||
          selectedOnly && (!_foreground || _selected?.key != session.key)) {
        throw const ApiError(409, 'followup_state_changed');
      }
      if (checkQueue) _deferQueueCheck(draft);
      final result = await api.sendFollowup(
        session.path,
        request.id,
        request.text,
        checkQueue: checkQueue,
        safeMode: safeMode,
        taskMode: taskMode,
        interactionMode: automatic ? 'auto' : null,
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
        if (_followupEcho(session, request.id, _histories[session.key]?.turns ?? const []) == null) {
          draft._accepted[request.id] = request.text;
          if (draft._accepted.length > 20) draft._accepted.remove(draft._accepted.keys.first);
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
      final matchingReceipt = error is ApiError && error.requestId == request.id;
      final notice = _followupRejection(error);
      final canRestore = code != 'request_conflict' && code != 'access_revoked' &&
          !(error is ApiError && error.status == 401) && notice != null &&
          (matchingReceipt || (!retry && (error is! ApiError || error.requestId == null)));
      final errorCode = code != null && RegExp(r'^[a-z0-9_]{1,64}$').hasMatch(code)
          ? '（$code）' : '';
      if (canRestore) {
        draft._pending = null;
        draft._recoverableText = request.text;
        draft._recoverableId = request.id;
        final detail = '$notice$errorCode';
        draft._failed[request.id] = (text: request.text, detail: detail,
            answerMissing: code == 'remote_text_only' || code == 'remote_provider_unavailable');
        if (draft._failed.length > 20) draft._failed.remove(draft._failed.keys.first);
      }
      draft._notice = canRestore ? null : draft.queued && code == 'invalid_followup'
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
      draft._notice = MobileCopy.couldNotStopWaitingTryAgain.zh;
    } finally {
      draft._discarding = false;
      if (!_disposed) _followupChanged();
    }
  }

  void _applyFollowupSecurityError(MonitorApi api, Object error) {
    if (_disposed || api != _api) return;
    if (error is ApiError && (error.code == 'access_revoked' ||
        error.code == 'followup_not_authorized' || error.code == 'followup_state_changed')) {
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
          final failures = value['failed'];
          if (failures is Json) {
            for (final failure in failures.entries.take(20)) {
              final row = failure.value;
              if (!_followupId.hasMatch(failure.key) || row is! Json) continue;
              final text = row['text'], detail = row['detail'];
              if (text is String && FollowupDraft.validText(text) && detail is String && detail.length <= 512) {
                draft._failed[failure.key] = (text: text, detail: detail, answerMissing: row['answerMissing'] == true);
              }
            }
          }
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
          );
          draft._text = '';
          final notice = value['pendingNotice'];
          if (notice is String && notice.length <= 512) draft._notice = notice;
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
        if (draft._failed.isNotEmpty)
          'failed': {
            for (final failure in draft._failed.entries)
              failure.key: {'text': failure.value.text, 'detail': failure.value.detail,
                'answerMissing': failure.value.answerMissing},
          },
        if (draft._accepted.isNotEmpty)
          'accepted': Map<String, String>.of(draft._accepted),
        if (request != null) ...{
          'requestId': request.id,
          'text': request.text,
          if (draft._notice != null) 'pendingNotice': draft._notice,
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

// Older installations store these app-authored messages alongside the draft.
String _displayFollowupNotice(String stored) {
  final suffix = RegExp(r'（([a-z0-9_]{1,64})）$').firstMatch(stored);
  final text = suffix == null ? stored : stored.substring(0, suffix.start);
  final code = suffix == null ? '' : MobileCopy.activeLocale.languageCode == 'en'
      ? ' (${suffix[1]})' : suffix[0]!;
  for (final message in const [MobileCopy.queueUnsupported, MobileCopy.queueUnconfirmed]) {
    if (text == message.zh.replaceAll('{0}', '')) return message.format([code]);
  }
  final instruction = MobileCopy.checkOriginalOrStatus;
  final ending = instruction.zh.replaceAll('{0}', '');
  final combined = text.endsWith(ending);
  final reason = combined ? text.substring(0, text.length - ending.length) : text;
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
      ApiError(code: 'interaction_desktop_owned') => MobileCopy.interactionDesktopOwned.zh,
      ApiError(code: 'interaction_not_authorized') => MobileCopy.interactionNotAuthorized.zh,
      ApiError(code: 'desktop_resume_required') => MobileCopy.resumeOnDesktop.zh,
      ApiError(code: 'remote_session_unavailable' || 'remote_protocol_unavailable') =>
        MobileCopy.remoteSessionUnavailable.zh,
      ApiError(code: 'remote_provider_unavailable') =>
        MobileCopy.remoteProviderUnavailable.zh,
      ApiError(code: 'remote_text_only') =>
        MobileCopy.remoteTextOnly.zh,
      ApiError(code: 'thread_state_unknown') => MobileCopy.sessionStateUnknown.zh,
      ApiError(code: 'interaction_required') => MobileCopy.handleDesktopConfirmation.zh,
      ApiError(code: 'cwd_unavailable') => MobileCopy.workingDirectoryUnavailable.zh,
      ApiError(code: 'access_revoked') => MobileCopy.accessRevoked.zh,
      ApiError(code: 'followup_not_authorized') => MobileCopy.followupNotAuthorized.zh,
      ApiError(
        code: 'codex_unavailable' || 'source_unavailable' || 'indexing'
      ) =>
        MobileCopy.followupUnavailable.zh,
      ApiError(code: 'followup_state_changed') => MobileCopy.followupStateChanged.zh,
      ApiError(code: 'request_conflict') => MobileCopy.followupConflict.zh,
      ApiError(code: 'invalid_followup') => MobileCopy.enterCharacters.zh,
      ApiError(code: 'session_mismatch' || 'not_found') => MobileCopy.sessionNotShared.zh,
      ApiError(code: 'iroh_read_only') => MobileCopy.followupRequiresLan.zh,
      ApiError(status: 401) || PinnedIdentityMismatch() => MobileCopy.renewPairingOnDesktop.zh,
      _ => null,
    };
