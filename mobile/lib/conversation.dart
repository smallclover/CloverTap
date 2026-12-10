part of 'main.dart';

enum _ReaderAction {
  info,
  sync,
  stopWaiting,
  devices,
  gallery,
  theme,
  settings,
}

const _messageAvatarSize = 28.0;
const _messageAvatarGap = 8.0;

typedef _ReadingTurn = ({String id, int order, String topic});

class SessionDetail extends StatefulWidget {
  const SessionDetail({
    super.key,
    required this.book,
    required this.monitor,
    required this.session,
    this.initialTurn,
    this.completionNotice,
    this.noticeTurnOrder,
  });
  final DeviceBook book;
  final Monitor monitor;
  final Session session;
  final String? initialTurn;
  final bool? completionNotice;
  final int? noticeTurnOrder;

  @override
  State<SessionDetail> createState() => _SessionDetailState();
}

class _SessionDetailState extends State<SessionDetail>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _openingTurn = GlobalKey();
  final _timelineViewport = GlobalKey();
  final _noticeReplyAnchor = GlobalKey();
  final _turnAnchors = <String, GlobalKey>{};
  final _editor = GlobalKey<_FollowupComposerState>();
  final Map<String, bool> _expandedTurns = {};
  final Set<String> _fullMessages = {};
  final Set<(String, String)> _expandedProgress = {};
  List<Turn> _shown = [];
  List<FollowupTimelineMessage> _shownFollowups = const [];
  History? _focused;
  bool _away = false, _holding = false, _new = false, _jumping = false;
  int? _lastReply;
  String? _shownEpoch;
  String? _targetTurn;
  String? _localDirectoryTurn;
  MobileCopy? _focusError;
  int _focusRequest = 0, _retryCount = 0;
  Timer? _focusRetry;
  bool _revealingFollowup = false;
  int _historyGesture = 0;
  double? _historyViewportBottom;
  bool _wasOnline = false;
  bool _visible = true;
  bool _openingPlaced = false;
  bool _showingOpening = true;
  String? _openingTurnId;
  bool _alignOpeningStart = false;
  bool _openingAlignmentAllowed = true;
  bool _openingAlignmentScheduled = false;
  bool _adjustingOpening = false;
  bool _readerOverlayOpen = false;
  bool _readingTurnScheduled = false;
  Map<String, _ReadingTurn> _readingTurns = const {};
  _ReadingTurn? _readingTurn;
  String? _alignSelectedTurn;
  bool _selectedAlignmentScheduled = false;
  String? _directoryAnchorId;
  String? _noticeReplyTurn;
  bool _alignNoticeReply = false;
  bool _noticeAlignmentScheduled = false;
  double _noticeBottomPadding = 0;

  Monitor get monitor => widget.monitor;
  Session get session => widget.session;
  History get _live => monitor.history(session);
  bool get _readable =>
      monitor.canViewShared &&
      identical(widget.book.device(session.host), monitor) &&
      monitor.shares(session.tool.id, session.projectId) &&
      monitor.sessionTool(session).supportsHistory;

  List<ReaderTurn> _turnOrder(
    List<Turn> turns,
    Iterable<FollowupTimelineMessage> outgoing,
  ) =>
      readerTurnOrder(
        [
          for (final turn in turns)
            (id: turn.id, order: turn.order, time: turn.updatedAt),
        ],
        outgoing.where((entry) => entry.turnId == null),
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wasOnline = monitor.online;
    monitor.addListener(_connectionForFocus);
    _scroll.addListener(_updateReadingPosition);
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
        turns.reversed.take(2).map((turn) => Object.hash(
              turn.id,
              turn.status,
              turn.followupIssue,
              turn.model.id,
              turn.model.family,
              turn.model.source,
              turn.model.actualId,
              turn.model.actualFamily,
              turn.updatedAt,
              Object.hashAll(turn.messages.map((message) => Object.hash(
                    message.id,
                    message.isProgress,
                    message.text,
                    message.model.id,
                    message.model.family,
                    message.model.source,
                    message.replyModel?.id,
                    message.replyModel?.family,
                    Object.hashAll(message.parts.map((part) =>
                        Object.hash(part.text, part.imageId, part.available))),
                  ))),
            )),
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
    if (_readerOverlayOpen) return _focused?.turns ?? _shown;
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
      if (mounted &&
          _scroll.hasClients &&
          (historyGesture == null || historyGesture == _historyGesture)) {
        _scroll.jumpTo(0);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _submittedFollowup() {
    final previousId = _turnOrder(_shown, _shownFollowups).lastOrNull?.id;
    if (previousId != null && !_away && _focused == null) {
      _expandedTurns.putIfAbsent(previousId, () => true);
    }
    _latest();
  }

  void _updateReadingPosition() {
    if (!mounted || !_scroll.hasClients || _readerOverlayOpen) return;
    _scheduleReadingTurn();
    if (_showingOpening ||
        _revealingFollowup ||
        _alignSelectedTurn != null ||
        _directoryAnchorId != null) {
      return;
    }
    final away = _scroll.offset > 90;
    if (away != _away) setState(() => _away = away);
  }

  RenderBox? _turnBox(String id) {
    final object = _turnAnchors[id]?.currentContext?.findRenderObject();
    return object is RenderBox && object.attached && object.hasSize
        ? object
        : null;
  }

  void _scheduleReadingTurn() {
    if (_readingTurnScheduled || _readerOverlayOpen) return;
    _readingTurnScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readingTurnScheduled = false;
      if (!mounted || _readerOverlayOpen) return;
      final viewport = _timelineViewport.currentContext?.findRenderObject();
      if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize) {
        return;
      }
      final start = viewport.localToGlobal(Offset.zero).dy;
      final end = start + viewport.size.height;
      final boundary = math.min(start + 18, end);
      _ReadingTurn? reading;
      var firstTop = double.infinity;
      for (final turn in _readingTurns.values) {
        final box = _turnBox(turn.id);
        if (box == null) continue;
        final top = box.localToGlobal(Offset.zero).dy;
        if (top < firstTop && top < end && top + box.size.height > boundary) {
          reading = turn;
          firstTop = top;
        }
      }
      if (reading != null && reading != _readingTurn) {
        setState(() => _readingTurn = reading);
      }
    });
  }

  void _startReadingGesture() {
    _alignNoticeReply = false;
    _revealingFollowup = false;
    _alignSelectedTurn = null;
    _historyViewportBottom = null;
    _editor.currentState?.dismissEditor();
    setState(() {
      _openingPlaced = true;
      _showingOpening = false;
      _historyGesture++;
      _away = _scroll.hasClients && _scroll.offset > 90;
    });
  }

  bool _timelineDrag(ScrollStartNotification notification) {
    if (notification.depth == 0 && !_adjustingOpening) {
      _openingAlignmentAllowed = false;
    }
    if (notification.depth == 0 && notification.dragDetails != null) {
      _startReadingGesture();
    }
    return false;
  }

  bool _timelineUserScroll(UserScrollNotification notification) {
    if (notification.depth == 0 &&
        notification.direction != ScrollDirection.idle &&
        (_showingOpening ||
            _revealingFollowup ||
            _alignSelectedTurn != null ||
            _historyViewportBottom != null)) {
      _startReadingGesture();
    }
    return false;
  }

  double? _timelineBottom() {
    final viewport = _timelineViewport.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize) {
      return null;
    }
    return viewport.localToGlobal(Offset(0, viewport.size.height)).dy;
  }

  void _preserveHistoryViewport() {
    _alignSelectedTurn = null;
    _historyViewportBottom = _timelineBottom();
  }

  bool _timelineMetrics(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    _scheduleReadingTurn();
    final previousBottom = _historyViewportBottom;
    if (previousBottom != null && _scroll.hasClients) {
      // The reverse list measures pixels from the bottom. Hold the same reading
      // position when the editor or keyboard moves that edge of the viewport.
      final bottom = _timelineBottom();
      if (bottom != null) {
        _historyViewportBottom = bottom;
        final position = _scroll.position;
        final pixels = (position.pixels + previousBottom - bottom)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((pixels - position.pixels).abs() > .5) _scroll.jumpTo(pixels);
      }
    } else if (_revealingFollowup &&
        _scroll.hasClients &&
        _scroll.offset > .5) {
      _jumpBottom(historyGesture: _historyGesture);
    } else if (_alignSelectedTurn != null) {
      _scheduleSelectedAlignment();
    } else if (_alignNoticeReply) {
      _scheduleNoticeAlignment();
    } else {
      _scheduleOpeningAlignment();
    }
    return false;
  }

  Widget _observeTimeline(Widget child) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _timelineMetrics,
        child: NotificationListener<ScrollStartNotification>(
          onNotification: _timelineDrag,
          child: NotificationListener<UserScrollNotification>(
            onNotification: _timelineUserScroll,
            child: child,
          ),
        ),
      );

  void _latest() {
    _editor.currentState?.dismissEditor();
    _historyViewportBottom = null;
    _alignSelectedTurn = null;
    _directoryAnchorId = null;
    _clearNoticeLanding();
    _revealingFollowup = true;
    _focusRequest++;
    _focusRetry?.cancel();
    setState(() {
      _openingPlaced = true;
      _showingOpening = false;
      _localDirectoryTurn = null;
      _targetTurn = null;
      _focusError = null;
      _jumping = false;
      _focused = null;
      _holding = _new = _away = false;
      _shown = _live.turns;
      _shownEpoch = _live.epoch;
      _lastReply = _replyStamp(_shown);
      final latest =
          _turnOrder(_shown, monitor.followupTimeline(session, _shown))
              .lastOrNull
              ?.id;
      if (latest != null) _expandedTurns.remove(latest);
    });
    _jumpBottom();
  }

  void _keepAnchor(BuildContext anchor, VoidCallback change) {
    _openingAlignmentAllowed = false;
    _alignSelectedTurn = null;
    _alignNoticeReply = false;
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
          .clamp(_scroll.position.minScrollExtent,
              _scroll.position.maxScrollExtent)
          .toDouble();
      if ((next - _scroll.offset).abs() > 1) _scroll.jumpTo(next);
    });
  }

  Future<T?> _openReaderOverlay<T>(Widget child, {bool sheet = false}) async {
    if (_readerOverlayOpen) return null;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final barrierLabel =
        MaterialLocalizations.of(context).modalBarrierDismissLabel;
    _readerOverlayOpen = true;
    _openingAlignmentAllowed = false;
    _revealingFollowup = false;
    if (_away || _focused != null || _localDirectoryTurn != null) {
      _preserveHistoryViewport();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      return await Navigator.of(context).push<T>(
        PageRouteBuilder<T>(
          opaque: false,
          allowSnapshotting: false,
          transitionDuration:
              reducedMotion ? Duration.zero : readerAppearDuration,
          reverseTransitionDuration: Duration.zero,
          transitionsBuilder: readerPanelTransition,
          pageBuilder: (context, animation, secondaryAnimation) => Stack(
            fit: StackFit.expand,
            children: [
              ModalBarrier(
                key: const ValueKey('session-reader-overlay-barrier'),
                color: const Color(0x57000000),
                dismissible: sheet,
                semanticsLabel: sheet ? barrierLabel : null,
                onDismiss: sheet ? () => Navigator.pop(context) : null,
              ),
              child,
            ],
          ),
        ),
      );
    } finally {
      _readerOverlayOpen = false;
      if (mounted) {
        _scheduleReadingTurn();
        WidgetsBinding.instance.ensureVisualUpdate();
      }
    }
  }

  Future<void> _directory(History page, String? currentId) async {
    final target = await _openReaderOverlay<TurnHeading>(
      TurnDirectory(
        monitor: monitor,
        session: session,
        currentId: currentId,
        history: page,
      ),
    );
    if (target != null && mounted) await _selectDirectoryTurn(target.id);
  }

  Future<void> _selectDirectoryTurn(String id) async {
    final turns = _live.turns;
    final outgoing = monitor.followupTimeline(session, turns);
    final latest = _turnOrder(turns, outgoing).lastOrNull?.id;
    if (latest == id) {
      _latest();
      return;
    }
    if (id.startsWith('followup/')) {
      final entry =
          outgoing.where((item) => followupTurnId(item.id) == id).firstOrNull;
      if (entry == null || entry.turnId == latest && latest != null) {
        _latest();
      } else if (entry.turnId case final linked?) {
        await _focusTurn(linked, alignStart: true);
      } else {
        _focusRequest++;
        _focusRetry?.cancel();
        _revealingFollowup = false;
        _historyViewportBottom = null;
        _clearNoticeLanding();
        _editor.currentState?.dismissEditor();
        setState(() {
          _openingPlaced = true;
          _showingOpening = false;
          _targetTurn = null;
          _focusError = null;
          _jumping = false;
          _focused = null;
          _localDirectoryTurn = id;
          _directoryAnchorId = id;
          _historyGesture++;
          _holding = true;
          _shown = _live.turns;
          _shownEpoch = _live.epoch;
          _lastReply = _replyStamp(_shown);
          _shownFollowups = outgoing;
          _expandedTurns[id] = true;
        });
        _positionSelectedTurn(id);
      }
      return;
    }
    await _focusTurn(id, alignStart: true);
  }

  Future<void> _focusTurn(String id, {bool alignStart = false}) async {
    if (alignStart) _clearNoticeLanding();
    _revealingFollowup = false;
    _historyViewportBottom = null;
    _editor.currentState?.dismissEditor();
    _openingPlaced = true;
    _showingOpening = false;
    _localDirectoryTurn = null;
    _historyGesture++;
    _focusRetry?.cancel();
    _retryCount = 0;
    _alignSelectedTurn = alignStart ? id : null;
    _directoryAnchorId = null;
    final loaded = alignStart
        ? monitor.loadedDirectoryHistory(session, id, view: _focused)
        : null;
    if (loaded case final page?) {
      _focusRequest++;
      setState(() {
        _holding = true;
        _focused = page;
        _directoryAnchorId = id;
        _targetTurn = null;
        _focusError = null;
        _jumping = false;
        _expandedTurns[id] = true;
      });
      _positionSelectedTurn(id);
      return;
    }
    _targetTurn = id;
    await _readFocus(id);
  }

  void _positionSelectedTurn(String id) {
    _alignSelectedTurn = id;
    _jumpBottom(historyGesture: _historyGesture);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _alignSelectedTurn == id) _scheduleSelectedAlignment();
    });
  }

  void _scheduleSelectedAlignment() {
    if (_selectedAlignmentScheduled || _readerOverlayOpen) return;
    final id = _alignSelectedTurn;
    if (id == null) return;
    _selectedAlignmentScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectedAlignmentScheduled = false;
      if (!mounted || !_scroll.hasClients || _alignSelectedTurn != id) return;
      final box = _turnBox(id);
      final viewport = _timelineViewport.currentContext?.findRenderObject();
      if (box == null || viewport is! RenderBox || !viewport.hasSize) return;
      final wanted = viewport.localToGlobal(Offset.zero).dy + 2;
      final top = box.localToGlobal(Offset.zero).dy;
      final position = _scroll.position;
      final next = (position.pixels + wanted - top)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((next - position.pixels).abs() > .5) _scroll.jumpTo(next);
      _scheduleReadingTurn();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _clearNoticeLanding() {
    _noticeReplyTurn = null;
    _alignNoticeReply = false;
    _noticeBottomPadding = 0;
  }

  void _scheduleNoticeAlignment() {
    if (!_alignNoticeReply || _noticeAlignmentScheduled || _readerOverlayOpen) {
      return;
    }
    _noticeAlignmentScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _noticeAlignmentScheduled = false;
      if (!mounted ||
          !_alignNoticeReply ||
          !_scroll.hasClients ||
          _readerOverlayOpen) return;
      final reply = _noticeReplyAnchor.currentContext?.findRenderObject();
      final viewport = _timelineViewport.currentContext?.findRenderObject();
      if (reply is! RenderBox ||
          !reply.hasSize ||
          viewport is! RenderBox ||
          !viewport.hasSize) return;
      final top = viewport.localToGlobal(Offset.zero).dy;
      final delta = top + 4 - reply.localToGlobal(Offset.zero).dy;
      // The reverse list can scroll down only as far as its bottom padding.
      // For a short reply, add just enough room to place its start at the top.
      final desired = _scroll.offset + delta;
      final padding = math.max(0.0, _noticeBottomPadding - desired);
      if ((padding - _noticeBottomPadding).abs() > .5) {
        setState(() => _noticeBottomPadding = padding);
        _scheduleNoticeAlignment();
        return;
      }
      final position = _scroll.position;
      _jumpToOpening(desired
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _placeOpening(String turnId, {required bool atStart}) {
    if (_openingPlaced) return;
    _openingPlaced = true;
    _openingTurnId = turnId;
    _alignOpeningStart = atStart;
    _scheduleOpeningAlignment();
  }

  void _scheduleOpeningAlignment() {
    if (_openingTurnId == null ||
        !_showingOpening ||
        !_openingAlignmentAllowed ||
        _openingAlignmentScheduled) {
      return;
    }
    _openingAlignmentScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openingAlignmentScheduled = false;
      if (!mounted ||
          !_scroll.hasClients ||
          !_showingOpening ||
          !_openingAlignmentAllowed) {
        return;
      }
      if (_alignOpeningStart) {
        _jumpToOpening(_scroll.position.maxScrollExtent);
        return;
      }
      final anchor = _openingTurn.currentContext?.findRenderObject();
      final viewport = _timelineViewport.currentContext?.findRenderObject();
      if (anchor is! RenderBox || viewport is! RenderBox) return;
      final wanted = viewport.localToGlobal(Offset.zero).dy + 4;
      final current = anchor.localToGlobal(Offset.zero).dy;
      if (current >= wanted) return;
      final offset = (_scroll.offset + wanted - current)
          .clamp(0.0, _scroll.position.maxScrollExtent)
          .toDouble();
      _jumpToOpening(offset);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _jumpToOpening(double offset) {
    if ((offset - _scroll.offset).abs() <= .5) return;
    _adjustingOpening = true;
    try {
      _scroll.jumpTo(offset);
    } finally {
      _adjustingOpening = false;
    }
  }

  void _connectionForFocus() {
    final recovered = monitor.online && !_wasOnline;
    _wasOnline = monitor.online;
    if (!recovered || _jumping || _targetTurn == null || _focusError != null)
      return;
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
      final alignStart = _alignSelectedTurn == id;
      final page = await monitor.around(session, id, includeNewer: alignStart);
      if (!current()) return;
      if (!_readable) throw const ApiError(403, null);
      final turn = page.turns.firstWhere((turn) => turn.id == id);
      final completion = !alignStart &&
          id == widget.initialTurn &&
          (widget.completionNotice ?? turn.status == TaskStatus.completed);
      final reply = turn.finalReply;
      if (completion &&
          (turn.status != TaskStatus.completed ||
              reply == null ||
              !reply.parts.any((part) =>
                  part.imageId != null ||
                  part.text?.trim().isNotEmpty == true))) {
        setState(() {
          _jumping = false;
          _focusError = MobileCopy.notificationReplyUnavailable;
        });
        return;
      }
      setState(() {
        _focused = page;
        if (alignStart) _directoryAnchorId = id;
        _targetTurn = null;
        _jumping = false;
        _expandedTurns[id] = true;
        if (completion && reply != null) {
          _noticeReplyTurn = id;
          _alignNoticeReply = true;
          _fullMessages.add('$id/${reply.id}');
        }
      });
      if (_alignSelectedTurn == id) {
        _positionSelectedTurn(id);
      } else if (completion) {
        _scheduleNoticeAlignment();
      } else {
        _jumpBottom();
      }
    } catch (error) {
      if (!current()) return;
      final retry = _readable && retryableTurnRead(error);
      setState(() {
        _jumping = false;
        if (!retry) {
          _focusError = switch (error) {
            ApiError(status: 401 || 403) ||
            PinnedIdentityMismatch() =>
              MobileCopy.sessionAccessLost,
            ApiError(status: 404 || 410) => MobileCopy.turnNotFound,
            _ => MobileCopy.turnUnavailable,
          };
        }
      });
      if (retry) {
        const seconds = [1, 3, 6, 12, 20];
        _scheduleFocus(
            id,
            Duration(
                seconds: seconds[_retryCount.clamp(0, seconds.length - 1)]));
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
        builder: (context) => _watchOptions(follows, current),
      );

  Widget _watchOptions(
    SessionFollows follows,
    Session current, {
    bool inline = false,
  }) =>
      ListenableBuilder(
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
              padding: EdgeInsets.fromLTRB(
                  inline ? 0 : 16, 0, inline ? 0 : 16, inline ? 4 : 18),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 3,
                  ),
                  child: Text(
                    MobileCopy.followingAndNotifications.of(context),
                    style: inline
                        ? Theme.of(context).textTheme.titleSmall
                        : Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (options.toolLive || options.toolCompletion)
                  ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title:
                        Text(MobileCopy.followingVia.of(context, [tool.name])),
                    subtitle:
                        Text(MobileCopy.toolFollowExplanation.of(context)),
                  ),
                if (tool.supportsActivity)
                  SwitchListTile(
                    title: Text(MobileCopy.liveUpdates.of(context)),
                    subtitle: options.live
                        ? Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              switch (follows.liveTaskStatus(current.address)) {
                                TaskStatus.running =>
                                  const _TaskStatusTag(TaskStatus.running),
                                TaskStatus.lastRunning =>
                                  const _TaskStatusTag(TaskStatus.lastRunning),
                                _ => Text(follows.liveStatus(current.address)),
                              },
                              Text(
                                active
                                    ? (support.promoted
                                        ? MobileCopy.systemLiveUpdates
                                            .of(context)
                                        : MobileCopy.standardWatchNotification
                                            .of(context))
                                    : MobileCopy.syncingInApp.of(context),
                              ),
                            ],
                          )
                        : Text(MobileCopy.silentWatchStatus.of(context)),
                    value: options.sessionLive,
                    onChanged: ready
                        ? (value) => _showFailure(
                              context,
                              follows.setOptions(current, live: value),
                              MobileCopy.couldNotSaveFollowSettings.of(context),
                            )
                        : null,
                  ),
                if (tool.supportsCompletion)
                  SwitchListTile(
                    title: Text(
                        MobileCopy.notifyMeWhenThisTurnFinishes.of(context)),
                    subtitle: Text(!options.completion
                        ? MobileCopy.notifyAfterConfirmed.of(context)
                        : options.seen == null
                            ? MobileCopy.waitingForFirstTurn.of(context)
                            : active
                                ? MobileCopy.backgroundCompletionEnabled
                                    .of(context)
                                : MobileCopy.backgroundWatchPaused.of(context)),
                    value: options.sessionCompletion,
                    onChanged: ready
                        ? (value) => _showFailure(
                              context,
                              follows.setOptions(current, completion: value),
                              MobileCopy.couldNotSaveAlertSettings.of(context),
                            )
                        : null,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: _meta(
                    context,
                    follows.loadFailed
                        ? MobileCopy.followSettingsReadError.of(context)
                        : !options.enabled
                            ? MobileCopy.backgroundWatchCardHelp.of(context)
                            : active
                                ? MobileCopy.backgroundWatchBatteryLimits
                                    .of(context)
                                : MobileCopy.backgroundWatchStopped.of(context),
                    maxLines: 5,
                  ),
                ),
                if (!support.enabled ||
                    options.enabled && !support.runningEnabled ||
                    options.completion && !support.completedEnabled)
                  ListTile(
                    title: Text(MobileCopy.notificationSettings.of(context)),
                    subtitle: Text(
                        MobileCopy.notificationCategoryDisabled.of(context)),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => _showFailure(
                      context,
                      follows.notices.openSettings(),
                      MobileCopy.couldNotOpenNotificationSettings.of(context),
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
                      child:
                          Text(MobileCopy.resumeBackgroundUpdates.of(context)),
                    ),
                  ),
              ],
            ),
          );
        },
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
      _ when !monitor.shares(session.tool.id, session.projectId) => (
          MobileCopy.projectNoLongerShared.of(context),
          false,
          false
        ),
      _ when !monitor.sessionTool(session).supportsHistory => (
          MobileCopy.toolHistoryUnavailable.of(context),
          false,
          false
        ),
      Connection.revoked => (
          MobileCopy.checkChannelPermission.of(context),
          false,
          false
        ),
      Connection.bindingExpired => (
          MobileCopy.pairingExpiredRescan.of(context),
          false,
          false
        ),
      _ when !_readable => (
          MobileCopy.cannotReadThisSession.of(context),
          false,
          false
        ),
      _ when _live.unavailable => (
          MobileCopy.sessionUnavailable.of(context),
          false,
          true
        ),
      _ when _live.epoch != null && !_live.fromCache => (
          MobileCopy.noPublicMessagesYet.of(context),
          false,
          false
        ),
      _ when _live.indexing => (
          MobileCopy.indexingHistory.of(context),
          true,
          false
        ),
      _ when _live.refreshFailed && !monitor.online => (
          MobileCopy.noConnectionToTheComputer.of(context),
          false,
          true
        ),
      _ when _live.refreshFailed => (
          MobileCopy.sessionSourceUnavailable.of(context),
          false,
          true
        ),
      Connection.checkingSource => (
          MobileCopy.indexingHistory.of(context),
          true,
          false
        ),
      Connection.sourceUnavailable => (
          MobileCopy.sessionSourceUnavailable.of(context),
          false,
          true
        ),
      Connection.offline => (
          MobileCopy.noConnectionToTheComputer.of(context),
          false,
          true
        ),
      Connection.loading || Connection.connecting || Connection.unpaired => (
          MobileCopy.connectingToTheComputer.of(context),
          true,
          false
        ),
      _ when _live.loadingInitial || _live.refreshing => (
          MobileCopy.loadingSession.of(context),
          true,
          false,
        ),
      _ when _live.epoch != null => (
          MobileCopy.noPublicMessagesYet.of(context),
          false,
          false
        ),
      _ => (MobileCopy.noSessionContentAvailableYet.of(context), false, true),
    };
    if (busy) {
      final colors = _colors(context);
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 12),
          child: Semantics(
            key: const ValueKey('session-first-read-loading'),
            label: message,
            liveRegion: true,
            excludeSemantics: true,
            child: Container(
              width: 248,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
              decoration: BoxDecoration(
                color: colors.tint,
                border: Border.all(color: colors.line),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (MediaQuery.disableAnimationsOf(context))
                    Icon(
                      Icons.hourglass_top_rounded,
                      size: 20,
                      color: colors.accent,
                    )
                  else
                    LinearProgressIndicator(
                      minHeight: 4,
                      color: colors.accent,
                      backgroundColor: colors.selected,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 18, inset, 0),
      child: Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _meta(context, message),
            if (retry)
              TextButton(
                onPressed: () => monitor.refreshSession(session, retry: true),
                child: Text(MobileCopy.tryAgain.of(context)),
              ),
          ],
        ),
      ),
    );
  }

  String? _readStatus(History page) {
    if (_live.unavailable) return MobileCopy.showingReadHistory.of(context);
    if (_live.indexing) return MobileCopy.indexingHistory.of(context);
    if (page.fromCache) {
      final at = page.cachedAt;
      final cached = at == null
          ? MobileCopy.cachedHistory.of(context)
          : MobileCopy.cachedHistoryMessage
              .of(context, [_clock(at, includeDate: true)]);
      return monitor.online
          ? cached
          : '${MobileCopy.computer.of(context, [
                  _deviceStatus(monitor, context)
                ])} · $cached';
    }
    return monitor.online
        ? null
        : MobileCopy.computer.of(context, [_deviceStatus(monitor, context)]);
  }

  Future<void> _showSessionInfo(
    Session current,
    AgentTool tool,
    ModelChoice model,
    int turnCount,
  ) async {
    await _openReaderOverlay<void>(
      ListenableBuilder(
        listenable: Listenable.merge([monitor, widget.book]),
        builder: (context, _) {
          if (!_readable) return const SizedBox.shrink();
          final status = monitor.connection == Connection.offline
              ? MobileCopy.offlineCache.of(context)
              : monitor.sessionStatus(current).label;
          return SessionInfoPanel(
            title: current.displayTitle,
            byline: '${tool.name} · ${MobileCopy.sessionTurnCount.of(context, [
                  turnCount
                ])}',
            tool: _ToolBrand(tool, size: 36, walletTile: true),
            facts: [
              (MobileCopy.sessionDevice, monitor.deviceName),
              (MobileCopy.project, current.displayProject),
              (
                MobileCopy.model,
                model.reported
                    ? _modelEvidenceName(context, model, toolId: tool.id)
                    : MobileCopy.modelNotReported.of(context)
              ),
              (MobileCopy.sessionStatusLabel, status),
            ],
          );
        },
      ),
      sheet: true,
    );
  }

  PreferredSizeWidget _chatBar(
    Session current,
    AgentTool tool,
    ModelChoice model,
    SessionFollows? follows, {
    required bool compact,
    required bool readingHistory,
    required History page,
    required String? currentId,
    required int turnCount,
    _ReadingTurn? reading,
    String? readStatus,
  }) {
    final book = widget.book;
    final moe = isCloverMoe(context);
    final colors = _colors(context);
    final details = [
      tool.name,
      if (model.reported)
        '${model.sourceCopy.of(context)} · ${_modelEvidenceName(context, model, toolId: tool.id)}',
      current.displayProject,
    ].join(' · ');
    final scaler = MediaQuery.textScalerOf(context);
    final showHeader = !compact && scaler.scale(16) <= 23;
    final height = math.max(52.0, scaler.scale(16) * 1.3 + 6);
    final canFollow = follows != null &&
        _readable &&
        (tool.supportsActivity || tool.supportsCompletion);
    final canOpenDirectory =
        !current.legacy && _readable && tool.supportsHistory;
    final draft = monitor.followupDraft(current);
    final stopWaitingId = draft.canDiscard ? draft.submittedId : null;
    final inset = cloverPageInset(context);
    final largeTitleSize =
        moe ? (MediaQuery.sizeOf(context).width <= 340 ? 27.0 : 30.0) : 24.0;
    final title = Text(
      current.displayTitle,
      maxLines: showHeader ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: cloverHeading(showHeader ? largeTitleSize : 15).copyWith(
        color: colors.ink,
        letterSpacing: showHeader ? -largeTitleSize * .04 : 0,
      ),
    );
    void showInfo() => _showSessionInfo(current, tool, model, turnCount);
    void showFollow() {
      if (follows != null) _watchSettings(follows, current);
    }

    Widget readerAction({
      required Key key,
      required MobileCopy copy,
      required String description,
      required VoidCallback? onPressed,
    }) =>
        Tooltip(
          message: description,
          child: TextButton(
            key: key,
            onPressed: onPressed,
            style: TextButton.styleFrom(
              minimumSize: Size(showHeader ? 46 : 44, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.symmetric(horizontal: showHeader ? 11 : 8),
              backgroundColor: colors.selected,
              foregroundColor: colors.accent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            child: Text(copy.of(context), maxLines: 1),
          ),
        );
    Widget expandedSessionMenu(Widget child) => PopupMenuButton<_ReaderAction>(
          tooltip: MobileCopy.sessionActions.of(context),
          popUpAnimationStyle: AnimationStyle.noAnimation,
          position: PopupMenuPosition.under,
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: colors.line),
          ),
          child: child,
          onSelected: (action) {
            switch (action) {
              case _ReaderAction.info:
                showInfo();
              case _ReaderAction.sync:
                monitor.refreshSession(session, retry: true);
              case _ReaderAction.stopWaiting:
                if (stopWaitingId case final requestId?) {
                  unawaited(_finishWaiting(current, requestId));
                }
              case _ReaderAction.devices:
                Navigator.of(context).pop(true);
              case _ReaderAction.gallery:
                _openGallery(context);
              case _ReaderAction.theme:
                _showFailure(
                  context,
                  book.setTheme(moe ? CloverTheme.minimal : CloverTheme.moe),
                  MobileCopy.couldNotSaveTheme.of(context),
                );
              case _ReaderAction.settings:
                _openSettings(context, book);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
                value: _ReaderAction.info,
                child: Text(MobileCopy.sessionInformation.of(context))),
            PopupMenuItem(
                value: _ReaderAction.sync,
                child: Text(MobileCopy.syncNow.of(context))),
            if (stopWaitingId != null)
              PopupMenuItem(
                value: _ReaderAction.stopWaiting,
                child: Text(MobileCopy.stopWaitingMessage.of(context)),
              ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: _ReaderAction.devices,
              child: Text(MobileCopy.devices.of(context)),
            ),
            if (moe)
              PopupMenuItem(
                value: _ReaderAction.gallery,
                child: Text(MobileCopy.gallery.of(context)),
              ),
            PopupMenuItem(
              value: _ReaderAction.theme,
              enabled: !book.loading && !book.loadFailed,
              child: Text(moe
                  ? MobileCopy.switchToMinimal.of(context)
                  : MobileCopy.switchToMoe.of(context)),
            ),
            PopupMenuItem(
              value: _ReaderAction.settings,
              child: Text(MobileCopy.settings.of(context)),
            ),
          ],
        );
    return AppBar(
      toolbarHeight: height,
      backgroundColor: colors.paper,
      foregroundColor: colors.ink,
      actionsPadding: EdgeInsetsDirectional.only(end: inset),
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      leadingWidth: showHeader ? null : inset + 38,
      leading: showHeader
          ? null
          : IconButton(
              tooltip: MobileCopy.back.of(context),
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).pop(false),
            ),
      titleSpacing: showHeader ? inset : 0,
      title: showHeader
          ? _BackLink(
              (moe ? MobileCopy.sessionList : MobileCopy.sessions).of(context),
              () => Navigator.of(context).pop(false))
          : ReaderHeaderAppearance(
              key: const ValueKey('session-reader-compact-title'),
              child: title,
            ),
      bottom: showHeader
          ? PreferredSize(
              preferredSize:
                  Size.fromHeight(scaler.scale(largeTitleSize) * 2.44 + 36),
              child: ReaderHeaderAppearance(
                key: const ValueKey('session-reader-expanded-title'),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding:
                        EdgeInsets.fromLTRB(inset, 5, inset, moe ? 14 : 10),
                    child: InkWell(
                      onTap: showInfo,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(header: true, child: title),
                          const SizedBox(height: 7),
                          expandedSessionMenu(
                            Row(
                              children: [
                                if (moe) ...[
                                  _ToolBrand(tool, size: 20, walletTile: true),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: _meta(
                                      context,
                                      moe
                                          ? [
                                              monitor.deviceName,
                                              tool.name,
                                              current.displayProject,
                                              if (readStatus != null)
                                                readStatus,
                                            ].join(' · ')
                                          : readStatus ??
                                              [monitor.deviceName, details]
                                                  .join(' · '),
                                      maxLines: 2),
                                ),
                                if (stopWaitingId != null)
                                  Icon(Icons.more_horiz,
                                      size: 19, color: colors.muted),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          : readingHistory
              ? PreferredSize(
                  preferredSize: Size.fromHeight(scaler.scale(12) * 1.5 + 17),
                  child: Container(
                    key: const ValueKey('session-reading-context'),
                    margin: EdgeInsets.fromLTRB(inset, 0, inset, 7),
                    padding: const EdgeInsets.only(top: 3, bottom: 6),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: colors.line)),
                    ),
                    width: double.infinity,
                    child: Text(
                      reading == null
                          ? ''
                          : MobileCopy.readingTurn.of(context, [
                              MobileCopy.readingTurnNumber.of(
                                context,
                                [reading.order + 1, turnCount],
                              ),
                              reading.topic,
                            ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cloverCaption.copyWith(
                        color: colors.muted,
                        height: 1.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                )
              : null,
      actions: [
        if (canOpenDirectory)
          readerAction(
            key: const ValueKey('session-reader-directory'),
            copy: MobileCopy.readerDirectory,
            description: MobileCopy.turnIndex.of(context),
            onPressed: _jumping ? null : () => _directory(page, currentId),
          ),
        if (showHeader && canFollow) ...[
          const SizedBox(width: 5),
          readerAction(
            key: const ValueKey('session-reader-follow'),
            copy: follows.forSession(current.address).enabled
                ? MobileCopy.alreadyFollowing
                : MobileCopy.follow,
            description: MobileCopy.followingAndNotifications.of(context),
            onPressed: showFollow,
          ),
        ],
        if (!showHeader) ...[
          const SizedBox(width: 5),
          SessionReaderMenu(
            key: const ValueKey('session-reader-more'),
            onFollow: canFollow ? showFollow : null,
            onInfo: _readable ? showInfo : null,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final follows = SessionFollowsScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        monitor,
        widget.book,
        if (follows != null) follows,
      ]),
      builder: (context, _) {
        if (!_readable || _live.unavailable) {
          _visibleTurns();
          _shownFollowups = const [];
          return Scaffold(
            appBar:
                AppBar(title: Text(MobileCopy.sessionInformation.of(context))),
            body: SafeArea(child: _firstRead(context, _previewInset(context))),
          );
        }
        final current = monitor.sessions
                .where((item) => item.key == session.key)
                .firstOrNull ??
            session;
        final tool = _currentTool(monitor, current);
        final model = current.model;
        final turns = _visibleTurns();
        if (!_readable) _shownFollowups = const [];
        final showingLive = _focused == null && _targetTurn == null;
        if (showingLive &&
            !_readerOverlayOpen &&
            !_away &&
            !_new &&
            _localDirectoryTurn == null) {
          _shownFollowups = monitor.followupTimeline(current, turns);
        }
        final receipts = showingLive
            ? _shownFollowups
            : monitor.followupTimeline(current, turns);
        final byTurn = <String, List<FollowupTimelineMessage>>{};
        for (final receipt in receipts) {
          if (receipt.turnId case final turnId?) {
            (byTurn[turnId] ??= []).add(receipt);
          }
        }
        final local = {
          if (showingLive)
            for (final entry in receipts)
              if (entry.turnId == null) followupTurnId(entry.id): entry,
        };
        final chronological = _turnOrder(turns, local.values);
        final latestReceipt = receipts.lastOrNull;
        final latest = chronological.lastOrNull;
        final hasCurrentReceipt = latestReceipt != null &&
            latestReceipt.state.showsRunning &&
            (latestReceipt.turnId ?? followupTurnId(latestReceipt.id)) ==
                latest?.id;
        final end = _localDirectoryTurn == null || _directoryAnchorId != null
            ? chronological.length
            : chronological
                    .indexWhere((entry) => entry.id == _localDirectoryTurn) +
                1;
        final timeline = chronological.take(end).toList().reversed.toList();
        final turnById = {for (final turn in turns) turn.id: turn};
        final page = _focused ?? _live;
        final readingHistory =
            _away || !showingLive || _localDirectoryTurn != null;
        final lastLiveOrder = showingLive && !_away && !_readerOverlayOpen
            ? latest?.order
            : _turnOrder(
                    _live.turns, monitor.followupTimeline(current, _live.turns))
                .lastOrNull
                ?.order;
        final turnCount =
            math.max(latest?.order ?? -1, lastLiveOrder ?? -1) + 1;
        _readingTurns = {
          for (final row in timeline)
            row.id: (
              id: row.id,
              order: row.order,
              topic: turnById[row.id]?.preview ?? local[row.id]?.text ?? '',
            ),
        };
        _turnAnchors.removeWhere((id, _) => !_readingTurns.containsKey(id));
        _scheduleReadingTurn();
        final canReturn = readingHistory || _new;
        final inset = cloverPageInset(context);
        final followup = _readable
            ? monitor.followupAvailability(current)
            : FollowupAvailability.hidden;
        final hasComposer = followup != FollowupAvailability.hidden;
        final moe = isCloverMoe(context);
        if (moe && turns.isNotEmpty && local.isEmpty) {
          _placeOpening(turns.last.id,
              atStart: turns.length <= 2 && !page.hasEarlier);
        }
        final opening = moe && _showingOpening && !_new;
        final reading = _readingTurns[_alignSelectedTurn] ??
            _readingTurns[_readingTurn?.id] ??
            _readingTurns[timeline.firstOrNull?.id];
        Widget approval() => Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: _CodexInteractionPanel(monitor, current,
                  key: ValueKey('interactions/${current.key}')),
            );
        Widget composer() => Focus(
              canRequestFocus: false,
              onFocusChange: (focused) {
                if (focused) _openingAlignmentAllowed = false;
              },
              child: _FollowupComposer(
                key: _editor,
                monitor: monitor,
                session: current,
                availability: followup,
                inset: inset,
                onSubmitted: _submittedFollowup,
                onOpenHistoryEditor: _preserveHistoryViewport,
                hasCurrentReceipt: hasCurrentReceipt,
                readingHistory: readingHistory && !opening,
                historyGesture: _historyGesture,
                onLatest: !opening && canReturn ? _latest : null,
                hasNewReply: _new,
              ),
            );

        final timelinePadding =
            EdgeInsets.fromLTRB(inset, moe ? 4 : 10, inset, 10);
        final timelineCount = timeline.length + (page.hasEarlier ? 1 : 0);
        Widget timelineItem(BuildContext context, int index) {
          if (index == timeline.length) {
            return Center(
              child: TextButton(
                onPressed: page.loadingEarlier
                    ? null
                    : () {
                        _revealingFollowup = false;
                        setState(() => _holding = true);
                        monitor.earlier(
                          session,
                          view: page,
                        );
                      },
                child: Text(
                  MobileCopy.loadedTurns.of(context, [
                    turns.length,
                    page.loadingEarlier
                        ? MobileCopy.loadingEarlierTurns.of(context)
                        : MobileCopy.loadEarlierTurns.of(context)
                  ]),
                ),
              ),
            );
          }
          final row = timeline[index];
          final open = _expandedTurns[row.id] ?? index == 0;
          final outgoing = local[row.id];
          final anchor = _turnAnchors.putIfAbsent(
            row.id,
            () => row.id == _openingTurnId ? _openingTurn : GlobalKey(),
          );
          return KeyedSubtree(
            key: ValueKey(row.id),
            child: SizedBox(
              key: anchor,
              child: outgoing != null
                  ? _timelineFollowup(
                      outgoing,
                      current,
                      tool,
                      order: row.order,
                      open: open,
                      hasFollowingTurn: index > 0,
                    )
                  : _turn(
                      turnById[row.id]!,
                      open,
                      current,
                      tool,
                      order: row.order,
                      receipts: byTurn[row.id] ?? const [],
                      thumbnailCursor: page.cursor,
                    ),
            ),
          );
        }

        int? timelineIndex(Key key) {
          final index = timeline.indexWhere((row) => ValueKey(row.id) == key);
          return index < 0 ? null : index;
        }

        Widget timelineView() {
          const key = ValueKey('session-reader-timeline');
          final pivot =
              timeline.indexWhere((row) => row.id == _directoryAnchorId);
          if (pivot < 0) {
            return ListView.builder(
              key: key,
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              reverse: true,
              shrinkWrap: _noticeReplyTurn == null,
              padding: timelinePadding
                  .add(EdgeInsets.only(bottom: _noticeBottomPadding)),
              itemCount: timelineCount,
              findChildIndexCallback: timelineIndex,
              itemBuilder: timelineItem,
            );
          }

          // The selected turn is the first child of the center sliver, so it
          // can be positioned from its measured height even in a very long
          // conversation. Earlier and later turns grow away from it.
          const center = ValueKey('selected-turn-and-earlier');
          return CustomScrollView(
            key: key,
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            reverse: true,
            center: center,
            anchor: .85,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(inset, 4, inset, 10),
                sliver: SliverList.builder(
                  itemCount: pivot,
                  itemBuilder: (context, index) =>
                      timelineItem(context, pivot - index - 1),
                  findChildIndexCallback: (key) {
                    final index = timelineIndex(key);
                    return index == null || index >= pivot
                        ? null
                        : pivot - index - 1;
                  },
                ),
              ),
              SliverPadding(
                key: center,
                padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
                sliver: SliverList.builder(
                  itemCount: timelineCount - pivot,
                  itemBuilder: (context, index) =>
                      timelineItem(context, pivot + index),
                  findChildIndexCallback: (key) {
                    final index = timelineIndex(key);
                    return index == null || index < pivot
                        ? null
                        : index - pivot;
                  },
                ),
              ),
            ],
          );
        }

        return Scaffold(
          appBar: _chatBar(current, tool, model, follows,
              compact: readingHistory && !opening ||
                  MediaQuery.viewInsetsOf(context).bottom > 0,
              readingHistory: readingHistory && !opening,
              page: page,
              reading: reading,
              currentId: readingHistory && !opening ? reading?.id : latest?.id,
              turnCount: turnCount,
              readStatus: turns.isEmpty ? null : _readStatus(page)),
          body: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_jumping) const LinearProgressIndicator(),
                if (_targetTurn != null)
                  ListTile(
                    dense: true,
                    title: Text(_focusError?.of(context) ??
                        (_jumping
                            ? MobileCopy.locatingTheRequestedTurn.of(context)
                            : MobileCopy.waitingToReconnectAndLocateTheTurn
                                .of(context))),
                    trailing: TextButton(
                      onPressed: _latest,
                      child: Text(MobileCopy.viewLatest.of(context)),
                    ),
                  ),
                if (moe && monitor.canHandleCodexInteractions(current))
                  approval(),
                Expanded(
                  child: _targetTurn != null
                      ? const SizedBox.shrink()
                      : timeline.isEmpty
                          ? _firstRead(context, inset)
                          : Align(
                              key: _timelineViewport,
                              alignment: Alignment.topCenter,
                              child: _observeTimeline(timelineView()),
                            ),
                ),
                if (!moe && monitor.canHandleCodexInteractions(current))
                  approval(),
                if (hasComposer)
                  composer()
                else if (canReturn && !opening && timeline.isNotEmpty)
                  _ConversationDock(
                    inset: inset,
                    children: [
                      _HistoryActions(onLatest: _latest, hasNewReply: _new),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static final _mobileMessageId = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  String? _mobileClientId(Message message) {
    if (!message.isUser) return null;
    final clientId = message.clientUserMessageId;
    if (clientId != null && _mobileMessageId.hasMatch(clientId))
      return clientId;
    for (final prefix in const ['clover-local-q-', 'clover-remote-q-']) {
      if (message.id.startsWith(prefix)) {
        return message.id.substring(prefix.length);
      }
    }
    return null;
  }

  Widget _timelineFollowup(
    FollowupTimelineMessage outgoing,
    Session current,
    AgentTool tool, {
    required int order,
    required bool open,
    required bool hasFollowingTurn,
  }) {
    final id = 'followup/${outgoing.id}';
    final expanded = _fullMessages.contains(id);
    return _turnFrame(
      id: id,
      order: order,
      time: outgoing.createdAt,
      open: open,
      preview: outgoing.text,
      status:
          FollowupStatusTag(state: outgoing.state, offline: !monitor.online),
      gapAfter: hasFollowingTurn,
      body: [
        MessageCard(
          message: Message.from({
            'id': id,
            'role': 'user',
            'text': outgoing.text,
          }),
          tool: tool,
          session: current,
          monitor: monitor,
          thumbnailCursor: null,
          verbatim: true,
          hasReceipt: true,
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
        _receipt(outgoing, current),
      ],
    );
  }

  Widget _receipt(FollowupTimelineMessage receipt, Session current) {
    final draft = monitor.followupDraft(current);
    final pending = draft.submittedId == receipt.id;
    final showCheck = switch (receipt.state) {
      FollowupMessageState.queued ||
      FollowupMessageState.uncertain ||
      FollowupMessageState.checking ||
      FollowupMessageState.checkingQueue =>
        true,
      _ => false,
    };
    final canRestore = receipt.canRestore &&
        draft.canRestoreText &&
        monitor.canEditFollowupDraft(current);
    return FollowupReceipt(
      key: ValueKey(('followup-receipt', receipt.id)),
      message: receipt,
      showCheck: pending && showCheck,
      onCheck: pending &&
              !draft.sending &&
              !draft.discarding &&
              monitor.canRetryFollowup(current)
          ? () => unawaited(
              monitor.checkFollowupStatus(current, requestId: receipt.id))
          : null,
      onStopWaiting: pending && draft.canDiscard
          ? () => unawaited(_finishWaiting(current, receipt.id))
          : null,
      onRestore: canRestore
          ? () {
              monitor.restoreFollowupText(current, requestId: receipt.id);
              if (!draft.canRestoreText) _editor.currentState?.openEditor();
            }
          : null,
    );
  }

  Future<void> _finishWaiting(Session current, String requestId) async {
    final draft = monitor.followupDraft(current);
    if (draft.submittedId != requestId || !draft.canDiscard) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(MobileCopy.stopWaiting.of(context)),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text((draft.queued
                    ? MobileCopy.stopWaitingSubmittedHelp
                    : MobileCopy.stopWaitingUnconfirmedHelp)
                .of(context)),
            if (draft.submittedText case final submitted?) ...[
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
    if (discard == true && mounted && draft.submittedId == requestId) {
      await monitor.discardPendingFollowup(current);
    }
  }

  Widget _waitingForReply(AgentTool tool, ModelChoice model) {
    final colors = _colors(context);
    final selection = model.reported ? model : null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReaderReplyAuthor(
            tool: tool,
            author: Text(tool.name,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            model: selection?.actualReply ?? selection,
            modelSource: selection?.sourceCopy,
          ),
          const SizedBox(height: 7),
          Semantics(
            liveRegion: true,
            child: Text(
              MobileCopy.waitingForCodexToReply.of(context),
              style: TextStyle(color: colors.muted, fontSize: 16, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _turn(
    Turn turn,
    bool open,
    Session current,
    AgentTool tool, {
    required int order,
    required List<FollowupTimelineMessage> receipts,
    required String? thumbnailCursor,
  }) {
    final model = turn.model;
    final taskStatus = monitor.turnStatus(current, turn,
        visibleEpoch: _focused?.epoch ?? _shownEpoch);
    final running = {
      TaskStatus.running,
      TaskStatus.lastRunning,
    }.contains(taskStatus);
    final seen = <String>{};
    Widget messageCard(Message message) {
      final clientId = _mobileClientId(message);
      if (clientId != null && !seen.add(clientId))
        return const SizedBox.shrink();
      final receipt = clientId == null
          ? null
          : receipts
              .where((entry) => entry.clientUserMessageId == clientId)
              .firstOrNull;
      final bubble = _message(turn, message, tool, thumbnailCursor,
          verbatim: clientId != null, hasReceipt: receipt != null);
      if (turn.id == _noticeReplyTurn && identical(message, turn.finalReply)) {
        final colors = _colors(context);
        return Column(
          key: _noticeReplyAnchor,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      MobileCopy.turnWithPreview.of(
                          context, [(widget.noticeTurnOrder ?? order) + 1, '']),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  Text(MobileCopy.fromCompletionNotice.of(context),
                      style: TextStyle(
                          color: colors.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            Divider(height: 1, color: colors.line),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(MobileCopy.finalReply.of(context),
                  style: TextStyle(color: colors.muted, fontSize: 12)),
            ),
            bubble,
          ],
        );
      }
      if (receipt == null) return bubble;
      final after = turn.messages.skip(turn.messages.indexOf(message) + 1);
      final reply = after
          .takeWhile(
              (next) => !next.isUser || _mobileClientId(next) == clientId)
          .any((next) => !next.isUser && !next.isProgress);
      final waiting = receipt.state.showsRunning &&
          taskStatus == TaskStatus.running &&
          !reply;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bubble,
          _receipt(receipt, current),
          if (waiting) _waitingForReply(tool, model),
        ],
      );
    }

    return _turnFrame(
      id: turn.id,
      order: order,
      time: turn.updatedAt,
      open: open,
      preview: turn.preview,
      modelEvidence: model.reported
          ? '${model.sourceCopy.of(context)} · ${_modelEvidenceName(context, model, toolId: tool.id)}'
          : null,
      status: _TaskStatusTag(
        taskStatus,
        reader: isCloverMoe(context),
        offline: monitor.connection == Connection.offline,
      ),
      body:
          open ? _turnMessages(turn, running, messageCard).toList() : const [],
      note: turn.followupIssue?.label,
    );
  }

  Widget _turnFrame({
    required String id,
    required int order,
    required DateTime? time,
    required bool open,
    required String preview,
    required Widget status,
    required List<Widget> body,
    bool gapAfter = true,
    String? modelEvidence,
    String? note,
  }) {
    final colors = _colors(context);
    final moe = isCloverMoe(context);
    final metadata = Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (time != null) _readerStamp(context, _clock(time)),
        Semantics(liveRegion: true, child: status),
      ],
    );
    final border = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(moe ? (open ? 22 : 18) : 16),
      side: moe ? BorderSide.none : BorderSide(color: colors.line),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: gapAfter ? 10 : 0),
      child: Material(
        shape: border,
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Builder(
              builder: (anchor) => Semantics(
                expanded: open,
                child: InkWell(
                  onTap: () =>
                      _keepAnchor(anchor, () => _expandedTurns[id] = !open),
                  child: Container(
                    key: ValueKey(('turn-header', id)),
                    constraints: BoxConstraints(minHeight: moe ? 44 : 48),
                    padding: EdgeInsets.symmetric(
                        horizontal: moe ? 13 : 12, vertical: moe ? 6 : 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: moe ? 2 : 1,
                          child: moe
                              ? Row(
                                  children: [
                                    Flexible(
                                      flex: 0,
                                      child: Text(
                                        MobileCopy.turnWithPreview
                                            .of(context, [order + 1, '']),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        preview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11, color: colors.muted),
                                      ),
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      MobileCopy.turnWithPreview.of(context, [
                                        order + 1,
                                        open ? '' : ' · $preview'
                                      ]),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    if (modelEvidence != null)
                                      _meta(anchor, modelEvidence, maxLines: 2),
                                  ],
                                ),
                        ),
                        const SizedBox(width: 8),
                        if (moe)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: (MediaQuery.sizeOf(context).width -
                                      2 * cloverPageInset(context)) *
                                  .50,
                            ),
                            child: metadata,
                          )
                        else
                          Expanded(flex: 2, child: metadata),
                        const SizedBox(width: 4),
                        Icon(
                          open ? Icons.expand_less : Icons.expand_more,
                          size: 17,
                          color: colors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (open) ...[
              Divider(height: 1, color: colors.line),
              Padding(
                padding: moe
                    ? const EdgeInsets.fromLTRB(15, 14, 15, 12)
                    : const EdgeInsets.fromLTRB(12, 12, 12, 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: body,
                ),
              ),
            ],
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(
                  left: 12,
                  right: 12,
                  bottom: 10,
                ),
                child: _meta(context, note, maxLines: 3),
              ),
          ],
        ),
      ),
    );
  }

  Iterable<Widget> _turnMessages(
      Turn turn, bool running, Widget Function(Message) messageCard) sync* {
    final messages = turn.messages;
    final moe = isCloverMoe(context);
    final deferProgressControl = moe &&
        messages
                .where((message) => !message.isProgress && !message.isUser)
                .length ==
            1 &&
        messages.where((message) => message.isUser).length <= 1;
    final deferred = <Widget>[];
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
      final control = Builder(
        key: ValueKey(group),
        builder: (anchor) => Padding(
          padding: EdgeInsetsDirectional.only(
            start: moe ? 0 : _messageAvatarSize + _messageAvatarGap,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: moe
                  ? TextButton.styleFrom(
                      foregroundColor: _colors(context).muted,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 44),
                      textStyle:
                          Theme.of(context).textTheme.labelLarge?.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                              ),
                    )
                  : null,
              onPressed: () => _keepAnchor(anchor, () {
                if (expanded) {
                  _expandedProgress.remove(group);
                } else {
                  _expandedProgress.add(group);
                }
              }),
              icon: Icon(
                expanded ? Icons.expand_less : Icons.expand_more,
                size: moe ? 17 : null,
              ),
              label: Text(moe
                  ? MobileCopy.progressRecords.of(context, [count])
                  : expanded
                      ? MobileCopy.hideProgressUpdates.of(context)
                      : MobileCopy.showProgressUpdates.of(context, [count])),
            ),
          ),
        ),
      );
      final notes = [
        Semantics(expanded: expanded, child: control),
        if (expanded)
          for (var position = start; position < index; position++)
            messageCard(messages[position])
        else if (!moe && running && index == messages.length)
          messageCard(messages[index - 1]),
      ];
      if (deferProgressControl) {
        deferred.addAll(notes);
      } else {
        yield* notes;
      }
    }
    yield* deferred;
  }

  Widget _message(
    Turn turn,
    Message message,
    AgentTool tool,
    String? thumbnailCursor, {
    bool verbatim = false,
    bool hasReceipt = false,
  }) {
    final id = '${turn.id}/${message.id}';
    final expanded = _fullMessages.contains(id);
    return MessageCard(
      key: ValueKey(id),
      message: message,
      tool: tool,
      session: session,
      monitor: monitor,
      thumbnailCursor: thumbnailCursor,
      verbatim: verbatim,
      hasReceipt: hasReceipt,
      selectedModel: turn.model.reported ? turn.model : null,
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

class _ReaderReplyAuthor extends StatelessWidget {
  const _ReaderReplyAuthor({
    required this.tool,
    required this.author,
    required this.model,
    required this.modelSource,
  });

  final AgentTool tool;
  final Widget author;
  final ModelChoice? model;
  final MobileCopy? modelSource;

  @override
  Widget build(BuildContext context) {
    final selection = model;
    final modelName = selection == null
        ? null
        : _toolSessionModelName(selection, toolId: tool.id);
    return Row(
      children: [
        CloverModelAvatar(
          family:
              selection == null ? null : _artFamily(selection, toolId: tool.id),
          size: 30,
        ),
        const SizedBox(width: 8),
        Flexible(child: author),
        const Spacer(),
        if (modelSource case final source? when modelName != null)
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Tooltip(
                message: '${source.of(context)} · $modelName',
                child: _meta(context, modelName, maxLines: 2),
              ),
            ),
          ),
      ],
    );
  }
}

class MessageCard extends StatelessWidget {
  const MessageCard({
    super.key,
    required this.message,
    required this.tool,
    required this.session,
    required this.monitor,
    required this.thumbnailCursor,
    required this.expanded,
    required this.onExpand,
    required this.onImage,
    this.verbatim = false,
    this.hasReceipt = false,
    this.selectedModel,
  });
  final Message message;
  final bool verbatim;
  final bool hasReceipt;
  final ModelChoice? selectedModel;
  final AgentTool tool;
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
        SnackBar(
            content: Text(MobileCopy.copied.of(context)),
            duration: Duration(seconds: 1)),
      );
  }

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    final user = message.isUser;
    final moe = isCloverMoe(context);
    final replyModel = message.replyModel;
    final cloverOnly = !message.isProgress &&
        tool.id == 'codex' &&
        message.id.startsWith(user ? 'clover-local-q-' : 'clover-local-a-');
    final label = user
        ? (cloverOnly
            ? MobileCopy.youClovertapOnly.of(context)
            : MobileCopy.you.of(context))
        : message.isProgress
            ? MobileCopy.toolProgress.of(context, [tool.name])
            : cloverOnly
                ? MobileCopy.toolCloverOnly.of(context, [tool.name])
                : tool.name;
    final roleText = Text(
      label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: cloverOnly
            ? sk.accent
            : moe && user
                ? sk.muted
                : sk.ink,
        fontSize: moe && !user ? 14 : 12,
        fontWeight: moe && user ? FontWeight.w500 : FontWeight.w700,
        decoration: cloverOnly ? TextDecoration.underline : null,
      ),
    );
    final authorLabel = cloverOnly
        ? Tooltip(
            triggerMode: TooltipTriggerMode.tap,
            message: MobileCopy.cloverOnlyConversationHelp.of(context),
            child: roleText,
          )
        : roleText;
    final role = Flexible(child: authorLabel);
    final copy = message.text.isEmpty
        ? null
        : IconButton(
            tooltip: MobileCopy.copyFullText.of(context),
            onPressed: () => _copy(context, message.text),
            constraints: const BoxConstraints.tightFor(width: 36, height: 32),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.content_copy_rounded, color: sk.muted, size: 16),
          );
    if (moe) {
      Widget copyMenu(Widget child) {
        if (copy == null) return child;
        void copyText() => unawaited(_copy(context, message.text));
        return Semantics(
          customSemanticsActions: {
            CustomSemanticsAction(label: MobileCopy.copyFullText.of(context)):
                copyText,
          },
          child: GestureDetector(
            key: const ValueKey('message-copy-label'),
            onLongPress: copyText,
            behavior: HitTestBehavior.opaque,
            child: child,
          ),
        );
      }

      if (message.isProgress) {
        final style = TextStyle(color: sk.muted, fontSize: 13, height: 1.55);
        return Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: copyMenu(Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 18,
                child: ExcludeSemantics(
                  child: Text('•', textAlign: TextAlign.center, style: style),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _contentParts(context, style),
                ),
              ),
            ],
          )),
        );
      }
      if (user) {
        return Padding(
          padding: EdgeInsets.only(bottom: hasReceipt ? 0 : 20),
          child: LayoutBuilder(
            builder: (context, limits) => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: limits.maxWidth * .92),
                child: _bubble(context, true, sk, label: copyMenu(authorLabel)),
              ),
            ),
          ),
        );
      }
      final selection = message.model.isSelection && message.model.reported
          ? message.model
          : selectedModel;
      final turnReply = selection?.actualReply;
      final model = replyModel ?? turnReply ?? selection;
      final modelSource = replyModel?.sourceCopy ??
          (turnReply != null
              ? MobileCopy.turnModel
              : selection?.origin == ModelOrigin.reply
                  ? MobileCopy.turnSelectedModel
                  : selection?.sourceCopy);
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            copyMenu(_ReaderReplyAuthor(
              tool: tool,
              author: authorLabel,
              model: model,
              modelSource: modelSource,
            )),
            _bubble(context, false, sk),
          ],
        ),
      );
    }
    final avatar = user
        ? const CloverUserAvatar(size: _messageAvatarSize)
        : Container(
            width: _messageAvatarSize,
            height: _messageAvatarSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: sk.surface,
              border: Border.all(color: sk.line),
            ),
            child: Icon(Icons.terminal_rounded, color: sk.muted, size: 16),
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
            if (replyModel != null)
              _meta(
                context,
                '${MobileCopy.actualReplyModel.of(context)} · ${_toolSessionModelName(replyModel, toolId: tool.id)}',
                maxLines: 2,
              ),
            _bubble(context, user, sk),
          ],
        ),
      ),
    );
    const gap = SizedBox(width: _messageAvatarGap);
    return Padding(
      padding: EdgeInsets.only(
        left: user ? 12 : 0,
        bottom: hasReceipt ? 0 : 10,
      ),
      child: Row(
        mainAxisAlignment:
            user ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: user ? [content, gap, avatar] : [avatar, gap, content],
      ),
    );
  }

  Widget _bubble(BuildContext context, bool user, CloverPalette sk,
      {Widget? label}) {
    final expressive = isCloverMoe(context) && !message.isProgress;
    final textCount = math.max(
        1, message.parts.where((part) => part.text?.isNotEmpty == true).length);
    final maxLines =
        ((expressive ? (user ? 8 : 20) : (user || message.isProgress ? 4 : 8)) /
                textCount)
            .ceil();
    final foldAfterLines =
        expressive && !user ? (32 / textCount).ceil() : maxLines;
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
          color: sk.ink,
          fontSize: expressive ? 16 : 14,
          height: expressive ? 1.7 : 1.5,
        );
    final rounded = Radius.circular(expressive ? 20 : 13);
    final corner = Radius.circular(expressive ? 6 : 4);
    return Container(
      padding: user || message.isProgress
          ? EdgeInsets.symmetric(
              horizontal: expressive ? 12 : 10, vertical: expressive ? 10 : 9)
          : EdgeInsets.only(top: expressive ? 8 : 4),
      decoration: BoxDecoration(
        color: user || message.isProgress ? sk.tint : null,
        borderRadius: BorderRadius.only(
          topLeft: user ? rounded : corner,
          topRight: user ? corner : rounded,
          bottomLeft: rounded,
          bottomRight: rounded,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, limits) {
          final folded = message.parts.where((part) {
            final text = part.text;
            return text != null &&
                (text.length > 1500 ||
                    _exceeds(
                      context,
                      verbatim || user ? text : _markdownPreview(context, part),
                      style,
                      foldAfterLines,
                      limits.maxWidth,
                    ));
          }).toSet();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (label != null) label,
              ..._contentParts(context, style,
                  maxLines: maxLines, folded: folded),
              if (folded.isNotEmpty)
                Builder(
                  builder: (anchor) => TextButton(
                    onPressed: () => onExpand(anchor),
                    child: Text(expanded
                        ? MobileCopy.collapseOriginal.of(context)
                        : MobileCopy.expandOriginal.of(context)),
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
    TextStyle style, {
    int? maxLines,
    Set<MessagePart> folded = const {},
  }) {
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
      final collapsed = maxLines != null && !expanded && folded.contains(part);
      final plain = verbatim || message.isUser;
      final Widget content;
      if (collapsed && (plain || message.isProgress)) {
        content = Text(
          plain ? text : _markdownPreview(context, part),
          style: style,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        );
      } else if (plain) {
        content = SelectableText(text, style: style);
      } else {
        final reply = ConversationReply(
          source: text,
          style: style,
          onLink: (href) => unawaited(_copy(context, href)),
        );
        content = collapsed
            ? ClipRect(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.textScalerOf(context)
                            .scale(style.fontSize!) *
                        style.height! *
                        maxLines,
                  ),
                  child: OverflowBox(
                    alignment: AlignmentDirectional.topStart,
                    maxHeight: double.infinity,
                    fit: OverflowBoxFit.deferToChild,
                    child: reply,
                  ),
                ),
              )
            : reply;
      }
      children.add(content);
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

  static final _previews = Expando<Map<String, String>>();

  String _markdownPreview(BuildContext context, MessagePart part) {
    final fallback = MobileCopy.originalImageUnavailable.of(context);
    final previews = _previews[part] ??= {};
    return previews.putIfAbsent(fallback, () {
      final preview =
          conversationMarkdownText(part.text!, emptyImage: fallback);
      return preview.length > 1500
          ? '${String.fromCharCodes(preview.runes.take(900))}…'
          : preview;
    });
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
                  child: Text(MobileCopy.originalImageUnavailable.of(context),
                      style: TextStyle(color: sk.muted)),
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
                semanticLabel:
                    MobileCopy.imageThumbnailTapToViewOriginal.of(context),
                errorBuilder: (context, error, stack) => Center(
                    child:
                        Text(MobileCopy.originalImageUnavailable.of(context))),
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
          title: Text(MobileCopy.imagePosition
              .of(context, [_index + 1, widget.parts.length])),
          actions: [
            IconButton(
              tooltip: MobileCopy.previousImage.of(context),
              onPressed:
                  _index == 0 ? null : () => _pages.jumpToPage(_index - 1),
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: MobileCopy.nextImage.of(context),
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
                    return Center(
                      child: Text(
                          MobileCopy.originalImageUnavailable.of(context),
                          style: TextStyle(color: Colors.white)),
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
                        errorBuilder: (context, error, stack) => Text(
                          MobileCopy.originalImageUnavailable.of(context),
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
