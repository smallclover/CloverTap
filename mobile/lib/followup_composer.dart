part of 'main.dart';

class _FollowupComposer extends StatefulWidget {
  const _FollowupComposer({
    super.key,
    required this.monitor,
    required this.session,
    required this.availability,
    required this.inset,
    required this.onSubmitted,
    required this.statusInTimeline,
    required this.readingHistory,
    required this.historyGesture,
    this.onLatest,
    required this.latestLabel,
  });

  final Monitor monitor;
  final Session session;
  final FollowupAvailability availability;
  final double inset;
  final VoidCallback onSubmitted;
  final bool statusInTimeline;
  final bool readingHistory;
  final int historyGesture;
  final VoidCallback? onLatest;
  final String latestLabel;

  @override
  State<_FollowupComposer> createState() => _FollowupComposerState();
}

class _FollowupComposerState extends State<_FollowupComposer> {
  late final _controller = TextEditingController(text: _draft.text);
  final _focus = FocusNode();
  bool _expandedInHistory = false;

  FollowupDraft get _draft => widget.monitor.followupDraft(widget.session);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  void _openFromHistory(bool canEdit) {
    setState(() => _expandedInHistory = true);
    if (canEdit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _expandedInHistory) _focus.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(_FollowupComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.readingHistory ||
        oldWidget.historyGesture != widget.historyGesture) {
      _expandedInHistory = false;
    }
    final text = _draft.text;
    if (_controller.text != text) {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    super.dispose();
  }

  String _status(FollowupDraft draft) {
    if (draft.queued) {
      return draft.sending ? '正在查看排队状态' : '已排队，等待执行';
    }
    if (draft.awaitingAnswer) return '正在等待 Codex 回答';
    if (draft.sending &&
        widget.monitor.followupRetryChecksStatus(widget.session)) {
      return '正在查询送达状态';
    }
    if (draft.sending) return '正在发送';
    if (draft.canRestoreText) return '未发送';
    return switch (widget.availability) {
      FollowupAvailability.offline => draft.text.isEmpty ? '等待连接' : '草稿已保留',
      FollowupAvailability.remote => '远程只读',
      FollowupAvailability.pairingRequired => '只读',
      FollowupAvailability.authorization => '需要授权',
      FollowupAvailability.storageUnavailable => '无法读取草稿',
      _ when draft.needsRetry => '送达待确认',
      _ when draft.text.isNotEmpty && draft.notice != null => '草稿已恢复',
      _ when draft.received => '电脑已接收',
      FollowupAvailability.busy => 'Codex 正在处理',
      FollowupAvailability.awaitingTurn => '电脑已接收',
      FollowupAvailability.ready => '可追问',
      _ => '正在确认会话状态',
    };
  }

  void _submit() {
    _focus.unfocus();
    final previous = _draft.submittedId;
    final submission = widget.monitor.submitFollowup(widget.session);
    if (previous == null && _draft.submittedId != null) widget.onSubmitted();
    unawaited(submission);
  }

  Future<void> _authorize() => showDialog<void>(
        context: context,
        builder: (_) => _FollowupAuthorizationDialog(
          monitor: widget.monitor,
          session: widget.session,
        ),
      );

  Future<void> _finishWaiting() async {
    final queued = _draft.queued;
    final submitted = _draft.submittedText;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('结束等待？'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(queued
                ? '这条追问已交给 Codex，仍可能执行。结束等待会清除手机上的这条记录。'
                : '追问可能已经到达电脑。请先核对当前会话记录。结束等待会移除手机上的待确认草稿。'),
            if (submitted != null) ...[
              const SizedBox(height: 12),
              SelectableText(submitted),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('继续等待'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('结束等待'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      await widget.monitor.discardPendingFollowup(widget.session);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    final moe = sk == _moeColors;
    final draft = _draft;
    final availability = widget.availability;
    final authorization = availability == FollowupAvailability.authorization;
    final pairingRequired =
        availability == FollowupAvailability.pairingRequired;
    final pending = draft.submittedText != null;
    final recoverable = draft.canRestoreText;
    final pairingHelp = Align(
      alignment: Alignment.centerLeft,
      child: _meta(context, '请在电脑上生成「可追问」配对码，再用手机扫码。', maxLines: 3),
    );
    final collapsed =
        widget.readingHistory && !_expandedInHistory && !_focus.hasFocus;
    final editable =
        !draft.sending && !draft.needsRetry && !draft.queued && !recoverable;
    final sendable = availability == FollowupAvailability.ready &&
        FollowupDraft.validText(draft.text);
    final checkQueue = draft.queued && !draft.sending;
    final retry = (draft.needsRetry || checkQueue) &&
        !draft.discarding &&
        widget.monitor.canRetryFollowup(widget.session);
    final latest = widget.onLatest == null
        ? null
        : TextButton.icon(
            key: const ValueKey('followup-latest'),
            onPressed: widget.onLatest,
            icon: const Icon(Icons.vertical_align_bottom_rounded, size: 17),
            label: Text(widget.latestLabel),
          );
    if (collapsed) {
      final status =
          pending || recoverable || availability != FollowupAvailability.ready
              ? recoverable
                  ? '恢复草稿'
                  : _status(draft)
              : draft.hasDraft
                  ? '继续草稿'
                  : '追问';
      return _surface(
        sk,
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('expand-followup'),
                  onPressed: () {
                    if (recoverable) {
                      widget.monitor.restoreFollowupText(widget.session);
                    }
                    _openFromHistory((editable || recoverable) &&
                        !authorization &&
                        !pairingRequired &&
                        availability != FollowupAvailability.remote);
                  },
                  icon: Icon(
                    pending ? Icons.schedule_rounded : Icons.edit_outlined,
                    size: 17,
                  ),
                  label: Semantics(
                    liveRegion: pending,
                    child: Text(status,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ),
            ),
            if (latest != null) latest,
          ],
        ),
      );
    }
    final editor = TextField(
      controller: _controller,
      focusNode: _focus,
      readOnly: !editable,
      minLines: 1,
      maxLines: 4,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      inputFormatters: [
        TextInputFormatter.withFunction((oldValue, newValue) =>
            newValue.text.runes.length <= FollowupDraft.maxLength
                ? newValue
                : oldValue),
      ],
      style: TextStyle(fontSize: 15, color: sk.ink, height: 1.4),
      decoration: InputDecoration(
        hintText: pending || recoverable ? null : '追问当前会话…',
        hintStyle: TextStyle(color: sk.muted),
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(4, 9, 4, 9),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
      onChanged: (text) {
        setState(() => widget.monitor.editFollowupDraft(widget.session, text));
      },
    );
    final action = recoverable
        ? FilledButton(
            onPressed: () => widget.monitor.restoreFollowupText(widget.session),
            child: const Text('恢复草稿'),
          )
        : authorization
            ? FilledButton(onPressed: _authorize, child: const Text('输入授权码'))
            : FilledButton.icon(
                onPressed: (editable && sendable || retry) ? _submit : null,
                icon: Icon(
                    draft.needsRetry || draft.queued
                        ? Icons.refresh_rounded
                        : Icons.arrow_upward_rounded,
                    size: 17),
                label: Text(
                  draft.queued
                      ? '查看状态'
                      : draft.needsRetry
                          ? widget.monitor
                                  .followupRetryChecksStatus(widget.session)
                              ? '查看状态'
                              : '重试同一条'
                          : '发送',
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (draft.needsRetry || draft.queued && !draft.sending)
          TextButton(
            onPressed: draft.canDiscard ? _finishWaiting : null,
            child: const Text('结束等待'),
          ),
        action,
      ],
    );
    final showStatus = !widget.statusInTimeline &&
        (availability != FollowupAvailability.ready ||
            draft.received ||
            pending ||
            recoverable);
    final showLatest = latest != null &&
        !_focus.hasFocus &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    return _surface(
      sk,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showStatus || showLatest)
            Row(
              children: [
                if (!showStatus) const Spacer(),
                if (showStatus)
                  Expanded(
                      child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _status(draft),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: switch (availability) {
                            FollowupAvailability.storageUnavailable when moe =>
                              _moeError.ink,
                            FollowupAvailability.busy when moe => _moeLive.ink,
                            _ when moe && draft.needsRetry => _moeHistory.ink,
                            FollowupAvailability.ready ||
                            FollowupAvailability.awaitingTurn =>
                              sk.accent,
                            _ when draft.queued => sk.accent,
                            _ => sk.muted,
                          },
                        ),
                      ),
                    ),
                  )),
                if (latest != null && showLatest) latest,
              ],
            ),
          if (pairingRequired && !draft.hasDraft && !pending)
            pairingHelp
          else if (availability == FollowupAvailability.remote &&
              !draft.hasDraft &&
              !pending)
            Align(
              alignment: Alignment.centerLeft,
              child: _meta(context, '连接电脑的局域网或 USB 后可查看追问权限。', maxLines: 3),
            )
          else if (authorization && !draft.hasDraft && !pending)
            Row(
              children: [
                Expanded(
                  child: _meta(context, '在电脑设置中打开「手机追问授权」', maxLines: 2),
                ),
                const SizedBox(width: 8),
                action,
              ],
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                color: sk.paper,
                border: Border.all(
                  color: moe && _focus.hasFocus ? sk.accent : sk.line,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [Expanded(child: editor), actions],
                ),
              ),
            ),
          if (pairingRequired && (draft.hasDraft || pending) ||
              authorization && widget.monitor.canPairForRemoteFollowup)
            pairingHelp,
          if (draft.notice case final notice?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  liveRegion: true,
                  child: _meta(context, notice, maxLines: 4),
                ),
              ),
            ),
          if (availability == FollowupAvailability.storageUnavailable)
            TextButton(
              onPressed: widget.monitor.restoreFollowupDrafts,
              child: const Text('重试读取草稿'),
            ),
        ],
      ),
    );
  }

  Widget _surface(_CloverColors colors, Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(top: BorderSide(color: colors.line)),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(widget.inset, 4, widget.inset, 4),
          child: child,
        ),
      );
}

