part of 'main.dart';

class _ToolBrand extends StatelessWidget {
  const _ToolBrand(this.tool, {this.size = 24, this.walletTile = false});

  final AgentTool tool;
  final double size;
  final bool walletTile;

  @override
  Widget build(BuildContext context) {
    final brand = cloverToolBrand(tool.id, displayName: tool.name);
    final terminal = Icon(
      Icons.terminal_rounded,
      key: brand == null ? null : ValueKey('tool-brand-$brand'),
      size: 22,
      color: _colors(context).muted,
    );
    Widget mark = !cloverBundledToolMarks.contains(brand)
        ? terminal
        : Image.asset(
            'assets/tools/$brand.png',
            key: ValueKey('tool-brand-$brand'),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stack) => terminal,
          );
    if (brand == 'codex' || walletTile && brand != null) {
      mark = DecoratedBox(
        decoration: BoxDecoration(
          color: walletTile
              ? (brand == 'codex' ? const Color(0xff282b32) : Colors.white)
              : _colors(context).selected,
          borderRadius: BorderRadius.circular(walletTile ? 6 : 5),
        ),
        child: Padding(padding: const EdgeInsets.all(3), child: mark),
      );
    }
    return Semantics(
      image: true,
      label: switch (brand) {
        'qoder' => 'Qoder',
        'antigravity' => 'Google Antigravity IDE',
        _ => tool.name,
      },
      child: ExcludeSemantics(
          child: SizedBox.square(dimension: size, child: mark)),
    );
  }
}

class _ToolWallet extends StatefulWidget {
  const _ToolWallet({
    required this.monitor,
    required this.tools,
    required this.sessions,
    required this.portraitMotion,
    required this.moe,
    required this.stacked,
    required this.onOpen,
  });

  final Monitor monitor;
  final List<AgentTool> tools;
  final List<Session> sessions;
  final ({int seconds, bool onTap}) portraitMotion;
  final bool moe, stacked;
  final ValueChanged<AgentTool> onOpen;

  @override
  State<_ToolWallet> createState() => _ToolWalletState();
}

