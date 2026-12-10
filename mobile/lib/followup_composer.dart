part of 'main.dart';

class _FollowupComposer extends StatefulWidget {
  const _FollowupComposer({
    super.key,
    required this.monitor,
    required this.session,
    required this.availability,
    required this.inset,
    required this.onSubmitted,
    required this.onOpenHistoryEditor,
    required this.hasCurrentReceipt,
    required this.readingHistory,
    required this.historyGesture,
    required this.onLatest,
    required this.hasNewReply,
  });

  final Monitor monitor;
  final Session session;
  final FollowupAvailability availability;
  final double inset;
  final VoidCallback onSubmitted;
  final VoidCallback onOpenHistoryEditor;
  final bool hasCurrentReceipt;
  final bool readingHistory;
  final int historyGesture;
  final VoidCallback? onLatest;
  final bool hasNewReply;

  @override
  State<_FollowupComposer> createState() => _FollowupComposerState();
}

class _FollowupComposerState extends State<_FollowupComposer> {
  late final _controller = TextEditingController(text: _draft.text);
  final _focus = FocusNode();
  bool _expandedInHistory = false;
  bool _pendingEditorFocus = false;

  FollowupDraft get _draft => widget.monitor.followupDraft(widget.session);

  bool get _readOnly => switch (widget.availability) {
        FollowupAvailability.pairingRequired ||
        FollowupAvailability.remote =>
          true,
        _ => false,
      };

