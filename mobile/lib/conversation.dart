part of 'main.dart';

enum _ReaderAction { info, directory, sync, devices, gallery, theme, settings }

const _messageAvatarSize = 28.0;
const _messageAvatarGap = 8.0;

class SessionDetail extends StatefulWidget {
  const SessionDetail({
    super.key,
    required this.book,
    required this.monitor,
    required this.session,
    this.initialTurn,
  });
  final DeviceBook book;
  final Monitor monitor;
  final Session session;
  final String? initialTurn;

  @override
  State<SessionDetail> createState() => _SessionDetailState();
}

class _SessionDetailState extends State<SessionDetail> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final Map<String, bool> _expandedTurns = {};
  final Set<String> _fullMessages = {};
  final Set<(String, String)> _expandedProgress = {};
  List<Turn> _shown = [];
  History? _focused;
  bool _away = false, _holding = false, _new = false, _jumping = false;
  int? _lastReply;
  String? _shownEpoch;
  String? _targetTurn, _focusError;
  int _focusRequest = 0, _retryCount = 0;
  Timer? _focusRetry;
  Timer? _followupReveal;
  int _historyGesture = 0;
  bool _wasOnline = false;
  bool _visible = true;

  Monitor get monitor => widget.monitor;
  Session get session => widget.session;
  History get _live => monitor.history(session);
  bool get _readable =>
      !monitor.invalid && identical(widget.book.device(session.host), monitor) &&
      monitor.shares(session.tool.id, session.projectId) &&
      monitor.sessionTool(session).supportsHistory;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wasOnline = monitor.online;
    monitor.addListener(_connectionForFocus);
    _scroll.addListener(() {
      final away = _scroll.offset > (_away ? 12 : 64);
      if (away != _away && mounted) setState(() => _away = away);
    });
    final turn = widget.initialTurn;
    if (turn != null) {
      _targetTurn = turn;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_focusTurn(turn));
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusRetry?.cancel();
    _followupReveal?.cancel();
    monitor.removeListener(_connectionForFocus);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _visible = state == AppLifecycleState.resumed;
    _focusRetry?.cancel();
    if (_visible && !_jumping && _targetTurn != null && _focusError == null) {
      _scheduleFocus(_targetTurn!, Duration.zero);
    }
  }

  int _replyStamp(List<Turn> turns) => Object.hashAll(
        turns.reversed.take(2).expand(
              (turn) => turn.messages.where((message) => !message.isUser).map(
                  (message) => Object.hash(turn.id, message.id, message.text)),
            ),
      );

  List<Turn> _visibleTurns() {
    if (!_readable) {
      _shown = [];
      _focused = null;
      return _shown;
    }
    if (_targetTurn != null) return [];
    final live = _live.turns;
    if (_shownEpoch != null && _live.epoch == null && live.isEmpty) {
      _shown = [];
      _focused = null;
      _holding = _new = false;
      _shownEpoch = null;
      _lastReply = null;
    }
    final stamp = _replyStamp(live);
    if (_shown.isEmpty || (!_away && !_holding && !_new && _focused == null)) {
      _shown = live;
      _shownEpoch = _live.epoch;
      _lastReply = stamp;
    } else if (_lastReply != stamp) {
      _new = true;
    }
    if (_focused != null) return _focused!.turns;
    if (_shown.isNotEmpty && _shownEpoch == _live.epoch) {
      final older = live.where((turn) => turn.order < _shown.first.order);
      if (older.isNotEmpty) _shown = [...older, ..._shown];
    }
    return _shown;
  }

  void _jumpBottom({int? historyGesture}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients &&
          (historyGesture == null || historyGesture == _historyGesture)) {
        _scroll.jumpTo(0);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _submittedFollowup() {
    _latest();
    _followupReveal?.cancel();
    // Inset changes and reverse shrink-wrap can correct the position after
    // the first layout. Keep the newest item visible until that layout settles.
    _followupReveal = Timer(const Duration(milliseconds: 350), () {
      _followupReveal = null;
      if (mounted && _scroll.hasClients && _scroll.offset > 0.5) {
        _jumpBottom(historyGesture: _historyGesture);
      }
    });
  }

  bool _timelineDrag(ScrollStartNotification notification) {
    if (notification.depth == 0 && notification.dragDetails != null) {
      _followupReveal?.cancel();
      _followupReveal = null;
      setState(() => _historyGesture++);
    }
    return false;
  }

  bool _timelineMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && _followupReveal != null &&
        _scroll.hasClients && _scroll.offset > 0.5) {
      _jumpBottom(historyGesture: _historyGesture);
    }
    return false;
  }

  Widget _observeTimeline(Widget child) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _timelineMetrics,
        child: NotificationListener<ScrollStartNotification>(
          onNotification: _timelineDrag,
          child: child,
        ),
      );

  void _latest() {
    _focusRequest++;
    _focusRetry?.cancel();
    setState(() {
      _targetTurn = _focusError = null;
      _jumping = false;
      _focused = null;
      _holding = _new = _away = false;
      _shown = _live.turns;
      _shownEpoch = _live.epoch;
      _lastReply = _replyStamp(_shown);
      if (_shown.isNotEmpty) _expandedTurns.remove(_shown.last.id);
    });
    _jumpBottom();
  }

  void _keepAnchor(BuildContext anchor, VoidCallback change) {
    double? top() {
      if (!anchor.mounted) return null;
      final box = anchor.findRenderObject();
      return box is RenderBox && box.attached && box.hasSize
          ? box.localToGlobal(Offset.zero).dy
          : null;
    }

    final before = top();
    setState(() {
      _holding = true;
      change();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || before == null) return;
      final after = top();
      if (after == null) return;
      final next = (_scroll.offset + before - after)
          .clamp(0.0, _scroll.position.maxScrollExtent)
          .toDouble();
      if ((next - _scroll.offset).abs() > 1) _scroll.jumpTo(next);
    });
  }

  Future<void> _directory() async {
    setState(() => _holding = true);
    final target = await showModalBottomSheet<TurnHeading>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => TurnDirectory(monitor: monitor, session: session),
    );
    if (target != null && mounted) await _focusTurn(target.id);
  }

  Future<void> _focusTurn(String id) async {
    _focusRetry?.cancel();
    _retryCount = 0;
    _targetTurn = id;
    await _readFocus(id);
  }

  void _connectionForFocus() {
    final recovered = monitor.online && !_wasOnline;
    _wasOnline = monitor.online;
    if (!recovered || _jumping || _targetTurn == null || _focusError != null) return;
    _scheduleFocus(_targetTurn!, Duration.zero);
  }

  void _scheduleFocus(String id, Duration delay) {
    _focusRetry?.cancel();
    if (!_visible) return;
    _focusRetry = Timer(delay, () {
      if (mounted && _targetTurn == id && !_jumping && _focusError == null) {
        unawaited(_readFocus(id));
      }
    });
  }

  Future<void> _readFocus(String id) async {
    final request = ++_focusRequest;
    bool current() => mounted && request == _focusRequest && _targetTurn == id;
    setState(() {
      _jumping = _holding = true;
      _focusError = null;
      _focused = null;
    });
    try {
      if (!_readable) throw const ApiError(403, null);
      final page = await monitor.around(session, id);
      if (!current()) return;
      if (!_readable) throw const ApiError(403, null);
      setState(() {
        _focused = page;
        _targetTurn = null;
        _jumping = false;
        _expandedTurns[id] = true;
      });
      _jumpBottom();
    } catch (error) {
      if (!current()) return;
      final retry = _readable && retryableTurnRead(error);
      setState(() {
        _jumping = false;
        if (!retry) {
          _focusError = switch (error) {
            ApiError(status: 401 || 403) || PinnedIdentityMismatch() => '当前已无权查看这条会话',
            ApiError(status: 404 || 410) => '电脑上已找不到指定轮次',
            _ => '电脑无法提供指定轮次',
          };
        }
      });
      if (retry) {
        const seconds = [1, 3, 6, 12, 20];
        _scheduleFocus(id, Duration(seconds: seconds[_retryCount.clamp(0, seconds.length - 1)]));
        _retryCount++;
      }
    }
  }

  Future<void> _watchSettings(
    SessionFollows follows,
    Session current,
  ) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => ListenableBuilder(
          listenable: follows,
          builder: (context, _) {
            final options = follows.forSession(current.address);
            final tool = monitor.sessionTool(current);
            final support = follows.capabilities;
            final active = follows.systemWatching(current.address);
            final ready = follows.ready && current.address.valid;
            return SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    child: Text(
                      '关注与通知',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (options.toolLive || options.toolCompletion)
                    ListTile(
                      leading: const Icon(Icons.notifications_active_outlined),
                      title: Text('已随 ${tool.name} 关注'),
                      subtitle: const Text('此工具的新会话也会自动加入。下方可另外关注当前会话，关闭工具铃铛后仍然有效。'),
                    ),
                  if (tool.supportsActivity) SwitchListTile(
                    title: const Text('实时关注'),
                    subtitle: Text(
                      options.live
                          ? '${follows.liveStatus(current.address)} · ${active ? (support.promoted ? '系统实时更新中' : '系统标准通知关注中') : '当前在应用内同步'}'
                          : '在通知栏安静显示关注状态',
                    ),
                    value: options.sessionLive,
                    onChanged: ready
                        ? (value) => _showFailure(
                              context,
                              follows.setOptions(current, live: value),
                              '关注设置保存失败',
                            )
                        : null,
                  ),
                  if (tool.supportsCompletion) SwitchListTile(
                    title: const Text('本轮完成时通知我'),
                    subtitle: Text(!options.completion
                        ? '关注期间，电脑确认轮次完成后提醒一次'
                        : options.seen == null
                            ? '等待首次从电脑同步轮次，随后开始提醒'
                            : active ? '后台已开启，电脑确认完成后提醒' : '仅在应用内同步，后台关注已暂停'),
                    value: options.sessionCompletion,
                    onChanged: ready
                        ? (value) => _showFailure(
                              context,
                              follows.setOptions(current, completion: value),
                              '提醒设置保存失败',
                            )
                        : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: _meta(
                      context,
                      follows.loadFailed
                          ? '关注设置暂时无法读取，会话仍可查看。'
                          : !options.enabled ? '开启后，通知栏会显示一张可暂停的后台关注卡。'
                          : active ? '锁屏或回到桌面仍会继续同步。系统省电或后台时限可能暂停关注，再次打开时会补查。'
                          : '后台关注未运行。打开应用仍会检查已关注会话的新结果。',
                      maxLines: 5,
                    ),
                  ),
                  if (!support.enabled ||
                      options.enabled && !support.runningEnabled ||
                      options.completion && !support.completedEnabled)
                    ListTile(
                      title: const Text('通知设置'),
                      subtitle: const Text('系统通知权限或对应通知类别已关闭，会话仍可查看。'),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => _showFailure(
                        context,
                        follows.notices.openSettings(),
                        '系统通知设置无法打开',
                      ),
                    ),
                  if (options.enabled &&
                      !active &&
                      support.enabled &&
                      support.runningEnabled)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => follows.restartSystemWatch(current),
                        child: const Text('恢复后台关注'),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );

  void _showImage(List<MessagePart> images, int index) {
    setState(() => _holding = true);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ImageViewer(
          monitor: monitor,
          session: session,
          parts: images,
          initial: index,
        ),
      ),
    );
  }

  Widget _firstRead(BuildContext context, double inset) {
    final (message, busy, retry) = switch (monitor.connection) {
      _ when !monitor.shares(session.tool.id, session.projectId) => ('电脑已停止为此工具共享该项目', false, false),
      _ when !monitor.sessionTool(session).supportsHistory => ('此工具暂不提供会话正文', false, false),
      _ when !_readable => ('电脑授权已失效或已解绑', false, false),
      _ when _live.unavailable => ('电脑当前无法提供这条会话', false, true),
      Connection.checkingSource => ('电脑正在索引会话记录', true, false),
      Connection.sourceUnavailable => ('电脑暂时无法读取会话来源', false, true),
      Connection.offline => ('暂未连接到电脑', false, true),
      Connection.loading || Connection.connecting || Connection.unpaired => (
          '正在连接电脑',
          true,
          false
        ),
      _ when _live.loadingInitial || _live.refreshing => (
          '正在读取会话',
          true,
          false,
        ),
      _ when _live.epoch != null => ('暂无公开消息', false, false),
      _ => ('暂时未读到会话', false, true),
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 18, inset, 0),
      child: Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _meta(context, message),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: SizedBox(width: 105, child: LinearProgressIndicator()),
              ),
            if (retry)
              TextButton(
                onPressed: () => monitor.sync(immediate: true),
                child: const Text('重试读取'),
              ),
          ],
        ),
      ),
    );
  }

  String? _readStatus(History page) {
    if (_live.unavailable) return '刷新未完成，正在显示已读记录';
    if (monitor.connection != Connection.online)
      return '电脑 · ${_deviceStatus(monitor)}';
    if (page.fromCache) {
      final at = page.cachedAt;
      return at == null ? '已读缓存' : '已读缓存 · ${_clock(at, includeDate: true)}';
    }
    return null;
  }

  Future<void> _showSessionInfo(
    Session current,
    String details,
    String? readStatus,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              current.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(details),
            Text(monitor.deviceName),
            if (readStatus != null) Text(readStatus),
          ],
        ),
      ),
    ),
  );

  PreferredSizeWidget _chatBar(
    Session current,
    AgentTool tool,
    ModelChoice model,
    SessionFollows? follows, {
    required bool compact,
    String? readStatus,
  }) {
    final book = widget.book;
    final moe = book.theme == CloverTheme.moe;
    final colors = _colors(context);
    final details = [
      tool.name,
      if (model.reported)
        model.origin == ModelOrigin.tool ? '${model.label}（工具默认）' : model.label,
      current.project,
    ].join(' · ');
    final scaler = MediaQuery.textScalerOf(context);
    final showMeta = !compact && scaler.scale(16) <= 23;
    final height = math.max(showMeta ? 56.0 : 48.0, scaler.scale(16) * 1.3 + 6);
    return AppBar(
      toolbarHeight: height,
      backgroundColor: colors.paper,
      foregroundColor: colors.ink,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: colors.line)),
      leadingWidth: 48,
      leading: IconButton(
        tooltip: '返回',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).pop(false),
      ),
      titleSpacing: 0,
      title: InkWell(
        onTap: () => _showSessionInfo(current, details, readStatus),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              current.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: colors.ink,
              ),
            ),
            if (showMeta)
              Row(
                children: [
                  if (moe && model.reported) ...[
                    CloverModelAvatar(family: _artFamily(model), size: 16),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      readStatus ?? details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        if (!showMeta && readStatus != null)
          Tooltip(
            message: readStatus,
            child: Icon(
              Icons.cloud_off_outlined,
              size: 17,
              color: colors.muted,
            ),
          ),
        if (follows != null &&
            _readable &&
            (tool.supportsActivity || tool.supportsCompletion))
          IconButton(
            tooltip: '关注与通知',
            onPressed: () => _watchSettings(follows, current),
            icon: Icon(
              follows.forSession(current.address).enabled
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_none_outlined,
            ),
          ),
        PopupMenuButton<_ReaderAction>(
          tooltip: '会话操作',
          icon: const Icon(Icons.more_horiz),
          onSelected: (action) {
            switch (action) {
              case _ReaderAction.info:
                _showSessionInfo(current, details, readStatus);
              case _ReaderAction.directory:
                _directory();
              case _ReaderAction.sync:
                monitor.sync(immediate: true);
              case _ReaderAction.devices:
                Navigator.of(context).pop(true);
              case _ReaderAction.gallery:
                _openGallery(context, book);
              case _ReaderAction.theme:
                _showFailure(
                  context,
                  book.setTheme(moe ? CloverTheme.minimal : CloverTheme.moe),
                  '主题保存失败',
                );
              case _ReaderAction.settings:
                _openSettings(context);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: _ReaderAction.info, child: Text('会话信息')),
            if (!current.legacy && _readable && tool.supportsHistory)
              PopupMenuItem(
                value: _ReaderAction.directory,
                enabled: !_jumping,
                child: const Text('轮次目录'),
              ),
            const PopupMenuItem(value: _ReaderAction.sync, child: Text('立即同步')),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: _ReaderAction.devices,
              child: Text('设备'),
            ),
            if (moe)
              const PopupMenuItem(
                value: _ReaderAction.gallery,
                child: Text('角色图鉴'),
              ),
            PopupMenuItem(
              value: _ReaderAction.theme,
              enabled: !book.loading && !book.loadFailed,
              child: Text(moe ? '切换到极简' : '切换到萌主题'),
            ),
            const PopupMenuItem(
              value: _ReaderAction.settings,
              child: Text('设置'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final follows = _FollowScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        monitor,
        widget.book,
        if (follows != null) follows,
      ]),
      builder: (context, _) {
        final current = monitor.sessions
                .where((item) => item.key == session.key)
                .firstOrNull ??
            session;
        final tool = _currentTool(monitor, current);
        final model = current.modelFor(tool);
        final turns = _visibleTurns().reversed.toList();
        final followups = _focused == null && _targetTurn == null
            ? monitor.followupTimeline(current, turns).reversed.toList()
            : const <FollowupTimelineMessage>[];
        final page = _focused ?? _live;
        final readingHistory = _away || _focused != null || _targetTurn != null;
        final canReturn = _away || _focused != null || _new || _holding;
        final inset = _previewInset(context);
        final followup = _readable
            ? monitor.followupAvailability(current)
            : FollowupAvailability.hidden;
        final hasComposer = followup != FollowupAvailability.hidden;
        return Scaffold(
          appBar: _chatBar(current, tool, model, follows,
              compact: readingHistory || MediaQuery.viewInsetsOf(context).bottom > 0,
              readStatus: turns.isEmpty ? null : _readStatus(page)),
          floatingActionButton: canReturn && !hasComposer
              ? FloatingActionButton.extended(
                  tooltip: '回到最新',
                  onPressed: _latest,
                  icon: const Icon(Icons.vertical_align_bottom_rounded),
                  label: Text(_new ? '有新回复 · 回到最新' : '回到最新'),
                )
              : null,
          body: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_jumping) const LinearProgressIndicator(),
                if (_targetTurn != null)
                  ListTile(
                    dense: true,
                    title: Text(_focusError ?? (_jumping ? '正在定位指定轮次' : '等待连接恢复后自动定位轮次')),
                    trailing: TextButton(
                      onPressed: _latest,
                      child: const Text('查看最新'),
                    ),
                  ),
                Expanded(
                  child: _targetTurn != null ? const SizedBox.shrink() : turns.isEmpty && followups.isEmpty
                      ? _firstRead(context, inset)
                      : Align(
                          alignment: Alignment.topCenter,
                          child: _observeTimeline(ListView.builder(
                            controller: _scroll,
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            shrinkWrap: true,
                            reverse: true,
                            padding: EdgeInsets.fromLTRB(inset, 10, inset, 10),
                            itemCount: followups.length + turns.length +
                                (page.hasEarlier ? 1 : 0),
                            findChildIndexCallback: (key) {
                              final outgoing = followups.indexWhere(
                                (message) => ValueKey('followup/${message.id}') == key,
                              );
                              if (outgoing >= 0) return outgoing;
                              final index = turns.indexWhere(
                                (turn) => ValueKey(turn.id) == key,
                              );
                              return index >= 0 ? index + followups.length : null;
                            },
                            itemBuilder: (context, index) {
                              if (index < followups.length) {
                                return _timelineFollowup(followups[index], current, tool);
                              }
                              index -= followups.length;
                              if (index == turns.length) {
                                return Center(
                                  child: TextButton(
                                    onPressed: page.loadingEarlier
                                        ? null
                                        : () {
                                            setState(() => _holding = true);
                                            monitor.earlier(
                                              session,
                                              view: page,
                                            );
                                          },
                                    child: Text(
                                      '已加载 ${turns.length} 轮 · ${page.loadingEarlier ? '正在读取更早轮次' : '加载更早的轮次'}',
                                    ),
                                  ),
                                );
                              }
                              final turn = turns[index];
                              final open =
                                  _expandedTurns[turn.id] ?? index == 0;
                              return KeyedSubtree(
                                key: ValueKey(turn.id),
                                child: _turn(
                                  turn,
                                  open,
                                  current,
                                  tool,
                                  thumbnailCursor: page.cursor,
                                  showHeader: turns.length > 1 ||
                                      page.hasEarlier ||
                                      turn.status != TaskStatus.completed ||
                                      turn.modelFor(current, tool).label !=
                                          model.label,
                                ),
                              );
                            },
                          )),
                        ),
                ),
                if (hasComposer)
                  _FollowupComposer(
                    key: ValueKey(current.key),
                    monitor: monitor,
                    session: current,
                    availability: followup,
                    inset: inset,
                    onSubmitted: _submittedFollowup,
                    statusInTimeline: followups.isNotEmpty && !_away,
                    readingHistory: readingHistory,
                    historyGesture: _historyGesture,
                    onLatest: canReturn || readingHistory ? _latest : null,
                    latestLabel: _new ? '有新回复 · 回到最新' : '回到最新',
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _timelineFollowup(
    FollowupTimelineMessage outgoing,
    Session current,
    AgentTool tool,
  ) {
    final id = 'followup/${outgoing.id}';
    final expanded = _fullMessages.contains(id);
    final colors = _colors(context);
    final activity = switch (outgoing.state) {
      FollowupMessageState.sending => Icons.upload_rounded,
      FollowupMessageState.answering => Icons.hourglass_top_rounded,
      FollowupMessageState.checking ||
      FollowupMessageState.checkingQueue => Icons.sync_rounded,
      _ => null,
    };
    return Column(
      key: ValueKey(id),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        MessageCard(
          message: Message.from({
            'id': id,
            'role': 'user',
            'text': outgoing.text,
          }),
          tool: tool,
          model: current.modelFor(tool),
          session: current,
          monitor: monitor,
          thumbnailCursor: null,
          expanded: expanded,
          onExpand: (anchor) => _keepAnchor(anchor, () {
            if (expanded) {
              _fullMessages.remove(id);
            } else {
              _fullMessages.add(id);
            }
          }),
          onImage: (_, __) {},
        ),
        Padding(
          padding: const EdgeInsets.only(
            right: _messageAvatarSize + _messageAvatarGap,
            bottom: 10,
          ),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (activity != null) ...[
                  ExcludeSemantics(
                    child: Icon(activity, size: 15, color: colors.accent),
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    outgoing.state.label,
                    style: TextStyle(
                      color: activity == null ? colors.muted : colors.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _turn(
    Turn turn,
    bool open,
    Session current,
    AgentTool tool, {
    required String? thumbnailCursor,
    required bool showHeader,
  }) {
    final model = turn.modelFor(current, tool);
    final running = {
      TaskStatus.running,
      TaskStatus.lastRunning,
    }.contains(turn.status);
    Widget messageCard(Message message) =>
        _message(turn, message, tool, model, thumbnailCursor);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader)
            Builder(
              builder: (anchor) => _LineTap(
                onTap: () =>
                    _keepAnchor(anchor, () => _expandedTurns[turn.id] = !open),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '第 ${turn.order + 1} 轮${open ? '' : ' · ${turn.preview}'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          if (model.reported)
                            _meta(
                              anchor,
                              '${model.sourceLabel} · ${model.label}',
                              maxLines: 2,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    _TaskStatusTag(monitor.turnStatus(current, turn)),
                    Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      size: 17,
                    ),
                  ],
                ),
              ),
            ),
          if (open) ...[
            if (showHeader) const SizedBox(height: 7),
            if (turn.updatedAt != null) _TurnTime(turn.updatedAt!),
            ..._turnMessages(turn, running, messageCard),
            if (turn.followupIssue case final issue?)
              Padding(
                padding: const EdgeInsets.only(
                  left: _messageAvatarSize + _messageAvatarGap,
                  top: 4,
                ),
                child: _meta(context, issue.label),
              ),
          ],
        ],
      ),
    );
  }

  Iterable<Widget> _turnMessages(
      Turn turn, bool running, Widget Function(Message) messageCard) sync* {
    final messages = turn.messages;
    var index = 0;
    while (index < messages.length) {
      final start = index++;
      final message = messages[start];
      if (!message.isProgress) {
        yield messageCard(message);
        continue;
      }
      while (index < messages.length && messages[index].isProgress) {
        index++;
      }
      final group = (turn.id, message.id);
      final count = index - start;
      final expanded = _expandedProgress.contains(group);
      yield Builder(
        key: ValueKey(group),
        builder: (anchor) => Padding(
          padding: const EdgeInsets.only(
            left: _messageAvatarSize + _messageAvatarGap,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _keepAnchor(anchor, () {
                if (expanded) {
                  _expandedProgress.remove(group);
                } else {
                  _expandedProgress.add(group);
                }
              }),
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              label: Text(expanded ? '收起过程更新' : '查看 $count 条过程更新'),
            ),
          ),
        ),
      );
      if (expanded) {
        for (var position = start; position < index; position++) {
          yield messageCard(messages[position]);
        }
      } else if (running && index == messages.length) {
        yield messageCard(messages[index - 1]);
      }
    }
  }

  Widget _message(
    Turn turn,
    Message message,
    AgentTool tool,
    ModelChoice model,
    String? thumbnailCursor,
  ) {
    final id = '${turn.id}/${message.id}';
    final expanded = _fullMessages.contains(id);
    return MessageCard(
      key: ValueKey(id),
      message: message,
      tool: tool,
      model: model,
      session: session,
      monitor: monitor,
      thumbnailCursor: thumbnailCursor,
      expanded: expanded,
      onImage: _showImage,
      onExpand: (anchor) => _keepAnchor(anchor, () {
        if (expanded) {
          _fullMessages.remove(id);
        } else {
          _fullMessages.add(id);
        }
      }),
    );
  }
}

class _TurnTime extends StatelessWidget {
  const _TurnTime(this.updatedAt);

  final DateTime updatedAt;

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    final rule = SizedBox(
      width: 24,
      height: 1,
      child: ColoredBox(color: sk.line),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          rule,
          const SizedBox(width: 8),
          Flexible(
            child: _meta(
                context, '本轮更新 · ${_clock(updatedAt, includeDate: true)}'),
          ),
          const SizedBox(width: 8),
          rule,
        ],
      ),
    );
  }
}

class TurnDirectory extends StatefulWidget {
  const TurnDirectory({
    super.key,
    required this.monitor,
    required this.session,
  });
  final Monitor monitor;
  final Session session;

  @override
  State<TurnDirectory> createState() => _TurnDirectoryState();
}

class _TurnDirectoryState extends State<TurnDirectory> {
  final List<TurnHeading> _entries = [];
  int? _next;
  bool _loading = true, _error = false;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final response = await widget.monitor.directory(widget.session, _next);
      if (!mounted) return;
      setState(() {
        _entries.addAll(
          (response['turns'] as List).map(
            (item) => TurnHeading.from(item as Json),
          ),
        );
        _next = response['next'] as int?;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .66,
          child: Column(
            children: [
              Text('轮次目录', style: Theme.of(context).textTheme.titleLarge),
              Expanded(
                child: ListView.builder(
                  itemCount: _entries.length + 1,
                  itemBuilder: (context, index) {
                    if (index < _entries.length) {
                      final turn = _entries[index];
                      return ListTile(
                        title: Text(
                          '第 ${turn.order + 1} 轮 · ${turn.label}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(context, turn),
                      );
                    }
                    if (_loading)
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    if (_error || _next != null)
                      return Center(
                        child: TextButton(
                          onPressed: _fetch,
                          child: Text(_error ? '读取失败，重试' : '加载更早的目录'),
                        ),
                      );
                    return _entries.isEmpty
                        ? const Center(child: Text('暂无轮次'))
                        : const SizedBox.shrink();
                  },
                ),
              ),
            ],
          ),
        ),
      );
}

class MessageCard extends StatelessWidget {
  const MessageCard({
    super.key,
    required this.message,
    required this.tool,
    required this.model,
    required this.session,
    required this.monitor,
    required this.thumbnailCursor,
    required this.expanded,
    required this.onExpand,
    required this.onImage,
  });
  final Message message;
  final AgentTool tool;
  final ModelChoice model;
  final Session session;
  final Monitor monitor;
  final String? thumbnailCursor;
  final bool expanded;
  final ValueChanged<BuildContext> onExpand;
  final void Function(List<MessagePart>, int) onImage;

  Future<void> _copy(BuildContext context, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制'), duration: Duration(seconds: 1)),
      );
  }

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    final user = message.isUser;
    final moe = sk == _moeColors;
    final cloverOnly = !message.isProgress &&
        tool.id == 'codex' &&
        message.id.startsWith(user ? 'clover-local-q-' : 'clover-local-a-');
    final label = user
        ? (cloverOnly ? '你 · 仅三叶窗' : '你')
        : message.isProgress
            ? '${tool.name} · 进度'
            : cloverOnly
                ? '${tool.name} · 仅三叶窗'
                : tool.name;
    final roleText = Text(
      label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: cloverOnly ? sk.accent : sk.ink,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        decoration: cloverOnly ? TextDecoration.underline : null,
      ),
    );
    final role = Flexible(
      child: cloverOnly
          ? Tooltip(
              triggerMode: TooltipTriggerMode.tap,
              message: '这组问答保存在三叶窗，Codex 原窗口中不可见。',
              child: roleText,
            )
          : roleText,
    );
    final copy = message.text.isEmpty
        ? null
        : IconButton(
            tooltip: '复制全文',
            onPressed: () => _copy(context, message.text),
            constraints: const BoxConstraints.tightFor(width: 36, height: 32),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.content_copy_rounded, color: sk.muted, size: 16),
          );
    final avatar = moe
        ? user
            ? const CloverUserAvatar(size: _messageAvatarSize)
            : CloverModelAvatar(
                family: _artFamily(model), size: _messageAvatarSize)
        : Container(
            width: _messageAvatarSize,
            height: _messageAvatarSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: user ? sk.tint : sk.surface,
              border: Border.all(color: sk.line),
            ),
            child: Icon(
              user ? Icons.person_outline_rounded : Icons.terminal_rounded,
              color: sk.muted,
              size: 16,
            ),
          );
    final content = Flexible(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: user ? 500 : 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _messageAvatarSize),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (user && copy != null) copy,
                  role,
                  if (!user && copy != null) copy,
                ],
              ),
            ),
            _bubble(context, user, moe, sk),
          ],
        ),
      ),
    );
    const gap = SizedBox(width: _messageAvatarGap);
    return Padding(
      padding: EdgeInsets.only(
        left: user ? 26 : 0,
        right: user ? 0 : 12,
        bottom: 10,
      ),
      child: Row(
        mainAxisAlignment:
            user ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: user ? [content, gap, avatar] : [avatar, gap, content],
      ),
    );
  }

  Widget _bubble(BuildContext context, bool user, bool moe, _CloverColors sk) {
    final textCount =
        message.parts.where((part) => part.text?.isNotEmpty == true).length;
    final maxLines = ((user || message.isProgress ? 4 : 8) /
            (textCount == 0 ? 1 : textCount))
        .ceil();
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
          color: sk.ink,
          fontSize: 14,
          height: 1.5,
        );
    const rounded = Radius.circular(15);
    const corner = Radius.circular(4);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: user ? (moe ? sk.selected : sk.tint) : (moe ? sk.tint : sk.surface),
        borderRadius: BorderRadius.only(
          topLeft: user ? rounded : corner,
          topRight: user ? corner : rounded,
          bottomLeft: rounded,
          bottomRight: rounded,
        ),
        border: user ? null : Border.all(color: sk.line),
      ),
      child: LayoutBuilder(
        builder: (context, limits) {
          final folded = message.parts.where((part) {
            final text = part.text;
            return text != null &&
                _exceeds(context, text, style, maxLines, limits.maxWidth);
          }).toSet();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._contentParts(context, style, maxLines, folded),
              if (folded.isNotEmpty)
                Builder(
                  builder: (anchor) => TextButton(
                    onPressed: () => onExpand(anchor),
                    child: Text(expanded ? '收起原文' : '展开原文'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _contentParts(
    BuildContext context,
    TextStyle style,
    int maxLines,
    Set<MessagePart> folded,
  ) {
    final children = <Widget>[];
    final pictures =
        message.parts.where((part) => part.imageId != null).toList();
    var thumbnails = <Widget>[];
    void finishThumbnails() {
      if (thumbnails.isEmpty) return;
      children.add(Wrap(spacing: 6, runSpacing: 6, children: thumbnails));
      thumbnails = [];
    }

    for (final part in message.parts) {
      if (part.imageId != null && tool.supportsImages) {
        thumbnails.add(
          SizedBox.square(
            key: ValueKey(part.imageId),
            dimension: 88,
            child: ImageThumb(
              monitor: monitor,
              session: session,
              part: part,
              cursor: thumbnailCursor,
              open: () => onImage(pictures, pictures.indexOf(part)),
            ),
          ),
        );
        continue;
      }
      final text = part.text;
      if (text == null || text.isEmpty) continue;
      finishThumbnails();
      children.add(
        !expanded && folded.contains(part)
            ? Text(
                _markdownPreview(part),
                style: style,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
              )
            : _markdown(context, text, style),
      );
    }
    finishThumbnails();
    return [
      for (final (index, child) in children.indexed)
        Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : 6),
          child: child,
        ),
    ];
  }

  static final _previews = Expando<String>();

  String _markdownPreview(MessagePart part) => _previews[part] ??= () {
        final document = md.Document(
          extensionSet: md.ExtensionSet.gitHubFlavored,
          encodeHtml: false,
        );
        final nodes =
            document.parseLines(const LineSplitter().convert(part.text!));
        final preview = nodes.map(_previewText).join('\n\n').trimRight();
        return preview.length > 1500
            ? '${String.fromCharCodes(preview.runes.take(900))}…'
            : preview;
      }();

  String _previewText(md.Node node) {
    if (node is! md.Element) return node.textContent;
    if (node.tag == 'img') return node.attributes['alt'] ?? '原图不可用';
    if (node.tag == 'br') return '\n';
    final separator = switch (node.tag) {
      'ul' || 'ol' || 'blockquote' || 'table' || 'thead' || 'tbody' => '\n',
      'tr' => '  ',
      _ => '',
    };
    return node.children?.map(_previewText).join(separator) ?? '';
  }

  bool _exceeds(
    BuildContext context,
    String text,
    TextStyle style,
    int lines,
    double width,
  ) {
    if (text.length > 1500) return true;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: lines,
    )..layout(maxWidth: width);
    final exceeds = painter.didExceedMaxLines;
    painter.dispose();
    return exceeds;
  }

  Widget _markdown(BuildContext context, String text, TextStyle style) {
    final sk = _colors(context);
    return MarkdownBody(
      data: text,
      selectable: true,
      onTapLink: (text, href, title) {
        if (href != null) _copy(context, href);
      },
      imageBuilder: (_, title, alt) =>
          Text(alt ?? title ?? '原图不可用', style: TextStyle(color: sk.muted)),
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: style,
        a: TextStyle(color: sk.accent, decoration: TextDecoration.underline),
        code: TextStyle(fontFamily: 'monospace', color: sk.ink, fontSize: 13),
        codeblockDecoration: BoxDecoration(
          color: sk.paper,
          border: Border.all(color: sk.line),
          borderRadius: BorderRadius.circular(8),
        ),
        codeblockPadding: const EdgeInsets.all(10),
      ),
    );
  }
}

