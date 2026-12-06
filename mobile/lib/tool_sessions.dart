part of 'main.dart';

typedef _ToolSessionFilter = ({String? model, String? project});
const _ToolSessionFilter _noToolSessionFilter = (model: null, project: null);

class _ToolSessions extends StatefulWidget {
  const _ToolSessions({
    required this.book,
    required this.monitor,
    required this.tool,
    required this.moe,
    required this.filter,
    required this.onFilter,
    required this.menu,
    required this.onHome,
  });

  final DeviceBook book;
  final Monitor monitor;
  final AgentTool tool;
  final bool moe;
  final _ToolSessionFilter filter;
  final ValueChanged<_ToolSessionFilter> onFilter;
  final Widget menu;
  final VoidCallback onHome;

  @override
  State<_ToolSessions> createState() => _ToolSessionsState();
}

class _ToolSessionsState extends State<_ToolSessions> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _apply(_ToolSessionFilter filter) {
    if (filter == widget.filter) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    widget.onFilter(filter);
  }

  Future<void> _editFilters(
    _ToolSessionFilter filter,
    List<Session> sessions,
    Map<String, String> names,
    Map<String, String> projects,
  ) async {
    final result = await showModalBottomSheet<_ToolSessionFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ToolSessionFilterSheet(
        sessions: sessions,
        names: names,
        projects: projects,
        initial: filter,
      ),
    );
    if (mounted && result != null) _apply(result);
  }

  @override
  Widget build(BuildContext context) {
    final monitor = widget.monitor;
    final book = widget.book;
    final tool = widget.tool;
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
    for (final session in all) {
      final model = session.reportedModel;
      if (model == null) continue;
      final previous = models[model.filterKey!];
      if (previous == null || previous.family == null && model.family != null) {
        models[model.filterKey!] = model;
      }
    }

    final displayNames =
        models.map((key, model) => MapEntry(key, _toolSessionModelName(model)));
    final nameCounts = <String, int>{};
    for (final name in displayNames.values) {
      nameCounts.update(name, (count) => count + 1, ifAbsent: () => 1);
    }
    final names = displayNames
        .map((key, name) => MapEntry(key, nameCounts[name] == 1 ? name : key));
    final chosenModel = models[widget.filter.model];
    final chosenProject = projects[widget.filter.project];
    final filter = (
      model: chosenModel?.filterKey,
      project: chosenProject == null ? null : widget.filter.project,
    );
    final storedFilter = widget.filter;
    if (monitor.online && filter != storedFilter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.filter == storedFilter) widget.onFilter(filter);
      });
    }
    final inProject = all.where((session) =>
        filter.project == null || session.projectId == filter.project);
    final sessions = inProject
        .where((session) =>
            filter.model == null ||
            session.reportedModel?.filterKey == filter.model)
        .toList();
    final latest = chosenModel ??
        inProject
            .map((session) => session.reportedModel)
            .whereType<ModelChoice>()
            .firstOrNull;
    final hasFilter = filter != _noToolSessionFilter;
    final colors = _colors(context);
    void showFilters() => _editFilters(filter, all, names, projects);
    final filterLabel = Text(hasFilter ? MobileCopy.filtersOn.of(context) : MobileCopy.filters.of(context));
    const filterIcon = Icon(Icons.tune_rounded, size: 19);
    final follows = _FollowScope.of(context);
    final inset = _previewInset(context);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final entries = <Object>[];
    String? lastDay;
    for (final session in sessions) {
      final day = _sessionDay(session.updatedAt, now, yesterday);
      if (day != lastDay) {
        entries.add(day);
        lastDay = day;
      }
      entries.add(session);
    }

    return CustomScrollView(
      key: PageStorageKey((monitor.hostId, tool.id, 'tool-sessions')),
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, _previewTop(context), inset, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _ToolBrand(tool.id, size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _PreviewHeading(tool.name, moe: widget.moe, size: 24),
                          _meta(context, monitor.deviceName, maxLines: 2),
                        ],
                      ),
                    ),
                    if (follows != null)
                      ToolWatchButton(
                          follows: follows, monitor: monitor, tool: tool),
                    SizedBox(width: 32, height: 44, child: widget.menu),
                  ],
                ),
                if (!monitor.online)
                  _OfflineNote(
                    moe: widget.moe,
                    message: '${MobileCopy.lastSyncPrefix.of(context, [_deviceStatus(monitor)])}${_clock(monitor.lastSync, includeDate: true)}',
                  ),
                const SizedBox(height: 12),
                _ToolSessionModelBanner(
                  book: book,
                  tool: tool,
                  model: latest,
                  name: names[latest?.filterKey],
                  filtered: chosenModel != null,
                  moe: widget.moe,
                  onHome: widget.onHome,
                ),
                const SizedBox(height: 15),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _PreviewHeading(MobileCopy.sessions.of(context), moe: widget.moe, size: 22),
                          _meta(context, MobileCopy.sessionCount.of(context, [sessions.length])),
                        ],
                      ),
                    ),
                    if (widget.moe)
                      OutlinedButton.icon(
                        onPressed: showFilters,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: hasFilter ? colors.selected : null,
                          foregroundColor: hasFilter ? colors.accent : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ).copyWith(
                          side: hasFilter
                              ? WidgetStateProperty.resolveWith((states) =>
                                  states.contains(WidgetState.focused)
                                      ? BorderSide(
                                          color: colors.accent, width: 2)
                                      : const BorderSide(
                                          color: _moeSelectionBorder))
                              : null,
                        ),
                        icon: filterIcon,
                        label: filterLabel,
                      )
                    else
                      TextButton.icon(
                        onPressed: showFilters,
                        icon: filterIcon,
                        label: filterLabel,
                      ),
                  ],
                ),
                if (hasFilter)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        if (chosenModel != null)
                          _ActiveSessionFilter(
                            label: names[chosenModel.label]!,
                            onDelete: () =>
                                _apply((model: null, project: filter.project)),
                          ),
                        if (chosenProject != null)
                          _ActiveSessionFilter(
                            label: chosenProject,
                            onDelete: () =>
                                _apply((model: filter.model, project: null)),
                          ),
                      ],
                    ),
                  ),
                if (sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: _meta(
                        context,
                        hasFilter
                            ? MobileCopy.noSessionsMatchTheseFilters.of(context)
                            : monitor.online
                                ? MobileCopy.noSyncedSessionsYet.of(context)
                                : MobileCopy.noCachedSessions.of(context)),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, 0, inset, 14),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) => switch (entries[index]) {
              final String day => _SessionDayHeading(day),
              final Session session => _SessionLine(
                  key: ValueKey(session.key),
                  book: book,
                  session: session,
                  modelLabel: names[session.reportedModel?.filterKey],
                  onHome: widget.onHome,
                ),
              _ => const SizedBox.shrink(),
            },
          ),
        ),
      ],
    );
  }
}

