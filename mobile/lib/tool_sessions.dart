part of 'main.dart';

typedef _ToolSessionFilter = ({String? model, String? project});
const _ToolSessionFilter _noToolSessionFilter = (model: null, project: null);

bool _matchesToolSession(
  Session session,
  _ToolSessionFilter filter,
  String query,
  Map<String, String> projects,
) {
  return (filter.project == null || session.projectId == filter.project) &&
      (filter.model == null ||
          _sessionFilterModels(session)
              .any((model) => model.filterKey == filter.model)) &&
      (query.isEmpty ||
          [
            session.displayTitle,
            session.displayProject,
            projects[session.projectId] ?? '',
          ].any((value) => sessionSearchKey(value).contains(query)));
}

_ToolSessionFilter _availableToolSessionFilter(
  _ToolSessionFilter filter,
  Map<String, String> names,
  Map<String, String> projects,
) =>
    (
      model: names.containsKey(filter.model) ? filter.model : null,
      project: projects.containsKey(filter.project) ? filter.project : null,
    );

Iterable<ModelChoice> _sessionFilterModels(Session session) sync* {
  final model = session.reportedModel;
  if (model == null) return;
  yield model;
  final actual = model.actualReply;
  if (actual != null && actual.filterKey != model.filterKey) yield actual;
}

class _ToolSessions extends StatefulWidget {
  const _ToolSessions({
    required this.book,
    required this.monitor,
    required this.tool,
    required this.moe,
    required this.filter,
    required this.onFilter,
    required this.menu,
    required this.onBack,
    required this.onHome,
  });

  final DeviceBook book;
  final Monitor monitor;
  final AgentTool tool;
  final bool moe;
  final _ToolSessionFilter filter;
  final ValueChanged<_ToolSessionFilter> onFilter;
  final Widget menu;
  final VoidCallback onBack, onHome;

  @override
  State<_ToolSessions> createState() => _ToolSessionsState();
}

