import 'dart:async';

import 'package:flutter/material.dart';

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';
import '../../monitor.dart';
import 'reader_panels.dart';
import 'reader_turn_order.dart';
import 'session_search.dart';

class TurnDirectory extends StatefulWidget {
  const TurnDirectory({
    super.key,
    required this.monitor,
    required this.session,
    required this.currentId,
    required this.history,
  });

  final Monitor monitor;
  final Session session;
  final String? currentId;
  final History history;

  @override
  State<TurnDirectory> createState() => _TurnDirectoryState();
}

class _TurnDirectoryState extends State<TurnDirectory> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _headings = <String, TurnHeading>{};
  final _turns = <String, Turn>{};
  final _messageKeys = Expando<String>();
  late final List<FollowupTimelineMessage> _outgoing;
  late History _oldest;
  int? _nextHeading;
  bool _loadingHeadings = false, _headingError = false, _hasHeadings = false;
  bool _searching = false, _searchError = false, _positionCurrent = true;
  bool _userScrolled = false;
  Timer? _debounce;
  String _query = '';

  Monitor get _monitor => widget.monitor;
  bool get _allowed =>
      _monitor.canViewShared &&
      _monitor.shares(widget.session.tool.id, widget.session.projectId) &&
      _monitor.sessionTool(widget.session).supportsHistory;

  @override
  void initState() {
    super.initState();
    _oldest = _monitor.history(widget.session);
    for (final turn in [...widget.history.turns, ..._oldest.turns]) {
      _turns[turn.id] = turn;
    }
    final turns = _turns.values.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    _outgoing = _monitor
        .followupTimeline(widget.session, turns)
        .where((message) => message.turnId == null)
        .toList();
    if (_monitor.online && _allowed) unawaited(_fetchHeadings());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _fetchHeadings({int? through}) async {
    if (_loadingHeadings || !_monitor.online || !_allowed) return;
    final queryAtStart = _query;
    setState(() {
      _headingError = false;
      _loadingHeadings = true;
    });
    try {
      // Headings arrive newest first. If the current round came from a focused
      // history window, fill the gap above it before centering the list again.
      do {
        final before = _nextHeading;
        final response = await _monitor.directory(widget.session, before);
        if (!mounted || !_allowed) return;
        final headings = (response['turns'] as List)
            .map((item) => TurnHeading.from(item as Json));
        for (final heading in headings) {
          _headings[heading.id] = heading;
        }
        _hasHeadings = true;
        final next = response['next'] as int?;
        _nextHeading = before == next ? null : next;
        final currentOrder = _turns[widget.currentId]?.order;
        final wanted = through ?? currentOrder;
        if (wanted == null ||
            headings.any((heading) => heading.order <= wanted)) {
          break;
        }
      } while (_nextHeading != null && (through != null || !_userScrolled));
    } catch (_) {
      if (mounted) _headingError = true;
    } finally {
      if (mounted) {
        setState(() {
          _loadingHeadings = false;
          _positionCurrent = !_userScrolled;
        });
        if (!_headingError &&
            _number != null &&
            (through == null || queryAtStart != _query)) {
          _continueSearch();
        }
      }
    }
  }

  Future<void> _searchBodies() async {
    if (_searching || !_monitor.online || !_allowed || !_oldest.hasEarlier) {
      return;
    }
    setState(() {
      _searching = true;
      _searchError = false;
    });
    try {
      while (_query.isNotEmpty &&
          _number == null &&
          _oldest.hasEarlier &&
          _monitor.online &&
          _allowed) {
        final first = _oldest.turns.firstOrNull;
        if (first == null) break;
        final page = await _monitor.directoryHistoryBefore(
          widget.session,
          first.id,
        );
        if (!mounted || !_allowed) return;
        final turns = page.turns;
        if (page.epoch != _oldest.epoch ||
            turns.isEmpty ||
            turns.first.order >= first.order) {
          break;
        }
        setState(() {
          _oldest = page;
          for (final turn in turns) {
            _turns.putIfAbsent(turn.id, () => turn);
          }
        });
      }
    } catch (_) {
      if (mounted) _searchError = true;
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  static final _roundPattern = RegExp(r'^(?:第|turn|#)?(\d+)(?:輪|轮|ターン)?$');
  int? get _number =>
      int.tryParse(_roundPattern.firstMatch(_query)?.group(1) ?? '');

  void _changeQuery(String text) {
    _debounce?.cancel();
    setState(() {
      _query = sessionSearchKey(text);
      _positionCurrent = _query.isEmpty;
      _userScrolled = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_query.isNotEmpty) {
      _debounce = Timer(const Duration(milliseconds: 220), _continueSearch);
    }
  }

  void _continueSearch() {
    if (_number case final number?) {
      if ((!_hasHeadings || _nextHeading != null) &&
          !_entries().any((entry) => entry.order + 1 == number)) {
        unawaited(_fetchHeadings(through: number - 1 - _outgoing.length));
      }
    } else if (_query.isNotEmpty) {
      unawaited(_searchBodies());
    }
  }

  List<TurnHeading> _entries() {
    final headings = {
      ..._headings,
      for (final turn in _turns.values)
        turn.id: TurnHeading.from({
          'id': turn.id,
          'order': turn.order,
          'first': turn.preview,
        }),
    };
    final ordered = headings.values.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final local = {
      for (final message in _outgoing) followupTurnId(message.id): message.text,
    };
    return [
      for (final row in readerTurnOrder([
        for (final heading in ordered)
          (
            id: heading.id,
            order: heading.order,
            time: _turns[heading.id]?.updatedAt
          ),
      ], _outgoing)
          .reversed)
        TurnHeading.from({
          'id': row.id,
          'order': row.order,
          'first': headings[row.id]?.label ?? local[row.id],
        }),
    ];
  }

  bool _matches(TurnHeading entry) {
    if (_query.isEmpty) return true;
    if (_number case final number?) return entry.order + 1 == number;
    if (sessionSearchKey(entry.label).contains(_query)) return true;
    final turn = _turns[entry.id];
    if (turn == null) return false;
    final text = _messageKeys[turn] ??= sessionSearchKey(
      turn.messages.map((message) => message.text).join('\n'),
    );
    return text.contains(_query);
  }

  void _select(TurnHeading entry) => Navigator.pop(context, entry);

  void _centerCurrent(
      List<TurnHeading> rows, double height, double Function(int) rowHeight) {
    if (!_positionCurrent || _query.isNotEmpty || height <= 0) return;
    final current = rows.indexWhere((row) => row.id == widget.currentId);
    if (current < 0) return;
    _positionCurrent = false;
    var first = current;
    var above = 0.0;
    final roomAbove = (height - rowHeight(current)) / 2;
    while (first > 0 && above + rowHeight(first - 1) <= roomAbove) {
      above += rowHeight(--first);
    }
    var offset = 0.0;
    for (var index = 0; index < first; index++) {
      offset += rowHeight(index);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scroll.hasClients ||
          _userScrolled ||
          _query.isNotEmpty) {
        return;
      }
      final max = _scroll.position.maxScrollExtent;
      while (first > 0 && offset > max) {
        offset -= rowHeight(--first);
      }
      _scroll.jumpTo(offset.clamp(0, max));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final inset = cloverPageInset(context);
    return Scaffold(
      backgroundColor: colors.paper,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
          child: ListenableBuilder(
            listenable: _monitor,
            builder: (context, _) {
              final all = _allowed ? _entries() : const <TurnHeading>[];
              final rows = _query.isEmpty
                  ? all
                  : all.where(_matches).toList(growable: false);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Transform.translate(
                      offset: const Offset(-8, 0),
                      child: const ReaderPanelHeader(
                        title: MobileCopy.sessionDirectory,
                        back: true,
                      ),
                    ),
                  ),
                  if (!_allowed)
                    Text(MobileCopy.sessionAccessLost.of(context))
                  else ...[
                    SessionSearchField(
                      key: const ValueKey('session-directory-search'),
                      controller: _search,
                      hint: MobileCopy.searchTurns,
                      onChanged: _changeQuery,
                      onSubmitted: (_) {
                        if (rows.isNotEmpty) _select(rows.first);
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 12, 2, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _query.isEmpty
                                    ? MobileCopy.totalTurns.of(context,
                                        [(all.firstOrNull?.order ?? -1) + 1])
                                    : MobileCopy.matchingTurns
                                        .of(context, [rows.length]),
                                style:
                                    cloverCaption.copyWith(color: colors.muted),
                              ),
                            ),
                          ),
                          Text(MobileCopy.newestFirst.of(context),
                              style:
                                  cloverCaption.copyWith(color: colors.muted)),
                        ],
                      ),
                    ),
                    Expanded(child: _results(context, rows)),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _results(BuildContext context, List<TurnHeading> rows) {
    final colors = cloverPaletteOf(context);
    final style = TextStyle(
      color: colors.ink,
      fontSize: 15,
      height: 1.45,
      fontWeight: FontWeight.w600,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final numberWidth = scaler.scale(12) * 4.6;
    final markerWidth = scaler.scale(12) * 2.5;
    final headingPage = _query.isEmpty &&
        (_headingError || !_hasHeadings || _nextHeading != null);
    final busy = _loadingHeadings || (_query.isNotEmpty && _searching);
    final retry =
        _query.isEmpty ? _headingError : _headingError || _searchError;
    final footer = busy
        ? const Padding(
            padding: EdgeInsets.all(14),
            child: Center(child: CircularProgressIndicator()),
          )
        : _monitor.online && (headingPage || retry)
            ? Center(
                child: TextButton(
                  onPressed: _query.isEmpty ? _fetchHeadings : _continueSearch,
                  child: Text((retry
                          ? MobileCopy.couldNotLoadRetry
                          : MobileCopy.loadEarlierEntries)
                      .of(context)),
                ),
              )
            : rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    child: Text(
                      (_query.isEmpty
                              ? MobileCopy.noTurnsYet
                              : MobileCopy.noMatchingTurns)
                          .of(context),
                      textAlign: TextAlign.center,
                      style: cloverBody.copyWith(color: colors.muted),
                    ),
                  )
                : null;
    return LayoutBuilder(builder: (context, constraints) {
      final direction = Directionality.of(context);
      final heights = <int, double>{};
      double rowHeight(int index) => heights.putIfAbsent(index, () {
            final painter = TextPainter(
              text: TextSpan(text: rows[index].label, style: style),
              textDirection: direction,
              textScaler: scaler,
            )..layout(
                maxWidth:
                    (constraints.maxWidth - 36 - numberWidth - markerWidth)
                        .clamp(1, double.infinity),
              );
            final height = (painter.height.ceilToDouble() + 17)
                .clamp(48.0, double.infinity);
            painter.dispose();
            return height;
          });
      _centerCurrent(rows, constraints.maxHeight, rowHeight);
      return NotificationListener<ScrollStartNotification>(
        onNotification: (notification) {
          if (notification.dragDetails != null) _userScrolled = true;
          return false;
        },
        child: CustomScrollView(
          key: const ValueKey('session-directory-results'),
          controller: _scroll,
          slivers: [
            SliverVariedExtentList.builder(
              itemCount: rows.length,
              itemExtentBuilder: (index, _) => rowHeight(index),
              itemBuilder: (context, index) {
                final entry = rows[index];
                final current = entry.id == widget.currentId;
                return Semantics(
                  key: ValueKey(('turn-directory', entry.id)),
                  selected: current,
                  child: Material(
                    color: current ? colors.surface : colors.paper,
                    borderRadius: current ? BorderRadius.circular(10) : null,
                    child: InkWell(
                      onTap: () => _select(entry),
                      borderRadius: current ? BorderRadius.circular(10) : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: current
                            ? null
                            : BoxDecoration(
                                border: Border(
                                    bottom: BorderSide(color: colors.line)),
                              ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: numberWidth,
                              child: Text(
                                MobileCopy.turnWithPreview
                                    .of(context, [entry.order + 1, '']),
                                style:
                                    cloverCaption.copyWith(color: colors.muted),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(entry.label,
                                  style: current
                                      ? style.copyWith(color: colors.accent)
                                      : style),
                            ),
                            const SizedBox(width: 9),
                            SizedBox(
                              width: markerWidth,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: current
                                    ? Text(
                                        MobileCopy.currentlyReading.of(context),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: cloverCaption.copyWith(
                                          color: colors.accent,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    : Icon(Icons.chevron_right,
                                        size: 15, color: colors.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (footer != null) SliverToBoxAdapter(child: footer),
            const SliverToBoxAdapter(child: SizedBox(height: 10)),
          ],
        ),
      );
    });
  }
}