String _sessionDay(DateTime? timestamp, DateTime today, DateTime yesterday) {
  if (timestamp == null) return MobileCopy.unknownDate.current;
  final local = timestamp.toLocal();
  if (DateUtils.isSameDay(today, local)) return MobileCopy.today.current;
  if (DateUtils.isSameDay(yesterday, local)) return MobileCopy.yesterday.current;
  final year = local.year == today.year ? '' : MobileCopy.yearPrefix.format([local.year]);
  return MobileCopy.monthDay.format([year, local.month, local.day]);
}

class _SessionDayHeading extends StatelessWidget {
  const _SessionDayHeading(this.day);

  final String day;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Semantics(
          header: true,
          child: Row(
            children: [
              Text(day,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _colors(context).muted)),
              const SizedBox(width: 9),
              const Expanded(child: Divider(height: 1)),
            ],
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
    required this.filtered,
    required this.moe,
    required this.onHome,
  });

  final DeviceBook book;
  final AgentTool tool;
  final ModelChoice? model;
  final String? name;
  final bool filtered, moe;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final current = model;
    final family = current == null ? null : _toolModelVisualFamily(current);
    final galleryFamily = family ?? cloverToolModelFamily(tool.id);
    final palette = _DevicePalette.forModel(
      family,
      current == null ? _ToolModelEffect.neutral : _ToolModelEffect.of(current),
    );
    final showArt = moe && family != null;
    final radius = BorderRadius.circular(moe ? 12 : 8);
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
                      toolId: family, alignment: Alignment.center),
                ),
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 118),
            child: Row(
              children: [
                Expanded(
                  flex: showArt ? 6 : 10,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(15, 14, showArt ? 0 : 15, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(filtered ? MobileCopy.filteredModel.of(context) : MobileCopy.lastActiveModel.of(context),
                            style:
                                TextStyle(color: colors.muted, fontSize: 12)),
                        const SizedBox(height: 5),
                        Text(
                          name ?? MobileCopy.modelNotReported.of(context),
                          maxLines: showArt ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                            height: 1.12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (showArt) const Spacer(flex: 4),
                if (!showArt && moe) const SizedBox(width: 40),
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
                    : () => _openGallery(context, book,
                        family: galleryFamily,
                        backLabel: MobileCopy.backToTool.of(context, [tool.name]),
                        onHome: onHome),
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
    final moe = colors == _moeColors;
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
  });

  final List<Session> sessions;
  final Map<String, String> names, projects;
  final _ToolSessionFilter initial;

  @override
  State<_ToolSessionFilterSheet> createState() =>
      _ToolSessionFilterSheetState();
}

class _ToolSessionFilterSheetState extends State<_ToolSessionFilterSheet> {
  late _ToolSessionFilter _draft = widget.initial;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final moe = colors == _moeColors;
    final options = widget.names.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final counts = <String, int>{};
    var total = 0;
    for (final session in widget.sessions) {
      if (_draft.project != null && session.projectId != _draft.project)
        continue;
      total++;
      final model = session.reportedModel?.filterKey;
      if (model != null)
        counts.update(model, (count) => count + 1, ifAbsent: () => 1);
    }
    final shown = _draft.model == null ? total : counts[_draft.model] ?? 0;
    final heading = Theme.of(context).textTheme.titleLarge?.copyWith(
          fontWeight: moe ? FontWeight.w700 : null,
        );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .77),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(MobileCopy.filterSessions.of(context), style: heading)),
                  IconButton(
                    tooltip: MobileCopy.closeFilters.of(context),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Text(MobileCopy.model.of(context), style: Theme.of(context).textTheme.titleSmall),
                    RadioGroup<String>(
                      groupValue: _draft.model ?? '',
                      onChanged: (value) => setState(() => _draft = (
                            model: value == '' ? null : value,
                            project: _draft.project
                          )),
                      child: Column(
                        children: [
                          for (final (id, label, count) in [
                            ('', MobileCopy.allModels.of(context), total),
                            for (final option in options)
                              (
                                option.key,
                                option.value,
                                counts[option.key] ?? 0
                              ),
                          ]) ...[
                            RadioListTile<String>(
                              value: id,
                              selected: moe && id == (_draft.model ?? ''),
                              shape: moe
                                  ? RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: id == (_draft.model ?? '')
                                          ? const BorderSide(
                                              color: _moeSelectionBorder)
                                          : BorderSide.none,
                                    )
                                  : null,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(label),
                              secondary: Text('$count',
                                  style: moe
                                      ? TextStyle(color: colors.muted)
                                      : null),
                            ),
                            if (moe)
                              const SizedBox(height: 2)
                            else
                              const Divider(height: 1),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(MobileCopy.project.of(context),
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(_draft.project),
                            initialValue: _draft.project ?? '',
                            isExpanded: true,
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              border: OutlineInputBorder(),
                            ),
                            items: [
                               DropdownMenuItem(
                                  value: '', child: Text(MobileCopy.allProjects.of(context))),
                              for (final project in widget.projects.entries)
                                DropdownMenuItem(
                                    value: project.key,
                                    child: Text(project.value,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (value) => setState(() => _draft = (
                                  model: _draft.model,
                                  project: value == '' ? null : value
                                )),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: () =>
                        setState(() => _draft = _noToolSessionFilter),
                    child: Text(MobileCopy.reset.of(context)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, _draft),
                      child: Text(MobileCopy.viewSessionsCount.of(context, [shown]), textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