class _FollowupAuthorizationDialog extends StatefulWidget {
  const _FollowupAuthorizationDialog(
      {required this.monitor, required this.session});

  final Monitor monitor;
  final Session session;

  @override
  State<_FollowupAuthorizationDialog> createState() =>
      _FollowupAuthorizationDialogState();
}

class _FollowupAuthorizationDialogState
    extends State<_FollowupAuthorizationDialog> {
  var _code = '';
  var _checking = false;
  String? _error;

  Future<void> _confirm() async {
    if (_checking || _code.length != 6) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      await widget.monitor.authorizeFollowup(widget.session, _code);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = switch (error) {
          ApiError(code: 'invalid_or_expired_followup_code') =>
            '授权码有误或已过期，请在电脑上获取新码',
          ApiError(status: 401) => '设备绑定已失效',
          _ => '授权待确认，请保持局域网或 USB 连接后重试',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('授权手机追问'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('在 ${widget.monitor.deviceName} 的设置中为这台手机生成高级权限授权码，再输入显示的 6 位数字。'),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              enabled: !_checking,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: InputDecoration(
                labelText: '6 位授权码',
                errorText: _error,
                errorMaxLines: 2,
              ),
              onChanged: (code) => setState(() {
                _code = code;
                _error = null;
              }),
              onSubmitted: (_) => unawaited(_confirm()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _checking ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: !_checking && _code.length == 6 ? _confirm : null,
            child: Text(_checking ? '正在授权…' : '授权'),
          ),
        ],
      );
}
