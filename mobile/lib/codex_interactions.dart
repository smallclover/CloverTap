part of 'main.dart';

class _CodexInteractionPanel extends StatefulWidget {
  const _CodexInteractionPanel(this.monitor, this.session, {super.key});
  final Monitor monitor;
  final Session session;

  @override
  State<_CodexInteractionPanel> createState() => _CodexInteractionPanelState();
}

class _CodexInteractionPanelState extends State<_CodexInteractionPanel> {
  List<Json> _pending = const [];
  Timer? _timer;
  bool _loading = false;
  Json? _expandedRequest;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !mounted) return;
    _loading = true;
    try {
      final latest = await widget.monitor.codexInteractions(widget.session);
      if (mounted) {
        setState(() {
          _pending = latest;
          if (latest.firstOrNull?['id'] != _expandedRequest?['id']) {
            _expandedRequest = null;
          }
        });
      }
    } on Exception {
      // A lost connection does not confirm that a request was answered.
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pending.isEmpty) return const SizedBox.shrink();
    final count = _pending.length;
    final colors = _colors(context);
    final title = count == 1
        ? MobileCopy.needsAttention.of(context)
        : MobileCopy.pendingRequestCount.of(context, [count]);
    final kind = switch (_pending.first['kind']) {
      'command' => MobileCopy.codexCommandApproval.of(context),
      'file' => MobileCopy.codexFileChangeApproval.of(context),
      'permissions' => MobileCopy.codexPermissionRequest.of(context),
      _ => MobileCopy.codexNeedsMoreInformation.of(context),
    };
    if (isCloverMoe(context)) {
      final expanded = _expandedRequest != null;
      return Padding(
        // The conversation timeline contributes the remaining 4 dp.
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: colors.group,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: expanded,
                child: InkWell(
                  onTap: () => setState(() {
                    _expandedRequest = expanded ? null : _pending.first;
                  }),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: Row(children: [
                        Icon(
                            expanded
                                ? Icons.arrow_drop_down
                                : Icons.arrow_right,
                            color: colors.accent,
                            size: 15),
                        Expanded(
                          child: DefaultTextStyle(
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge!
                                .copyWith(
                                    color: colors.accent,
                                    fontWeight: FontWeight.w600),
                            child: Wrap(children: [
                              Text(title),
                              const Text(' · '),
                              Text(kind)
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              if (_expandedRequest case final request?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 0, 13, 12),
                  child: _InteractionForm(
                    widget.monitor,
                    widget.session,
                    request,
                    key: ValueKey(request['id']),
                    onClose: () {
                      setState(() => _expandedRequest = null);
                      unawaited(_refresh());
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(top: 2, bottom: 6),
      color: colors.tint,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        minLeadingWidth: 20,
        horizontalTitleGap: 8,
        iconColor: colors.accent,
        textColor: colors.ink,
        leading: const Icon(Icons.pending_actions_outlined, size: 20),
        title: Text(title),
        subtitle: Text(kind),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await showDialog<void>(
            context: context,
            builder: (_) => _InteractionForm(
                widget.monitor, widget.session, _pending.first),
          );
          await _refresh();
        },
      ),
    );
  }
}

class _InteractionForm extends StatefulWidget {
  const _InteractionForm(this.monitor, this.session, this.request,
      {super.key, this.onClose});
  final Monitor monitor;
  final Session session;
  final Json request;
  final VoidCallback? onClose;

  @override
  State<_InteractionForm> createState() => _InteractionFormState();
}

class _InteractionFormState extends State<_InteractionForm> {
  final _form = GlobalKey<FormState>();
  final _input = <String, TextEditingController>{};
  final _choices = <String, String>{};
  bool _busy = false;
  bool _check = false;
  MobileCopy? _notice;

  void _close() {
    if (widget.onClose case final close?) {
      close();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    for (final controller in _input.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit([String? decision]) async {
    if (_busy ||
        !_check && decision == null && _form.currentState?.validate() != true)
      return;
    final id = widget.request['id'] as String;
    setState(() => _busy = true);
    try {
      if (!_check) {
        final body = <String, dynamic>{
          'id': id,
          if (decision != null) 'decision': decision,
          if (decision == null)
            'answers': {
              for (final entry in _choices.entries) entry.key: entry.value,
              for (final entry in _input.entries)
                if (entry.value.text.trim().isNotEmpty)
                  entry.key: entry.value.text,
            },
        };
        _check = true;
        await widget.monitor.answerCodexInteraction(widget.session, body);
      }
      for (var attempt = 0; attempt < 4 && mounted; attempt++) {
        final state =
            await widget.monitor.codexInteractionStatus(widget.session, id);
        if (!mounted) return;
        if (state == 'resolved') {
          _close();
          return;
        }
        if (state == 'closed') {
          setState(() => _notice = MobileCopy.requestClosed);
          return;
        }
        if (state == 'pending') {
          setState(() {
            _check = false;
            _notice = MobileCopy.responseNotReceived;
          });
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      if (mounted) setState(() => _notice = MobileCopy.responseSubmitted);
    } on ApiError catch (error) {
      if (!mounted) return;
      if (error.code == 'interaction_invalid' ||
          error.code == 'interaction_changed') {
        setState(() {
          _check = false;
          _notice = error.code == 'interaction_changed'
              ? MobileCopy.fileReviewUpdated
              : MobileCopy.responseMismatch;
        });
      } else {
        final rejected = const {
          'interaction_not_authorized',
          'followup_not_authorized',
          'access_revoked',
          'unauthorized',
          'followup_state_changed',
        }.contains(error.code);
        setState(() {
          if (rejected) _check = false;
          _notice = switch (error.code) {
            'interaction_changed' => MobileCopy.fileApprovalOutdated,
            'interaction_missing' ||
            'interaction_closed' =>
              MobileCopy.requestExpired,
            'interaction_not_authorized' ||
            'followup_not_authorized' ||
            'access_revoked' =>
              MobileCopy.approvalChannelUnavailable,
            'unauthorized' => MobileCopy.pairingExpired,
            'followup_state_changed' => MobileCopy.interactionStateChanged,
            _ => MobileCopy.responseConnectionLost,
          };
        });
      }
    } on Exception {
      if (mounted) setState(() => _notice = MobileCopy.responseConnectionLost);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _question(Json question) {
    final id = question['id'] as String;
    final options = (question['options'] as List).whereType<Json>().toList();
    final freeText = question['freeText'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((question['header'] as String?)?.isNotEmpty == true)
            Text(question['header'] as String,
                style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(question['text'] as String),
          if (options.isNotEmpty)
            DropdownButtonFormField<String>(
              items: [
                for (final option in options)
                  DropdownMenuItem(
                      value: option['label'] as String,
                      child: Text(option['label'] as String)),
              ],
              isExpanded: true,
              initialValue: _choices[id],
              onChanged: _busy || _check
                  ? null
                  : (value) {
                      if (value != null)
                        setState(() {
                          _choices[id] = value;
                          _input[id]?.clear();
                        });
                    },
              validator: (_) => _choices.containsKey(id) ||
                      _input[id]?.text.trim().isNotEmpty == true
                  ? null
                  : MobileCopy.chooseAnOptionOrEnterAnAnswer.of(context),
            ),
          if (_choices[id] case final choice?)
            for (final option in options)
              if (option['label'] == choice &&
                  (option['description'] as String).isNotEmpty)
                Text(option['description'] as String),
          if (freeText)
            TextFormField(
              controller: _input.putIfAbsent(id, TextEditingController.new),
              enabled: !_busy && !_check,
              decoration: InputDecoration(
                  labelText: MobileCopy.yourOwnAnswer.of(context)),
              maxLength: 2048,
              validator: (value) =>
                  (options.isNotEmpty || value?.trim().isNotEmpty == true)
                      ? null
                      : MobileCopy.enterAnAnswer.of(context),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.monitor,
        builder: (context, _) => _dialog(context),
      );

  Widget _dialog(BuildContext context) {
    final permitted = widget.monitor.canHandleCodexInteractions(widget.session);
    final request = widget.request;
    final kind = request['kind'];
    final command = kind == 'command';
    final files = kind == 'file';
    final cancelsTurn = command && request['rejectDecision'] == 'cancel';
    final permissions = kind == 'permissions';
    final approval = command || files || permissions;
    final expiry = request['expiresAt'];
    final content = Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (command) ...[
            SelectableText(request['command'] as String),
            const SizedBox(height: 8),
            SelectableText(
                MobileCopy.workingDirectory.of(context, [request['cwd']])),
            if (request['reason'] case final String reason)
              SelectableText(MobileCopy.reason.of(context, [reason])),
            if (request['permissions'] case final String permissions)
              SelectableText(MobileCopy.permissions.of(context, [permissions])),
            if (request['canApprove'] != true)
              Text(MobileCopy.declineOnlyOnPhone.of(context)),
            if (cancelsTurn)
              Text(MobileCopy.decliningWillAlsoStopThisTurnIn.of(context)),
          ] else if (files) ...[
            if (request['reason'] case final String reason)
              SelectableText(reason),
            if (request['grantRoot'] case final String directory)
              SelectableText(
                  MobileCopy.persistentWriteDirectory.of(context, [directory])),
            if ((request['changes'] as List).isEmpty)
              Text(MobileCopy.incompleteFileChanges.of(context)),
            if (request['canApprove'] != true &&
                (request['changes'] as List).isNotEmpty)
              Text(MobileCopy.fileReviewOnPhone.of(context)),
            for (final change
                in (request['changes'] as List).whereType<Json>()) ...[
              const SizedBox(height: 8),
              SelectableText(change['path'] as String,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(switch (change['operation']) {
                'add' => MobileCopy.addFile.of(context),
                'delete' => MobileCopy.deleteFile.of(context),
                _ => MobileCopy.modifyFile.of(context),
              }),
              if (change['moveTo'] case final String target)
                SelectableText(MobileCopy.moveTo.of(context, [target])),
              SelectableText(change['diff'] as String),
            ],
          ] else if (permissions) ...[
            SelectableText(
                MobileCopy.workingDirectory.of(context, [request['cwd']])),
            if (request['reason'] case final String reason)
              SelectableText(reason),
            SelectableText(request['permissions'] as String),
            Text(MobileCopy.permissionDeclineOnly.of(context)),
          ] else ...[
            if (request['blocking'] == false)
              Text(MobileCopy.questionMayClose.of(context)),
            for (final row in (request['questions'] as List).whereType<Json>())
              _question(row),
          ],
          if (expiry is int)
            Text(MobileCopy.questionClosesAt.of(context, [
              TimeOfDay.fromDateTime(
                      DateTime.fromMillisecondsSinceEpoch(expiry))
                  .format(context)
            ])),
          if (!permitted) Text(MobileCopy.checkApprovalPermission.of(context)),
          if (_notice case final note?) Text(note.of(context)),
        ],
      ),
    );
    final actions = [
      TextButton(
          onPressed: _busy ? null : _close,
          child: Text(MobileCopy.close.of(context))),
      if (_check)
        FilledButton(
            onPressed: _busy || !permitted ? null : _submit,
            child: Text(MobileCopy.checkResponseStatus.of(context)))
      else if (approval) ...[
        TextButton(
            onPressed: _busy || !permitted ? null : () => _submit('decline'),
            child: Text(cancelsTurn
                ? MobileCopy.declineAndStopTurn.of(context)
                : MobileCopy.decline.of(context))),
        if (request['canApprove'] == true)
          FilledButton(
              onPressed: _busy || !permitted ? null : () => _submit('accept'),
              child: Text(MobileCopy.allowThisTime.of(context))),
      ] else
        FilledButton(
            onPressed: _busy || !permitted ? null : _submit,
            child: Text(MobileCopy.submitAnswer.of(context))),
    ];
    if (widget.onClose != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        content,
        Wrap(spacing: 6, runSpacing: 4, children: actions),
      ]);
    }
    return AlertDialog(
      title: Text(switch (kind) {
        'command' => MobileCopy.reviewCodexCommand.of(context),
        'file' => MobileCopy.reviewCodexFileChanges.of(context),
        'permissions' => MobileCopy.reviewCodexPermissions.of(context),
        _ => MobileCopy.provideInformationToCodex.of(context),
      }),
      scrollable: true,
      content: content,
      actions: actions,
    );
  }
}