class _ToolWalletState extends State<_ToolWallet> with WidgetsBindingObserver {
  static const _layerOffset = 34.0;
  static const _gap = 14.0;
  static const _moveCurve = Cubic(.2, .85, .28, 1.055);
  final _portraitPulse = ValueNotifier<String?>(null);
  final _portraitBounds = <String, GlobalKey>{};
  Timer? _portraitTimer;
  String? _lastPortrait;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedulePortrait();
  }

  @override
  void didUpdateWidget(covariant _ToolWallet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final toolIds = widget.tools.map((tool) => tool.id).toSet();
    _portraitBounds.removeWhere((id, _) => !toolIds.contains(id));
    if (oldWidget.portraitMotion.seconds != widget.portraitMotion.seconds ||
        oldWidget.moe != widget.moe) {
      _schedulePortrait();
    }
  }

  void _schedulePortrait() {
    _portraitTimer?.cancel();
    final seconds = widget.portraitMotion.seconds;
    if (!widget.moe ||
        seconds == 0 ||
        !_foreground ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.of(context) ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      return;
    }
    _portraitTimer = Timer.periodic(
        Duration(seconds: seconds), (_) => _playVisiblePortrait());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePortrait();
  }

  void _playVisiblePortrait() {
    final tools = widget.tools;
    final last = tools.indexWhere((tool) => tool.id == _lastPortrait);
    final count = widget.stacked ? math.min(1, tools.length) : tools.length;
    for (var offset = 0; offset < count; offset++) {
      final index = widget.stacked ? 0 : (last + 1 + offset) % tools.length;
      final tool = tools[index];
      final box = _portraitBounds[tool.id]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final viewport = RenderAbstractViewport.maybeOf(box);
      final face = box.localToGlobal(Offset(box.size.width * .53, 74),
          ancestor: viewport);
      if (viewport != null && !viewport.paintBounds.contains(face)) continue;
      _lastPortrait = tool.id;
      _portraitPulse.value = tool.id;
      _portraitPulse.value = null;
      return;
    }
  }

  @override
  void dispose() {
    _portraitTimer?.cancel();
    _portraitPulse.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _ToolWallet(
      :monitor,
      :tools,
      :sessions,
      :portraitMotion,
      :moe,
      :stacked,
      :onOpen,
    ) = widget;
    final duration = !moe || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    final reports = monitor.cardModels(sessions);
    final counts = <String, int>{};
    for (final session in sessions) {
      if (!monitor.shares(session.tool.id, session.projectId)) continue;
      counts.update(session.tool.id, (count) => count + 1, ifAbsent: () => 1);
    }
    return Semantics(
      container: true,
      label: MobileCopy.toolCardsLabel.of(context),
      child: AnimatedContainer(
        duration: duration,
        // Keep the scroll extent monotonic while the cards overshoot.
        curve: const Cubic(.2, .85, .28, 1),
        height: _WalletCard.height +
            (tools.length - 1) *
                (stacked ? _layerOffset : _WalletCard.height + _gap),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (index, tool) in tools.indexed.toList().reversed)
              AnimatedPositioned(
                key: ValueKey(tool.id),
                duration: duration,
                curve: _moveCurve,
                top: stacked
                    ? (tools.length - 1 - index) * _layerOffset
                    : index * (_WalletCard.height + _gap),
                left: 0,
                right: 0,
                height: _WalletCard.height,
                child: _WalletCard(
                  key: ValueKey('wallet-card-${tool.id}'),
                  monitor: monitor,
                  tool: tool,
                  report: reports[tool.id],
                  sessionCount: counts[tool.id] ?? 0,
                  portraitMotion: portraitMotion,
                  portraitPulse: _portraitPulse,
                  portraitBounds:
                      _portraitBounds.putIfAbsent(tool.id, GlobalKey.new),
                  moe: moe,
                  stacked: stacked,
                  onOpen: stacked && index > 0 ? null : () => onOpen(tool),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({
    super.key,
    required this.monitor,
    required this.tool,
    required this.report,
    required this.sessionCount,
    required this.portraitMotion,
    required this.portraitPulse,
    required this.portraitBounds,
    required this.moe,
    required this.stacked,
    required this.onOpen,
  });

  static const height = 187.0;
  static const _headerHeight = 48.0;

  final Monitor monitor;
  final AgentTool tool;
  final ToolCardModel? report;
  final int sessionCount;
  final ({int seconds, bool onTap}) portraitMotion;
  final ValueListenable<String?> portraitPulse;
  final GlobalKey portraitBounds;
  final bool moe, stacked;
  final VoidCallback? onOpen;

  MobileCopy? get _headerStatus {
    if (monitor.connection == Connection.offline)
      return MobileCopy.offlineCache;
    if (monitor.liveDeviceMetadata) {
      switch (tool.status) {
        case ToolSourceStatus.indexing:
          return MobileCopy.indexing;
        case ToolSourceStatus.unavailable:
          return MobileCopy.sourceUnavailable;
        case ToolSourceStatus.empty:
          return MobileCopy.noSharedSessionsYet;
        case ToolSourceStatus.unknown:
        case ToolSourceStatus.ready:
          break;
      }
    }
    if (monitor.online && monitor.sessionListCurrent) {
      return sessionCount == 0 ? MobileCopy.noSharedSessionsYet : null;
    }
    return switch (monitor.connection) {
      Connection.checkingSource => MobileCopy.indexing,
      Connection.sourceUnavailable => MobileCopy.sourceUnavailable,
      _ => sessionCount > 0 || !monitor.liveDeviceMetadata
          ? MobileCopy.cached
          : MobileCopy.checking,
    };
  }

  @override
  Widget build(BuildContext context) {
    final model = _modelFromCard(report);
    final family = _toolModelVisualFamily(model, toolId: tool.id);
    final brand = cloverToolBrand(tool.id, displayName: tool.name) ?? tool.id;
    final character =
        family ?? (!model.reported && brand == 'opencode' ? 'opencode' : '');
    final palette = _DevicePalette.forModel(family, _ToolModelEffect.of(model));
    final colors = _colors(context);
    final bodyActive = onOpen != null;
    final follows = !moe && bodyActive ? SessionFollowsScope.of(context) : null;
    final canWatch =
        follows != null && (tool.supportsActivity || tool.supportsCompletion);
    final awaitingModel = report == null && monitor.modelEvidencePending;
    final source = _cardModelSource(context, report,
        cached: !monitor.cardModelCurrent(report), forWallet: true);
    final name = model.reported
        ? _toolSessionModelName(model, toolId: tool.id)
        : (awaitingModel
                ? MobileCopy.statusUnconfirmed
                : MobileCopy.modelNotReported)
            .of(context);
    final reply = model.isSelection ? model.actualReply : null;
    final detail = reply != null && reply.id != model.id
        ? '${MobileCopy.actualReplyModel.of(context)} · ${_toolSessionModelName(reply, toolId: tool.id)}'
        : _unknownAutoReply(context, model,
            label: MobileCopy.walletReplyModelNotReported);
    final headerStatus = _headerStatus;
    final countLabel = MobileCopy.sessionCount.of(context, [sessionCount]);
    final statusLabel = headerStatus?.of(context) ?? countLabel;
    final openLabel = headerStatus != null && sessionCount > 0
        ? MobileCopy.viewSessionsCount.of(context, [sessionCount])
        : MobileCopy.viewSessions.of(context);
    final openToolLabel = MobileCopy.viewToolSessions.of(context, [tool.name]);
    final countKnown = headerStatus == null ||
        sessionCount > 0 ||
        headerStatus == MobileCopy.noSharedSessionsYet;
    final openSemantics =
        countKnown ? '$openToolLabel · $countLabel' : openToolLabel;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = !moe
        ? colors.surface
        : switch (brand) {
            'codex' => Color(dark ? 0xff554a62 : 0xffe9e0f1),
            'claude-code' || 'claude' => Color(dark ? 0xff5e4c3e : 0xfff3dfd1),
            'opencode' => Color(dark ? 0xff515d70 : 0xffd9e1f1),
            _ =>
              Color.lerp(colors.surface, Color(palette.end), dark ? .28 : .65)!,
          };
    final ink = !moe ? colors.ink : Color(dark ? 0xfffbf8fa : 0xff302b34);
    final rim = moe ? Color.lerp(tint, ink, .14)! : colors.line;
    final secondary = moe ? Color.lerp(ink, tint, .17)! : colors.muted;
    final statusInk = headerStatus == MobileCopy.sourceUnavailable
        ? _errorColors(context).ink
        : moe &&
                headerStatus != null &&
                headerStatus != MobileCopy.noSharedSessionsYet
            ? Color(dark ? 0xffefdbba : 0xff6b4c28)
            : secondary;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    final modelSize =
        moe && MediaQuery.sizeOf(context).width <= 370 ? 18.0 : 19.0;

    // Claim the visible surface while other cards move underneath it.
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: Material(
        color: tint,
        elevation: moe ? (stacked ? 3 : 1) : 0,
        shadowColor: colors.ink.withValues(alpha: .18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(moe ? 22 : 19),
          side: BorderSide(color: rim),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(1),
          child: Stack(
            children: [
              Positioned.fill(
                top: _headerHeight,
                child: ExcludeSemantics(
                  excluding: !bodyActive,
                  child: IgnorePointer(
                    ignoring: !bodyActive,
                    child: Stack(
                      children: [
                        if (moe && !awaitingModel) ...[
                          Positioned.fill(child: _WalletOrbit(ink: ink)),
                          Positioned.fill(
                            child: FractionallySizedBox(
                              key: ValueKey('wallet-portrait-${tool.id}'),
                              alignment: Alignment.centerRight,
                              widthFactor: .52,
                              child: SizedBox.expand(
                                key: portraitBounds,
                                child: CloverToolBackdrop(
                                  toolId: character,
                                  walletCard: true,
                                  portraitMotion: portraitMotion,
                                  portraitPulse: portraitPulse,
                                  portraitPulseKey: tool.id,
                                  suspendPortraitMotion: !bodyActive,
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [tint, tint.withValues(alpha: 0)],
                                    stops: [.28, largeText ? .92 : .80],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        Align(
                          alignment: Alignment.topLeft,
                          child: FractionallySizedBox(
                            alignment: Alignment.topLeft,
                            widthFactor: largeText ? .80 : .65,
                            child: Padding(
                              key: ValueKey('wallet-evidence-${tool.id}'),
                              padding: const EdgeInsets.only(left: 16, top: 11),
                              child: _WalletModelEvidence(
                                name: name,
                                source: source,
                                detail: detail,
                                modelSize: modelSize,
                                ink: ink,
                                secondary: secondary,
                              ),
                            ),
                          ),
                        ),
                        if (bodyActive)
                          Positioned(
                            left: 16,
                            right: canWatch ? 60 : 16,
                            bottom: 8,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                key: const ValueKey('wallet-open-tool'),
                                onPressed: onOpen,
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  foregroundColor: colors.accent,
                                  backgroundColor: moe ? colors.surface : null,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  textStyle: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                ),
                                iconAlignment: IconAlignment.end,
                                icon: const Icon(Icons.chevron_right, size: 16),
                                label: Semantics(
                                  label: openSemantics,
                                  excludeSemantics: true,
                                  child: Text(openLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ),
                          ),
                        if (canWatch)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: ToolWatchButton(
                              key: ValueKey((monitor.hostId, tool.id)),
                              follows: follows,
                              monitor: monitor,
                              tool: tool,
                              backgroundOpacity: .88,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Semantics(
                key: ValueKey('wallet-header-${tool.id}'),
                container: true,
                label: '${tool.name} · $statusLabel',
                excludeSemantics: true,
                child: SizedBox(
                  height: _headerHeight,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        16, 0, 16, stacked && largeText ? 7 : 0),
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.6,
                      child: LayoutBuilder(
                        builder: (context, constraints) => Row(
                          children: [
                            _ToolBrand(tool, size: 23, walletTile: moe),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                tool.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 16,
                                    height: 1.25,
                                    fontWeight: FontWeight.w600,
                                    color: ink),
                              ),
                            ),
                            const SizedBox(width: 7),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxWidth: constraints.maxWidth * .53),
                              child: Text(
                                statusLabel,
                                maxLines: stacked ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: statusInk,
                                  fontSize: 12,
                                  fontWeight: headerStatus == null
                                      ? FontWeight.normal
                                      : FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletModelEvidence extends StatelessWidget {
  const _WalletModelEvidence({
    required this.name,
    required this.source,
    required this.detail,
    required this.modelSize,
    required this.ink,
    required this.secondary,
  });

  final String name;
  final String? source, detail;
  final double modelSize;
  final Color ink, secondary;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final supporting = TextStyle(color: secondary, fontSize: 12, height: 1.25);

    Widget line(String text, TextStyle style, {int maxLines = 1}) => Tooltip(
          message: text,
          excludeFromSemantics: true,
          child: Text(text,
              style: style,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis),
        );

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: detail == null ? 1.6 : 1.3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(
            name,
            TextStyle(
                color: ink,
                fontSize: modelSize,
                height: 1.16,
                fontWeight: FontWeight.w600,
                letterSpacing: -.42),
            maxLines:
                detail == null && (source == null || scale.scale(12) <= 13.2)
                    ? 2
                    : 1,
          ),
          if (source case final label?) ...[
            const SizedBox(height: 2),
            line(label, supporting),
          ],
          if (detail case final label?)
            line(label, supporting, maxLines: scale.scale(12) <= 13.2 ? 2 : 1),
        ],
      ),
    );
  }
}

class _WalletOrbit extends StatelessWidget {
  const _WalletOrbit({required this.ink});

  final Color ink;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final diameter = constraints.maxWidth * .48;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: -9,
                right: -constraints.maxWidth * .02 - 9,
                width: diameter + 18,
                height: diameter + 18,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: ink.withValues(alpha: .05), width: 9),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: -constraints.maxWidth * .02,
                width: diameter,
                height: diameter,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: ink.withValues(alpha: .17)),
                  ),
                ),
              ),
            ],
          );
        },
      );
}