  bool get _editable =>
      widget.monitor.canEditFollowupDraft(widget.session) &&
      _draft.submittedId == null &&
      !_draft.canRestoreText;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  void openEditor() {
    if (widget.readingHistory) widget.onOpenHistoryEditor();
    _pendingEditorFocus = true;
    setState(() => _expandedInHistory = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pendingEditorFocus) return;
      _pendingEditorFocus = false;
      if ((!widget.readingHistory || _expandedInHistory) &&
          _editable &&
          _focus.context != null) {
        _focus.requestFocus();
      }
    });
  }

  void dismissEditor() {
    _pendingEditorFocus = false;
    _focus.unfocus();
  }

  @override
  void didUpdateWidget(_FollowupComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final readingChanged = oldWidget.readingHistory != widget.readingHistory;
    final scrolled = oldWidget.historyGesture != widget.historyGesture;
    if (!widget.readingHistory || readingChanged || scrolled) {
      _expandedInHistory = false;
    }
    if (widget.readingHistory && (readingChanged || scrolled)) dismissEditor();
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

  void _submit() {
    _focus.unfocus();
    final previous = _draft.submittedId;
    final submission = widget.monitor.submitFollowup(widget.session);
    if (previous == null && _draft.submittedId != null) widget.onSubmitted();
    unawaited(submission);
  }

  MobileCopy? _hint(FollowupDraft draft) => switch (widget.availability) {
        FollowupAvailability.offline => draft.text.isEmpty
            ? MobileCopy.followupOfflineWaiting
            : MobileCopy.followupDraftOffline,
        FollowupAvailability.storageUnavailable => MobileCopy.cannotReadDraft,
        _ when _readOnly => MobileCopy.followupReadOnlyHelp,
        _ when draft.submittedId != null || draft.canRestoreText => null,
        _ when draft.text.runes.length > FollowupDraft.maxLength =>
          MobileCopy.followupDraftTooLong,
        FollowupAvailability.busy ||
        FollowupAvailability.awaitingTurn ||
        FollowupAvailability.checking when widget.hasCurrentReceipt =>
          null,
        FollowupAvailability.busy => MobileCopy.followupBusyHint,
        FollowupAvailability.awaitingTurn ||
        FollowupAvailability.checking =>
          MobileCopy.checkingSessionStatus,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final colors = _colors(context);
    final send = MobileCopy.send.of(context);
    final hint = _hint(draft);
    final editorVisible = !_readOnly || draft.text.isNotEmpty;
    final collapsed = widget.readingHistory && !_expandedInHistory;
    final readOnlyLabel = widget.availability == FollowupAvailability.remote ||
            widget.monitor.activePolicy?.channel == DeviceChannel.remote
        ? MobileCopy.remoteReadOnly
        : MobileCopy.readOnly;

    return _ConversationDock(
      inset: widget.inset,
      children: [
        if (widget.onLatest case final latest?)
          _HistoryActions(
            onLatest: latest,
            hasNewReply: widget.hasNewReply,
            onFollowup: collapsed && !_readOnly ? openEditor : null,
            hasDraft: draft.hasDraft,
          ),
        if (!collapsed)
          DecoratedBox(
            key: const ValueKey('followup-composer'),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(
                color: _focus.hasFocus ? colors.accent : colors.line,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (editorVisible)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            focusNode: _focus,
                            readOnly: !_editable,
                            canRequestFocus:
                                _editable || _controller.text.isNotEmpty,
                            minLines: 1,
                            maxLines:
                                MediaQuery.textScalerOf(context).scale(15) > 24
                                    ? 2
                                    : 4,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.4,
                              color: _editable ? colors.ink : colors.muted,
                            ),
                            decoration: InputDecoration(
                              hintText: MobileCopy.askAFollowUpInThisSession
                                  .of(context),
                              hintMaxLines: 1,
                              hintStyle: TextStyle(color: colors.muted),
                              filled: false,
                              isDense: true,
                              constraints: const BoxConstraints(minHeight: 44),
                              contentPadding:
                                  const EdgeInsets.fromLTRB(1, 10, 1, 9),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                            ),
                            onChanged: (text) => setState(
                              () => widget.monitor
                                  .editFollowupDraft(widget.session, text),
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Tooltip(
                          message: send,
                          excludeFromSemantics: true,
                          child: FilledButton(
                            key: const ValueKey('send-followup'),
                            onPressed: _editable &&
                                    widget.availability ==
                                        FollowupAvailability.ready &&
                                    FollowupDraft.validText(draft.text)
                                ? _submit
                                : null,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                              ),
                              disabledBackgroundColor: colors.tint,
                              disabledForegroundColor: colors.muted,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.arrow_upward_rounded,
                                    size: 13),
                                const SizedBox(width: 4),
                                Text(send),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (hint != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        editorVisible ? 2 : 3,
                        editorVisible ? 7 : 8,
                        editorVisible ? 2 : 3,
                        editorVisible ? 4 : 8,
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: _readOnly
                            ? Tooltip(
                                message:
                                    MobileCopy.phonePermissionHelp.of(context),
                                child: Wrap(
                                  spacing: 5,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ExcludeSemantics(
                                      child: Icon(
                                        Icons.lock_outline_rounded,
                                        color: colors.muted,
                                        size: 14,
                                      ),
                                    ),
                                    Text(
                                      readOnlyLabel.of(context),
                                      style: TextStyle(
                                        color: colors.ink,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    _meta(context, hint.of(context)),
                                  ],
                                ),
                              )
                            : _meta(context, hint.of(context)),
                      ),
                    ),
                  if (draft.submittedId == null &&
                      !draft.canRestoreText &&
                      draft.notice != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
                      child: Semantics(
                        liveRegion: true,
                        child: _meta(context, draft.notice!),
                      ),
                    ),
                  if (widget.availability ==
                      FollowupAvailability.storageUnavailable)
                    FollowupInlineAction(
                      onPressed: widget.monitor.restoreFollowupDrafts,
                      label: MobileCopy.retryLoadingDraft.of(context),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ConversationDock extends StatelessWidget {
  const _ConversationDock({required this.inset, required this.children});

  final double inset;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    return ColoredBox(
      key: const ValueKey('followup-dock'),
      color: colors.paper,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: DecoratedBox(
          decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.line))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 11, 0, 13),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryActions extends StatelessWidget {
  const _HistoryActions({
    required this.onLatest,
    required this.hasNewReply,
    this.onFollowup,
    this.hasDraft = false,
  });

  final VoidCallback onLatest;
  final bool hasNewReply;
  final VoidCallback? onFollowup;
  final bool hasDraft;

  @override
  Widget build(BuildContext context) {
    final latestLabel = MobileCopy.jumpToLatest.of(context);
    final newReply = hasNewReply ? MobileCopy.newReaderReply.of(context) : null;
    final latest = Semantics(
      label: newReply,
      liveRegion: hasNewReply,
      child: Tooltip(
        excludeFromSemantics: true,
        message: newReply ?? latestLabel,
        child: FollowupInlineAction(
          key: const ValueKey('followup-latest'),
          onPressed: onLatest,
          prefix: '↓',
          label: latestLabel,
        ),
      ),
    );
    return Row(
      key: const ValueKey('followup-history'),
      children: [
        if (onFollowup != null) ...[
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FollowupInlineAction(
                key: const ValueKey('expand-followup'),
                onPressed: onFollowup,
                label:
                    (hasDraft ? MobileCopy.continueDraft : MobileCopy.followUp)
                        .of(context),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: latest,
          ),
        ),
      ],
    );
  }
}
