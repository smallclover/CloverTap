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
      return draft.sending ? MobileCopy.checkingQueueStatus.of(context) : MobileCopy.queuedForExecution.of(context);
    }
    if (draft.awaitingAnswer) return MobileCopy.waitingForCodexToReply.of(context);
    if (draft.sending && draft.checkingReceipt) {
      return MobileCopy.checkingDelivery.of(context);
    }
    if (draft.sending) return MobileCopy.sending.of(context);
    if (draft.canRestoreText) return MobileCopy.draftAvailableToRestore.of(context);
    return switch (widget.availability) {
      FollowupAvailability.offline => draft.text.isEmpty ? MobileCopy.waitingForConnection.of(context) : MobileCopy.draftSaved.of(context),
      FollowupAvailability.remote => MobileCopy.remoteReadOnly.of(context),
      FollowupAvailability.pairingRequired when draft.needsRetry => MobileCopy.deliveryUnconfirmed.of(context),
      FollowupAvailability.pairingRequired =>
        widget.monitor.activePolicy?.channel == DeviceChannel.remote ? MobileCopy.remoteReadOnly.of(context) : MobileCopy.readOnly.of(context),
      FollowupAvailability.storageUnavailable => MobileCopy.cannotReadDraft.of(context),
      _ when draft.needsRetry => MobileCopy.deliveryUnconfirmed.of(context),
      _ when draft.text.isNotEmpty && draft.notice != null => MobileCopy.draftRestored.of(context),
      FollowupAvailability.busy => MobileCopy.codexIsWorking.of(context),
      FollowupAvailability.awaitingTurn => MobileCopy.checkingSessionStatus.of(context),
      FollowupAvailability.ready => MobileCopy.readyForFollowUp.of(context),
      _ => MobileCopy.checkingSessionStatus.of(context),
    };
  }

  void _submit() {
    _focus.unfocus();
    final previous = _draft.submittedId;
    final submission = widget.monitor.submitFollowup(widget.session);
    if (previous == null && _draft.submittedId != null) widget.onSubmitted();
    unawaited(submission);
  }

  Future<void> _finishWaiting() async {
    final queued = _draft.queued;
    final submitted = _draft.submittedText;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(MobileCopy.stopWaiting.of(context)),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(queued
                ? MobileCopy.stopWaitingSubmittedHelp.of(context)
                : MobileCopy.stopWaitingUnconfirmedHelp.of(context)),
            if (submitted != null) ...[
              const SizedBox(height: 12),
              SelectableText(submitted),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MobileCopy.keepWaiting.of(context)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(MobileCopy.stopWaitingMessage.of(context)),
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
    final colors = _colors(context);
    final draft = _draft;
    final availability = widget.availability;
    final readOnly = availability == FollowupAvailability.pairingRequired ||
        availability == FollowupAvailability.remote;
    final pending = draft.submittedId != null;
    final recoverable = draft.canRestoreText;
    final editable = !readOnly && !pending && !recoverable &&
        availability != FollowupAvailability.storageUnavailable;
    final sendable = editable && availability == FollowupAvailability.ready &&
        FollowupDraft.validText(draft.text);
    final retry = pending && !draft.sending && !draft.discarding &&
        widget.monitor.canRetryFollowup(widget.session);
    final latest = widget.onLatest == null ? null : TextButton.icon(
      key: const ValueKey('followup-latest'),
      onPressed: widget.onLatest,
      icon: const Icon(Icons.vertical_align_bottom_rounded, size: 17),
      label: Text(widget.latestLabel, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
    final collapsed = widget.readingHistory && !_expandedInHistory && !_focus.hasFocus;
    if (collapsed) {
      return _surface(
        colors,
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('expand-followup'),
                  onPressed: () => _openFromHistory(editable),
                  child: Text(
                    pending || recoverable || availability != FollowupAvailability.ready
                        ? _status(draft)
                        : draft.hasDraft
                            ? MobileCopy.continueDraft.of(context)
                            : MobileCopy.followUp.of(context),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            if (latest != null) Flexible(child: latest),
          ],
        ),
      );
    }
    final checkOrRestore = pending || recoverable;
    final showStatus = !widget.statusInTimeline &&
        (checkOrRestore || availability != FollowupAvailability.ready);
    final send = MobileCopy.send.of(context);
    final showEditor = !readOnly || draft.hasDraft || checkOrRestore;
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
            newValue.text.runes.length <= FollowupDraft.maxLength ? newValue : oldValue),
      ],
      style: TextStyle(fontSize: 15, color: colors.ink, height: 1.4),
      decoration: InputDecoration(
        hintText: checkOrRestore ? null : MobileCopy.askAFollowUpInThisSession.of(context),
        hintMaxLines: 1,
        hintStyle: TextStyle(color: colors.muted),
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
      onChanged: (text) => setState(() => widget.monitor.editFollowupDraft(widget.session, text)),
    );
    return _surface(
      colors,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (latest != null) Align(alignment: Alignment.centerRight, child: latest),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.paper,
              border: Border.all(color: _focus.hasFocus ? colors.accent : colors.line),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showStatus)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
                      child: Semantics(liveRegion: true, child: _meta(context, _status(draft), maxLines: 2)),
                    ),
                  if (showEditor && checkOrRestore) Offstage(child: editor),
                  if (showEditor && !checkOrRestore)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: editor),
                        Padding(
                          padding: const EdgeInsets.all(2),
                          child: Tooltip(
                            message: send,
                            child: FilledButton(
                              key: const ValueKey('send-followup'),
                              onPressed: sendable ? _submit : null,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.arrow_upward_rounded, size: 19),
                                  const SizedBox(width: 5),
                                  Text(send),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (checkOrRestore)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        children: [
                          if (pending && draft.canDiscard)
                            TextButton(
                              onPressed: _finishWaiting,
                              child: Text(MobileCopy.stopWaitingMessage.of(context)),
                            ),
                          if (recoverable)
                            FilledButton(
                              onPressed: () => widget.monitor.restoreFollowupText(widget.session),
                              child: Text(MobileCopy.restoreDraft.of(context)),
                            )
                          else if (!draft.sending)
                            FilledButton(
                              onPressed: retry ? _submit : null,
                              child: Text(MobileCopy.checkStatus.of(context)),
                            )
                          else
                            const IconButton.filled(
                              onPressed: null,
                              icon: Icon(Icons.arrow_upward_rounded, size: 19),
                            ),
                        ],
                      ),
                    ),
                  if (readOnly)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                      child: _meta(context, (availability == FollowupAvailability.remote
                          ? MobileCopy.lanPermissionHelp : MobileCopy.phonePermissionHelp).of(context), maxLines: 3),
                    ),
                  if (draft.notice case final notice? when !widget.statusInTimeline)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Semantics(liveRegion: true, child: _meta(context, notice, maxLines: 3)),
                    ),
                  if (availability == FollowupAvailability.storageUnavailable)
                    TextButton(
                      onPressed: widget.monitor.restoreFollowupDrafts,
                      child: Text(MobileCopy.retryLoadingDraft.of(context)),
                    ),
                ],
              ),
            ),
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
          padding: EdgeInsets.fromLTRB(widget.inset, 6, widget.inset, 6),
          child: child,
        ),
      );
}
