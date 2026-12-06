part of 'main.dart';

class _ToolBrand extends StatelessWidget {
  const _ToolBrand(this.toolId, {this.size = 24});

  final String toolId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final brand = cloverToolBrand(toolId);
    final terminal =
        Icon(Icons.terminal_rounded, size: 22, color: _colors(context).muted);
    Widget mark = brand == null
        ? terminal
        : Image.asset(
            'assets/tools/$brand.png',
            key: ValueKey('tool-brand-$brand'),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stack) => terminal,
          );
    if (brand == 'codex') {
      mark = DecoratedBox(
        decoration: BoxDecoration(
          color: _colors(context).hero,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Padding(padding: const EdgeInsets.all(3), child: mark),
      );
    }
    return ExcludeSemantics(
        child: SizedBox.square(dimension: size, child: mark));
  }
}

class _ToolWallet extends StatelessWidget {
  const _ToolWallet({
    required this.monitor,
    required this.tools,
    required this.front,
    required this.sessions,
    required this.moe,
    required this.onSelect,
    required this.onOpen,
  });

  final Monitor monitor;
  final List<AgentTool> tools;
  final AgentTool front;
  final List<Session> sessions;
  final bool moe;
  final ValueChanged<AgentTool> onSelect, onOpen;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = !moe || MediaQuery.disableAnimationsOf(context);
    final scale = MediaQuery.textScalerOf(context);
    final lip = math.max(48.0, scale.scale(16) * 1.25 + 16);
    final order = [...tools.where((tool) => tool.id != front.id), front];
    final latestReports = <String, Session>{};
    for (final session in sessions) {
      if (session.reportedModel != null) {
        latestReports.putIfAbsent(session.tool.id, () => session);
      }
    }
    return Semantics(
      container: true,
      label: MobileCopy.selectToolCard.of(context),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = math.min(constraints.maxWidth, 460.0);
          final height = math.max(
            width / 1.64,
            lip + 83 + scale.scale(11) * 1.3 + scale.scale(21) * 2.3,
          );
          final deck = SizedBox(
            width: width,
            height: height + lip * (order.length - 1),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (index, tool) in order.indexed)
                  AnimatedPositioned(
                    key: ValueKey(tool.id),
                    duration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 360),
                    curve: Curves.easeOutCubic,
                    top: index * lip,
                    left:
                        math.min(10, (order.length - 1 - index) * 5).toDouble(),
                    right:
                        math.min(10, (order.length - 1 - index) * 5).toDouble(),
                    height: height,
                    child: _WalletCard(
                      key: ValueKey('wallet-card-${tool.id}'),
                      monitor: monitor,
                      tool: tool,
                      latest: latestReports[tool.id],
                      moe: moe,
                      selected: tool.id == front.id,
                      lip: lip,
                      onSelect: () => onSelect(tool),
                      onOpen: () => onOpen(tool),
                    ),
                  ),
              ],
            ),
          );
          return Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onHorizontalDragEnd: tools.length < 2
                  ? null
                  : (details) {
                      final speed = details.primaryVelocity ?? 0;
                      if (speed.abs() < 70) return;
                      final index =
                          tools.indexWhere((tool) => tool.id == front.id);
                      onSelect(
                          tools[(index + (speed < 0 ? 1 : -1)) % tools.length]);
                    },
              child: deck,
            ),
          );
        },
      ),
    );
  }
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({
    super.key,
    required this.monitor,
    required this.tool,
    required this.latest,
    required this.selected,
    required this.moe,
    required this.lip,
    required this.onSelect,
    required this.onOpen,
  });

  final Monitor monitor;
  final AgentTool tool;
  final Session? latest;
  final double lip;
  final bool selected, moe;
  final VoidCallback onSelect, onOpen;

  @override
  Widget build(BuildContext context) {
    final artwork =
        _DeviceArtwork.forSession(monitor, latest, fallbackTool: tool);
    final palette = _DevicePalette.forModel(artwork.family, artwork.effect);
    final colors = _colors(context);
    final ink = colors.ink;
    final muted = colors.muted;
    final follows = selected ? _FollowScope.of(context) : null;
    final model = artwork.reportedName == null ? MobileCopy.modelNotReported.of(context) : artwork.name;
    final headerStatus = monitor.online
        ? switch (tool.status) {
            ToolSourceStatus.ready || ToolSourceStatus.empty => MobileCopy.available.of(context),
            ToolSourceStatus.unknown => MobileCopy.sharedLabel.of(context),
            ToolSourceStatus.indexing => MobileCopy.indexing.of(context),
            ToolSourceStatus.unavailable => MobileCopy.sourceUnavailable.of(context),
          }
        : MobileCopy.cached.of(context);
    final statusInk =
        moe && monitor.online && tool.status == ToolSourceStatus.unavailable
            ? _moeError.ink
            : muted;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: BorderSide(
        color: moe
            ? const Color(0xffd7d0df)
            : selected
                ? colors.muted
                : colors.line,
      ),
    );
    void selectCard() {
      if (!selected) onSelect();
    }

    return Material(
      color: colors.surface,
      shape: shape,
      elevation: moe ? (selected ? 3 : 1) : 0,
      shadowColor: const Color(0x40211b36),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (moe) _ModelPrint(palette, texture: selected),
          if (moe && selected)
            _WalletPortraitLayer(portrait: artwork.portrait ?? '', animate: true),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: selectCard,
              excludeFromSemantics: true,
              canRequestFocus: false,
              splashFactory: moe ? null : NoSplash.splashFactory,
            ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: Semantics(
              button: true,
              selected: selected,
              child: Material(
                color: moe ? const Color(0x40ffffff) : colors.tint,
                child: InkWell(
                  key: ValueKey('wallet-header-${tool.id}'),
                  onTap: selectCard,
                  splashFactory: moe ? null : NoSplash.splashFactory,
                  child: SizedBox(
                    height: lip,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: Row(
                        children: [
                          _ToolBrand(tool.id),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              tool.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(headerStatus,
                              style: TextStyle(color: statusInk, fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (selected)
            Positioned(
              left: 15,
              bottom: 7,
              right: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (moe) ...[
                          const _WalletChip(),
                          const SizedBox(height: 9),
                        ],
                        if (artwork.reportedName != null)
                          Text(MobileCopy.lastUsedModel.of(context),
                              style: TextStyle(color: muted, fontSize: 11)),
                        Tooltip(
                          message: artwork.reportedName ?? model,
                          child: Text(
                            model,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 21,
                              height: 1.13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('wallet-open-tool'),
                          onPressed: onOpen,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.padded,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            backgroundColor: moe
                                ? colors.selected.withValues(alpha: .12)
                                : null,
                            foregroundColor: moe ? const Color(0xff59427e) : ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ).copyWith(
                            side: moe
                                ? const WidgetStatePropertyAll(BorderSide.none)
                                : WidgetStateProperty.resolveWith((states) =>
                                    BorderSide(
                                      color: colors.accent,
                                      width: states.contains(WidgetState.focused) ? 2 : 1.5,
                                    )),
                            overlayColor: WidgetStateProperty.resolveWith(
                                (states) => states
                                        .contains(WidgetState.pressed)
                                    ? colors.accent.withValues(alpha: .12)
                                    : states.contains(WidgetState.focused) ||
                                            states
                                                .contains(WidgetState.hovered)
                                        ? colors.accent.withValues(alpha: .07)
                                        : Colors.transparent),
                          ),
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(Icons.chevron_right, size: 16),
                          label: Text(MobileCopy.openTool.of(context)),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(flex: 3),
                  if (follows != null &&
                      (tool.supportsActivity || tool.supportsCompletion))
                    Material(
                      color: (moe ? colors.surface : colors.tint)
                          .withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(10),
                      child: ToolWatchButton(
                        key: ValueKey((monitor.hostId, tool.id)),
                        follows: follows,
                        monitor: monitor,
                        tool: tool,
                        backgroundOpacity: .12,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _WalletChip extends StatelessWidget {
  const _WalletChip();

  @override
  Widget build(BuildContext context) => const SizedBox(
        key: ValueKey('wallet-contact-chip'),
        width: 33,
        height: 24,
        child: CustomPaint(painter: _WalletChipPainter()),
      );
}

class _WalletChipPainter extends CustomPainter {
  const _WalletChipPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final face = (Offset.zero & size).deflate(.5);
    final plate = RRect.fromRectAndRadius(face, const Radius.circular(5.5));
    const metal = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xffad9463),
        Color(0xfff0deab),
        Color(0xffad9561),
        Color(0xffcfbd8f)
      ],
      stops: [0, .44, .76, 1],
    );
    final rim = Paint()
      ..color = const Color(0xffb6a172)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .85;
    canvas.drawRRect(plate, Paint()..shader = metal.createShader(face));
    canvas.save();
    canvas.clipRRect(plate);
    final glint = Path()
      ..moveTo(7, 0)
      ..lineTo(13, 0)
      ..lineTo(28, 24)
      ..lineTo(22, 24)
      ..close();
    canvas.drawPath(glint, Paint()..color = const Color(0x28fff8d7));

    final divisions = Path()
      ..moveTo(8, 1)
      ..lineTo(8, 6.5)
      ..lineTo(13, 10)
      ..moveTo(8, 23)
      ..lineTo(8, 17.5)
      ..lineTo(13, 14)
      ..moveTo(25, 1)
      ..lineTo(25, 6.5)
      ..lineTo(20, 10)
      ..moveTo(25, 23)
      ..lineTo(25, 17.5)
      ..lineTo(20, 14)
      ..moveTo(1, 12)
      ..lineTo(12, 12)
      ..moveTo(21, 12)
      ..lineTo(32, 12);
    final engraving = Paint()
      ..color = const Color(0xff78694c)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .70
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(divisions.shift(const Offset(.25, .45)),
        engraving..color = const Color(0xaafff2c4));
    canvas.drawPath(divisions, engraving..color = const Color(0xff78694c));

    const contact = Rect.fromLTRB(11.5, 6, 21.5, 18);
    final pad = RRect.fromRectAndRadius(contact, const Radius.circular(2.7));
    canvas.drawRRect(pad, Paint()..shader = metal.createShader(contact));
    canvas.drawRRect(pad, engraving);
    canvas.restore();
    canvas.drawRRect(plate, rim);
  }

  @override
  bool shouldRepaint(_WalletChipPainter oldDelegate) => false;
}