class ImageThumb extends StatefulWidget {
  const ImageThumb({
    super.key,
    required this.monitor,
    required this.session,
    required this.part,
    required this.cursor,
    required this.open,
  });
  final Monitor monitor;
  final Session session;
  final MessagePart part;
  final String? cursor;
  final VoidCallback open;

  @override
  State<ImageThumb> createState() => _ImageThumbState();
}

class _ImageThumbState extends State<ImageThumb> {
  Future<Uint8List>? _bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ImageThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cursor != widget.cursor ||
        oldWidget.part.imageId != widget.part.imageId ||
        oldWidget.part.available != widget.part.available ||
        oldWidget.session.key != widget.session.key ||
        oldWidget.monitor != widget.monitor) {
      _load();
    }
  }

  void _load() {
    _bytes = widget.part.available
        ? widget.monitor.image(widget.session, widget.part)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    return SizedBox(
      height: 124,
      child: Material(
        color: sk.paper,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.open,
          child: FutureBuilder<Uint8List>(
            future: _bytes,
            builder: (context, snapshot) {
              if (_bytes == null || snapshot.hasError)
                return Center(
                  child: Text('原图不可用', style: TextStyle(color: sk.muted)),
                );
              if (!snapshot.hasData)
                return const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              return Image.memory(
                snapshot.data!,
                fit: BoxFit.contain,
                semanticLabel: '图片缩略图，点击查看原图',
                errorBuilder: (context, error, stack) =>
                    const Center(child: Text('原图不可用')),
              );
            },
          ),
        ),
      ),
    );
  }
}