class _ToolSessionsState extends State<_ToolSessions> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  String _query = '';
  bool _toolInfoOpen = false;

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _apply(_ToolSessionFilter filter) {
    if (filter == widget.filter) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    widget.onFilter(filter);
  }

  Future<void> _editFilters(_ToolSessionFilter filter) async {
    FocusScope.of(context).unfocus();
    final book = widget.book;
    final monitor = widget.monitor;
    final tool = widget.tool;
    final query = _query;
    final result = await showModalBottomSheet<_ToolSessionFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: _colors(context).paper,
      barrierColor: Colors.black.withValues(alpha: .4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 180),
              reverseDuration: Duration.zero,
            ),
      builder: (_) => ListenableBuilder(
        listenable: book,
        builder: (context, _) {
          final data = _filterData(book, monitor, tool);
          return _ToolSessionFilterSheet(
            sessions: data.sessions,
            names: data.names,
            projects: data.projects,
            initial: filter,
            query: query,
          );
        },
      ),
    );
    if (!mounted ||
        result == null ||
        widget.monitor != monitor ||
        widget.tool.id != tool.id) return;
    final data = _filterData(book, monitor, tool);
    final active =
        _availableToolSessionFilter(widget.filter, data.names, data.projects);
    final next = _availableToolSessionFilter(result, data.names, data.projects);
    if (next != active) _apply(next);
  }

  ({
    List<Session> sessions,
    Map<String, String> projects,
    Map<String, ModelChoice> models,
    Map<String, String> names,
  }) _filterData(DeviceBook book, Monitor monitor, AgentTool tool) {
    final all = book
        .recentFor(monitor)
        .where((session) =>
            session.tool.id == tool.id &&
            monitor.shares(tool.id, session.projectId))
        .toList();
    final shared = monitor.projects
        .where((project) => monitor.shares(tool.id, project.id))
        .toList();
    final projects = {
      for (final project in shared) project.id: _projectLabel(shared, project),
    };
    final models = <String, ModelChoice>{};
    for (final model in all.expand(_sessionFilterModels)) {
      final key = model.filterKey;
      if (key == null) continue;
      final previous = models[key];
      if (previous == null || previous.family == null && model.family != null) {
        models[key] = model;
      }
    }

    final displayNames = models.map(
      (key, model) =>
          MapEntry(key, _toolSessionModelName(model, toolId: tool.id)),
    );
    final nameCounts = <String, int>{};
    for (final name in displayNames.values) {
      nameCounts.update(name, (count) => count + 1, ifAbsent: () => 1);
    }
    final names = displayNames
        .map((key, name) => MapEntry(key, nameCounts[name] == 1 ? name : key));
    return (sessions: all, projects: projects, models: models, names: names);
  }

  @override
  Widget build(BuildContext context) {
    final monitor = widget.monitor;
    final book = widget.book;
    final tool = widget.tool;
    final (sessions: all, :projects, :models, :names) =
        _filterData(book, monitor, tool);
    final storedFilter = widget.filter;
    final filter = _availableToolSessionFilter(storedFilter, names, projects);
    final chosenModel = models[filter.model];
    final chosenProject = projects[filter.project];
    if (monitor.online && filter != storedFilter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.filter == storedFilter) widget.onFilter(filter);
      });
    }
    final inProject = all.where((session) =>
        filter.project == null || session.projectId == filter.project);
    final sessions = all
        .where(
            (session) => _matchesToolSession(session, filter, _query, projects))
        .toList();
    final report = filter.project == null && chosenModel == null
        ? monitor.cardModels(all)[tool.id]
        : null;
    final lastInProject = inProject.firstOrNull?.reportedModel;
    final latest = chosenModel ??
        (filter.project == null ? _modelFromCard(report) : lastInProject);
    final current = latest?.reported == true ? latest : null;
    final label = current == null
        ? null
        : _modelEvidenceName(context, current,
            selection: names[current.filterKey], toolId: tool.id);
    final source = chosenModel != null
        ? MobileCopy.filteredModel.of(context)
        : filter.project == null
            ? _cardModelSource(context, report,
                cached: !monitor.cardModelCurrent(report))
            : current == null
                ? null
                : monitor.online
                    ? current.sourceCopy.of(context)
                    : MobileCopy.cachedModelEvidence
                        .of(context, [current.sourceCopy.of(context)]);
    final hasFilter = filter != _noToolSessionFilter;
    final colors = _colors(context);
    final follows = SessionFollowsScope.of(context);
    final inset = cloverPageInset(context);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final outgoing = {
      for (final session in sessions)
        if (monitor.latestLocalFollowup(session) case final message?)
          session.key: message,
    };
    DateTime? updatedAt(Session session) =>
        outgoing[session.key]?.createdAt ?? session.updatedAt;
    if (outgoing.isNotEmpty) {
      sessions.sort((a, b) => (updatedAt(b)?.millisecondsSinceEpoch ?? 0)
          .compareTo(updatedAt(a)?.millisecondsSinceEpoch ?? 0));
    }
    final entries = <Object>[];
    String? lastDay;
    for (final session in sessions) {
      final day = _sessionDay(context, updatedAt(session), now, yesterday);
      if (day != lastDay) {
        entries.add(day);
        lastDay = day;
      }
      entries.add(session);
    }
    final modelBanner = _ToolSessionModelBanner(
      book: book,
      tool: tool,
      model: current,
      name: label,
      source: source,
      moe: widget.moe,
    );
    Widget filterButton({required bool expressive}) {
      final count =
          (filter.model == null ? 0 : 1) + (filter.project == null ? 0 : 1);
      final filterLabel = Text(count == 0
          ? MobileCopy.filters.of(context)
          : MobileCopy.filterCount.of(context, [count]));
      return TextButton(
        key: const ValueKey('tool-session-filter'),
        onPressed: () => _editFilters(filter),
        style: TextButton.styleFrom(
          foregroundColor: colors.accent,
          backgroundColor: hasFilter ? colors.selected : colors.tint,
          side: hasFilter ? BorderSide(color: colors.accent) : null,
          padding: EdgeInsets.symmetric(horizontal: expressive ? 13 : 10),
          minimumSize: Size(0, expressive ? 48 : 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(expressive ? 22 : 12),
          ),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
        ),
        child: expressive
            ? filterLabel
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.tune_rounded, size: 19),
                  const SizedBox(width: 5),
                  Flexible(child: filterLabel),
                ],
              ),
      );
    }

    Widget title({required bool expressive}) => Semantics(
          header: true,
          child: Wrap(
            spacing: expressive ? 7 : 6,
            children: [
              _PreviewHeading(tool.name,
                  moe: expressive, size: expressive ? 30 : 24),
              _PreviewHeading(MobileCopy.sessions.of(context),
                  moe: expressive, size: expressive ? 30 : 24),
            ],
          ),
        );
    Widget byline({required bool expressive}) => Row(
          children: [
            _ToolBrand(tool, size: 20, walletTile: expressive),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  _meta(context, monitor.deviceName, maxLines: 2),
                  if (expressive) _meta(context, '·'),
                  _meta(context,
                      MobileCopy.sessionCount.of(context, [sessions.length])),
                ],
              ),
            ),
          ],
        );
    final search = SessionSearchField(
      key: const ValueKey('tool-session-search'),
      controller: _search,
      hint: MobileCopy.searchSessions,
      clearable: true,
      onChanged: (text) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
        setState(() => _query = sessionSearchKey(text));
      },
    );

    return LayoutBuilder(builder: (context, constraints) {
      final short = constraints.maxHeight < 360;
      final wideTitle = constraints.maxWidth <= 370 &&
          MediaQuery.textScalerOf(context).scale(30) > 44;
      final filterByBack = widget.moe && (short || wideTitle);
      void toggleToolInfo() => setState(() => _toolInfoOpen = !_toolInfoOpen);
      return Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(inset, widget.moe ? 12 : 6, inset, 0),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _BackLink(
                        MobileCopy.toolCards.of(context), widget.onBack),
                  ),
                ),
                if (short && widget.moe)
                  Semantics(
                    expanded: _toolInfoOpen,
                    child: IconButton(
                      key: const ValueKey('tool-session-info'),
                      tooltip: MobileCopy.deviceActions.of(context),
                      onPressed: toggleToolInfo,
                      icon: const Icon(Icons.info_outline),
                    ),
                  ),
                if (filterByBack) filterButton(expressive: true),
              ],
            ),
          ),
          if (widget.moe)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!short) ...[
                    Row(
                      children: [
                        Expanded(child: title(expressive: true)),
                        if (!filterByBack) ...[
                          const SizedBox(width: 12),
                          filterButton(expressive: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Semantics(
                      button: true,
                      expanded: _toolInfoOpen,
                      child: Tooltip(
                        message: MobileCopy.deviceActions.of(context),
                        child: InkWell(
                          key: const ValueKey('tool-session-info'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: toggleToolInfo,
                          child: byline(expressive: true),
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),
                  ],
                  search,
                ],
              ),
            ),
          Expanded(
              child: CustomScrollView(
            key: PageStorageKey((monitor.hostId, tool.id, 'tool-sessions')),
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding:
                    EdgeInsets.fromLTRB(inset, widget.moe ? 0 : 6, inset, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.moe) ...[
                        if (_toolInfoOpen) ...[
                          Row(
                            children: [
                              Expanded(child: modelBanner),
                              if (follows != null)
                                ToolWatchButton(
                                    follows: follows,
                                    monitor: monitor,
                                    tool: tool),
                              widget.menu,
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                      ] else
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  title(expressive: false),
                                  const SizedBox(height: 6),
                                  byline(expressive: false),
                                ],
                              ),
                            ),
                            if (follows != null)
                              ToolWatchButton(
                                  follows: follows,
                                  monitor: monitor,
                                  tool: tool),
                            SizedBox(width: 32, height: 44, child: widget.menu),
                          ],
                        ),
                      if (!monitor.online)
                        _OfflineNote(
                          moe: widget.moe,
                          message: '${MobileCopy.lastSyncPrefix.of(context, [
                                _deviceStatus(monitor, context)
                              ])}${_clock(monitor.lastSync, includeDate: true)}',
                        ),
                      if (!widget.moe) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: modelBanner,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              flex: 2,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: filterButton(expressive: false),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        search,
                      ],
                      if (hasFilter && !widget.moe)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Wrap(
                            spacing: 6,
                            children: [
                              if (chosenModel != null)
                                _ActiveSessionFilter(
                                  label: names[chosenModel.filterKey]!,
                                  onDelete: () => _apply(
                                      (model: null, project: filter.project)),
                                ),
                              if (chosenProject != null)
                                _ActiveSessionFilter(
                                  label: chosenProject,
                                  onDelete: () => _apply(
                                      (model: filter.model, project: null)),
                                ),
                            ],
                          ),
                        ),
                      if (sessions.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: _meta(
                              context,
                              hasFilter || _query.isNotEmpty
                                  ? MobileCopy.noSessionsMatchTheseFilters
                                      .of(context)
                                  : monitor.online
                                      ? MobileCopy.noSyncedSessionsYet
                                          .of(context)
                                      : MobileCopy.noCachedSessions
                                          .of(context)),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(inset, 0, inset, 14),
                sliver: SliverList.builder(
                  key: ValueKey((filter, _query)),
                  itemCount: entries.length,
                  itemBuilder: (context, index) => switch (entries[index]) {
                    final String day => _SessionDayHeading(day),
                    final Session session => _SessionLine(
                        key: ValueKey(session.key),
                        book: book,
                        monitor: monitor,
                        session: session,
                        outgoing: outgoing[session.key],
                        modelLabel: session.reportedModel == null
                            ? null
                            : _modelEvidenceName(context, session.model,
                                selection: names[session.model.filterKey],
                                toolId: tool.id),
                        onHome: widget.onHome,
                      ),
                    _ => const SizedBox.shrink(),
                  },
                ),
              ),
            ],
          )),
        ],
      );
    });
  }
}

class _SessionLine extends StatefulWidget {
  const _SessionLine({
    super.key,
    required this.book,
    required this.monitor,
    required this.session,
    required this.outgoing,
    required this.modelLabel,
    required this.onHome,
  });

  final DeviceBook book;
  final Monitor monitor;
  final Session session;
  final FollowupTimelineMessage? outgoing;
  final String? modelLabel;
  final VoidCallback onHome;

  @override
  State<_SessionLine> createState() => _SessionLineState();
}

class _SessionLineState extends State<_SessionLine> {
  late var _version = widget.monitor.sessionPreviewVersion(widget.session);
  late Future<String?> _summary = _readSummary();

  Future<String?> _readSummary() async {
    final turn = await widget.monitor.latestReadTurn(widget.session);
    if (turn == null) return null;
    final newestFirst = turn.messages.reversed;
    for (final message in [
      ...newestFirst.where((item) => !item.isUser),
      ...newestFirst.where((item) => item.isUser),
    ]) {
      for (final part in message.parts) {
        final source = part.text;
        if (source == null || source.isEmpty) continue;
        final text = message.isUser ? source : conversationMarkdownText(source);
        final summary = text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (summary.isEmpty) continue;
        final head = String.fromCharCodes(summary.runes.take(180));
        return head.length < summary.length ? '$head…' : head;
      }
    }
    return null;
  }