class ImageViewer extends StatefulWidget {
  const ImageViewer({
    super.key,
    required this.monitor,
    required this.session,
    required this.parts,
    required this.initial,
  });
  final Monitor monitor;
  final Session session;
  final List<MessagePart> parts;
  final int initial;

  @override
  State<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<ImageViewer> {
  late int _index = widget.initial;
  late final _pages = PageController(initialPage: _index);
  Future<Uint8List>? _original;

  @override
  void initState() {
    super.initState();
    _load(_index);
  }

  void _load(int index) {
    final part = widget.parts[index];
    _original = part.available
        ? widget.monitor.image(widget.session, part, original: true)
        : null;
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('图片 ${_index + 1} / ${widget.parts.length}'),
          actions: [
            IconButton(
              tooltip: '上一张',
              onPressed:
                  _index == 0 ? null : () => _pages.jumpToPage(_index - 1),
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: '下一张',
              onPressed: _index == widget.parts.length - 1
                  ? null
                  : () => _pages.jumpToPage(_index + 1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        backgroundColor: _colors(context).ink,
        body: SafeArea(
          child: PageView.builder(
            controller: _pages,
            itemCount: widget.parts.length,
            onPageChanged: (index) => setState(() {
              _index = index;
              _load(index);
            }),
            itemBuilder: (context, index) {
              if (index != _index) return const SizedBox.shrink();
              return FutureBuilder<Uint8List>(
                key: ValueKey(index),
                future: _original,
                builder: (context, snapshot) {
                  if (_original == null || snapshot.hasError)
                    return const Center(
                      child:
                          Text('原图不可用', style: TextStyle(color: Colors.white)),
                    );
                  if (!snapshot.hasData)
                    return Center(
                      child: CircularProgressIndicator(
                        color: _colors(context).signal,
                      ),
                    );
                  return InteractiveViewer(
                    minScale: 1,
                    maxScale: 5,
                    child: Center(
                      child: Image.memory(
                        snapshot.data!,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stack) => const Text(
                          '原图不可用',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      );
}