  @override
  void didUpdateWidget(covariant _SessionLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    final version = widget.monitor.sessionPreviewVersion(widget.session);
    if (_version != version || widget.monitor != oldWidget.monitor) {
      _version = version;
      _summary = _readSummary();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final session = widget.session;
    final expressive = isCloverMoe(context);
    final status = widget.monitor.sessionStatus(session);
    final outgoing = widget.outgoing;
    final offline = widget.monitor.connection == Connection.offline;
    final updatedAt = outgoing?.createdAt ?? session.updatedAt;
    final active = outgoing == null
        ? status == TaskStatus.running
        : !offline && outgoing.state.showsRunning;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(expressive ? 18 : 16),
      side: expressive ? BorderSide.none : BorderSide(color: colors.line),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: expressive ? 4 : 8),
      child: Material(
        shape: shape,
        color: colors.surface,
        elevation: expressive ? 0 : 1,
        shadowColor: colors.ink.withValues(alpha: .12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            FocusScope.of(context).unfocus();
            _openSession(context, widget.book, session, widget.onHome);
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape.borderRadius,
              border: expressive && active
                  ? BorderDirectional(
                      start: BorderSide(color: colors.accent, width: 4))
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          session.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    color: colors.ink,
                                    fontWeight: FontWeight.w700,
                                    fontSize: expressive ? 17 : null,
                                    letterSpacing: expressive ? -.34 : null,
                                  ),
                        ),
                      ),
                      if (updatedAt != null) ...[
                        const SizedBox(width: 8),
                        _readerStamp(context, _clock(updatedAt)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  FutureBuilder<String?>(
                    key: ValueKey(_version),
                    future: _summary,
                    builder: (context, snapshot) => Text(
                      outgoing?.text ??
                          snapshot.data ??
                          MobileCopy.sessionProgressUnavailable.of(context),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: cloverBody.copyWith(color: colors.muted),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (outgoing != null)
                        FollowupStatusTag(
                            state: outgoing.state, offline: offline)
                      else
                        _TaskStatusTag(status,
                            reader: expressive, offline: offline),
                      _meta(
                        context,
                        [
                          session.displayProject,
                          if (widget.modelLabel case final label?) label,
                        ].join(' · '),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _readerStamp(BuildContext context, String label) => Text(
      label,
      style: TextStyle(
        color: _colors(context).muted,
        fontSize: 12,
        height: 1.45,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

String _sessionDay(BuildContext context, DateTime? timestamp, DateTime today,
    DateTime yesterday) {
  if (timestamp == null) return MobileCopy.unknownDate.of(context);
  final local = timestamp.toLocal();
  if (DateUtils.isSameDay(today, local)) return MobileCopy.today.of(context);
  if (DateUtils.isSameDay(yesterday, local))
    return MobileCopy.yesterday.of(context);
  final year = local.year == today.year
      ? ''
      : MobileCopy.yearPrefix.of(context, [local.year]);
  return MobileCopy.monthDay.of(context, [year, local.month, local.day]);
}

class _SessionDayHeading extends StatelessWidget {
  const _SessionDayHeading(this.day);

  final String day;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.only(
          start: isCloverMoe(context) ? 4 : 0,
          top: isCloverMoe(context) ? 12 : 16,
          bottom: isCloverMoe(context) ? 4 : 8,
        ),
        child: Semantics(
          header: true,
          child: Text(
            day,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _colors(context).muted),
          ),
        ),
      );
}

class _ToolSessionModelBanner extends StatelessWidget {
  const _ToolSessionModelBanner({
    required this.book,
    required this.tool,
    required this.model,
    required this.name,
    required this.source,
    required this.moe,
  });

  final DeviceBook book;
  final AgentTool tool;
  final ModelChoice? model;
  final String? name, source;
  final bool moe;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final current = model;
    final family = current == null
        ? null
        : _toolModelVisualFamily(current, toolId: tool.id);
    final galleryFamily = family ?? cloverToolModelFamily(tool.id);
    final palette = _DevicePalette.forModel(
      family,
      current == null ? _ToolModelEffect.neutral : _ToolModelEffect.of(current),
    );
    final showArt = moe;
    final radius = BorderRadius.circular(12);
    return Material(
      shape: RoundedRectangleBorder(
          borderRadius: radius, side: BorderSide(color: colors.line)),
      clipBehavior: Clip.antiAlias,
      color: moe ? colors.surface : colors.tint,
      child: Stack(
        children: [
          if (moe) Positioned.fill(child: _ModelPrint(palette)),
          if (showArt)
            Positioned.fill(
              child: ExcludeSemantics(
                child: FractionallySizedBox(
                  alignment: Alignment.centerRight,
                  widthFactor: .49,
                  child: CloverToolBackdrop(
                      toolId: family ?? '',
                      alignment: Alignment.centerRight,
                      softenWalletCrop: true,
                      fallbackToTerminal: true),
                ),
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 55),
            child: Row(
              children: [
                Expanded(
                  flex: showArt ? 6 : 10,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(10, 6, showArt ? 0 : 10, 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (source != null) ...[
                          Text(source!,
                              style:
                                  TextStyle(color: colors.muted, fontSize: 12)),
                          const SizedBox(height: 2),
                        ],
                        Text(
                          name ?? MobileCopy.modelNotReported.of(context),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (showArt) const SizedBox(width: 44),
              ],
            ),
          ),
          if (moe && (galleryFamily != null || isOpenCodeTool(tool.id)))
            Positioned(
              right: 1,
              bottom: 1,
              child: IconButton(
                tooltip: MobileCopy.artworkAndCredits.of(context),
                iconSize: 17,
                style: IconButton.styleFrom(
                  backgroundColor: colors.surface.withValues(alpha: .92),
                  foregroundColor: colors.muted,
                ),
                onPressed: galleryFamily == null
                    ? () => _openToolArtwork(context, book, tool)
                    : () => _openGallery(context,
                        family: galleryFamily,
                        backLabel:
                            MobileCopy.backToTool.of(context, [tool.name])),
                icon: const Icon(Icons.photo_outlined),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActiveSessionFilter extends StatelessWidget {
  const _ActiveSessionFilter({required this.label, required this.onDelete});

  final String label;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final moe = isCloverMoe(context);
    return InputChip(
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      labelStyle: moe ? TextStyle(color: colors.accent) : null,
      backgroundColor: moe ? colors.selected : null,
      side: moe ? const BorderSide(color: _moeSelectionBorder) : null,
      deleteIconColor: moe ? colors.accent : null,
      deleteButtonTooltipMessage: MobileCopy.clearFilter.of(context, [label]),
      onDeleted: onDelete,
    );
  }
}

class _ToolSessionFilterSheet extends StatefulWidget {
  const _ToolSessionFilterSheet({
    required this.sessions,
    required this.names,
    required this.projects,
    required this.initial,
    required this.query,
  });

  final List<Session> sessions;
  final Map<String, String> names, projects;
  final _ToolSessionFilter initial;
  final String query;

  @override
  State<_ToolSessionFilterSheet> createState() =>
      _ToolSessionFilterSheetState();
}

class _ToolSessionFilterSheetState extends State<_ToolSessionFilterSheet> {
  late _ToolSessionFilter _draft = widget.initial;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final draft =
        _availableToolSessionFilter(_draft, widget.names, widget.projects);
    final options = widget.names.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final shown = widget.sessions
        .where((session) =>
            _matchesToolSession(session, draft, widget.query, widget.projects))
        .length;
    final text = Theme.of(context).textTheme;
    final heading = text.titleLarge?.copyWith(
      color: colors.ink,
      fontSize: 18,
      fontWeight: FontWeight.w700,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .77,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 18,
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(MobileCopy.filterSessions.of(context),
                            style: heading),
                      ),
                    ),
                    IconButton(
                      tooltip: MobileCopy.closeFilters.of(context),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                      iconSize: 20,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        foregroundColor: colors.ink,
                      ),
                    ),
                  ],
                ),
                Flexible(
                  child: ListView(
                    key: const ValueKey('tool-session-filter-options'),
                    shrinkWrap: true,
                    primary: false,
                    padding: const EdgeInsets.only(bottom: 2),
                    children: [
                      _SessionFilterOptions(
                        kind: MobileCopy.project,
                        all: MobileCopy.allProjects,
                        options: widget.projects.entries,
                        value: draft.project,
                        onChanged: (value) => setState(
                          () => _draft = (project: value, model: draft.model),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _SessionFilterOptions(
                        kind: MobileCopy.model,
                        all: MobileCopy.allModels,
                        options: options,
                        value: draft.model,
                        onChanged: (value) => setState(
                          () => _draft = (project: draft.project, model: value),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: colors.line),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.ink,
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: buttonShape,
                      ),
                      onPressed: () =>
                          setState(() => _draft = _noToolSessionFilter),
                      child: Text(MobileCopy.reset.of(context)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          shape: buttonShape,
                        ),
                        onPressed: () => Navigator.pop(context, draft),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            MobileCopy.viewSessionsCount.of(context, [shown]),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionFilterOptions extends StatelessWidget {
  const _SessionFilterOptions({
    required this.kind,
    required this.all,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final MobileCopy kind, all;
  final Iterable<MapEntry<String, String>> options;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final text = Theme.of(context).textTheme;
    Widget option(String? id, String label) {
      final selected = value == id;
      return Semantics(
        key: ValueKey((kind, id)),
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          onPressed: () => onChanged(id),
          style: TextButton.styleFrom(
            foregroundColor: selected ? colors.accent : colors.ink,
            backgroundColor: selected ? colors.selected : colors.surface,
            textStyle: text.labelLarge?.copyWith(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
            side: BorderSide(
                color: selected ? colors.accent : Colors.transparent),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check_rounded, size: 16),
                const SizedBox(width: 6),
              ],
              Flexible(child: Text(label)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(kind.of(context),
              style: text.titleSmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.ink,
              )),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            option(null, all.of(context)),
            for (final entry in options) option(entry.key, entry.value),
          ],
        ),
      ],
    );
  }
}
