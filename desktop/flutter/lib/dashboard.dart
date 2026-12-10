part of 'main.dart';

const _managedCardInset = 16.0;
const _managedMarkGap = 12.0;

extension _Dashboard on _Desk {
  Widget dashboard(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f5): () {
        if (!busy) unawaited(refresh());
      },
      for (final (index, key) in const [
        (0, LogicalKeyboardKey.digit1),
        (1, LogicalKeyboardKey.digit2),
        (2, LogicalKeyboardKey.digit3),
        (3, LogicalKeyboardKey.digit4),
      ])
        SingleActivator(key, control: true): () => go(_Section.values[index]),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth <= 920;
              final iconsOnly = box.maxWidth <= 760;
              final middle = box.maxWidth <= 1110;
              final width = iconsOnly
                  ? 62.0
                  : compact
                  ? 162.0
                  : middle
                  ? 188.0
                  : 222.0;
              final gutter = box.maxWidth <= 490
                  ? 12.0
                  : compact
                  ? 22.0
                  : middle
                  ? 30.0
                  : 46.0;
              final top = box.maxWidth <= 490
                  ? 23.0
                  : compact
                  ? 32.0
                  : 52.0;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: width,
                    child: _sidebar(
                      context,
                      compact: middle,
                      iconsOnly: iconsOnly,
                      short: box.maxHeight <= 540,
                    ),
                  ),
                  Expanded(
                    child: CustomScrollView(
                      key: PageStorageKey(section),
                      primary: true,
                      slivers: [
                        SliverToBoxAdapter(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1244),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  gutter,
                                  top,
                                  gutter,
                                  36,
                                ),
                                child: _pageContents(
                                  context,
                                  compact,
                                  iconsOnly,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  List<(String, IconData)> get destinations => [
    (l.overview, Icons.space_dashboard_outlined),
    (l.tools, Icons.work_outline),
    (l.pairedPhones, Icons.smartphone),
    (l.settings, Icons.tune),
  ];

  Widget _sidebar(
    BuildContext context, {
    required bool compact,
    required bool iconsOnly,
    required bool short,
  }) {
    final items = destinations;
    final p = paletteOf(context);
    final icon = ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Image.asset(
        darkIcon ? 'assets/icons/black.png' : 'assets/icons/white.png',
        package: 'clovertap_about',
        width: 38,
        height: 38,
        excludeFromSemantics: true,
      ),
    );
    return DecoratedBox(
      key: const ValueKey('desktop-sidebar'),
      decoration: BoxDecoration(
        color: p.rail,
        border: Border(right: BorderSide(color: p.line)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          iconsOnly
              ? 6
              : compact
              ? 13
              : 18,
          short ? 18 : (compact ? 22 : 36),
          iconsOnly
              ? 6
              : compact
              ? 13
              : 19,
          short ? 12 : 18,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (iconsOnly)
              Center(child: icon)
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    icon,
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.brand,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (l.locale.languageCode == 'zh')
                            Text(
                              'CloverTap',
                              style: TextStyle(fontSize: 12, color: p.muted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(height: short ? 17 : (compact ? 25 : 51)),
            Expanded(
              child: ListView(
                primary: false,
                padding: EdgeInsets.zero,
                children: [
                  for (final (index, item) in items.indexed)
                    Padding(
                      padding: EdgeInsets.only(bottom: short ? 2 : 5),
                      child: Semantics(
                        selected: section.index == index,
                        child: Tooltip(
                          message: item.$1,
                          excludeFromSemantics: !iconsOnly,
                          child: TextButton(
                            onPressed: () => go(_Section.values[index]),
                            style: TextButton.styleFrom(
                              alignment: iconsOnly
                                  ? Alignment.center
                                  : AlignmentDirectional.centerStart,
                              padding: EdgeInsets.symmetric(
                                horizontal: iconsOnly ? 0 : 13,
                              ),
                              minimumSize: Size(0, short ? 40 : 45),
                              foregroundColor: section.index == index
                                  ? p.ink
                                  : p.muted,
                              backgroundColor: section.index == index
                                  ? p.selected
                                  : null,
                              textStyle: TextStyle(
                                fontWeight: section.index == index
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(item.$2, size: 17),
                                if (!iconsOnly) ...[
                                  const SizedBox(width: 12),
                                  Flexible(child: Text(item.$1)),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: compact ? 13 : 24, indent: 8, endIndent: 8),
            if (iconsOnly)
              IconButton(
                tooltip: l.hideToTray,
                onPressed: () => channel.invokeMethod('hide'),
                icon: const Icon(Icons.move_to_inbox_outlined, size: 17),
              )
            else
              TextButton.icon(
                onPressed: () => channel.invokeMethod('hide'),
                style: TextButton.styleFrom(
                  alignment: AlignmentDirectional.centerStart,
                ),
                icon: const Icon(Icons.move_to_inbox_outlined, size: 16),
                label: Text(l.hideToTray, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pageContents(BuildContext context, bool compact, bool iconsOnly) {
    final p = paletteOf(context);
    final subtitle = switch (section) {
      _Section.overview => l.overviewIntro,
      _Section.tools => l.toolsIntro,
      _Section.pairedDevices => l.phonesIntro,
      _Section.settings => l.settingsIntro,
    };
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          key: const ValueKey('desktop-page-heading'),
          header: true,
          child: Text(
            destinations[section.index].$1,
            style: TextStyle(
              fontSize: compact ? 30 : 36,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 9),
        Text(subtitle, style: TextStyle(color: p.muted)),
      ],
    );
    final actions = Wrap(
      key: const ValueKey('desktop-page-actions'),
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton.outlined(
          tooltip: l.refresh,
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh, size: 17),
        ),
        if (section == _Section.overview || section == _Section.pairedDevices)
          FilledButton.icon(
            onPressed: canEdit ? requestPair : null,
            icon: const Icon(Icons.phonelink_setup, size: 17),
            label: Text(l.pair),
          ),
        if (section == _Section.tools)
          FilledButton.icon(
            onPressed: canEdit ? () => editTool(context) : null,
            icon: const Icon(Icons.add, size: 17),
            label: Text(l.addTool),
          ),
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth < MediaQuery.textScalerOf(context).scale(465)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 10),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: actions,
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: header),
                    const SizedBox(width: 14),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .45),
                      child: actions,
                    ),
                  ],
                ),
        ),
        SizedBox(height: compact ? 23 : 28),
        if (error != null) boxText(l.diagnostic(error!)),
        if (info['fault'] != null)
          boxText(l.diagnostic(info['fault'].toString())),
        if (!started && error == null) const LinearProgressIndicator(),
        ...switch (section) {
          _Section.overview => [
            _serviceCard(context, compact),
            _overviewLists(context, iconsOnly),
          ],
          _Section.tools => toolPage(context, iconsOnly: iconsOnly),
          _Section.pairedDevices => phonesPage(context, iconsOnly: iconsOnly),
          _Section.settings => settingsPage(context),
        },
      ],
    );
    if (reduceMotion) return content;
    return TweenAnimationBuilder<double>(
      key: ValueKey(section),
      tween: Tween(begin: 0.0, end: 1.0),
      curve: Curves.easeOutCubic,
      duration: const Duration(milliseconds: 180),
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: content,
    );
  }

  Widget _serviceCard(BuildContext context, bool compact) {
    final p = paletteOf(context);
    final state = info['foreign'] == true
        ? l.portBusy
        : !started
        ? error == null
              ? l.checkingService
              : l.checkFailed
        : running
        ? l.serviceRunning
        : info['started'] == true && info['fault'] == null
        ? l.serviceStarting
        : l.serviceStopped;
    final active = info['started'] == true;
    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            box.maxWidth < MediaQuery.textScalerOf(context).scale(430);
        final height = compact ? 250.0 : 305.0;
        final copy = Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 23 : 36,
            26,
            stacked || minimal ? 18 : 0,
            stacked && !minimal ? 9 : 26,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    Icons.desktop_windows_outlined,
                    size: 16,
                    color: p.muted,
                  ),
                  Text(
                    info['host']?.toString() ?? l.localComputer,
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                  if (started && info['foreign'] != true) ...[
                    Container(height: 13, width: 1, color: p.line),
                    _StatusDot(
                      running ? l.online : l.offline,
                      positive: running,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 15),
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  state,
                  style: TextStyle(
                    fontSize: compact ? 29 : 46,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (started && info['foreign'] != true) ...[
                const SizedBox(height: 10),
                Text(
                  '${lanAddresses.isEmpty ? l.lanUnavailable : l.lanReady}  ·  $remoteStatus',
                  style: TextStyle(color: p.muted),
                ),
              ],
              const SizedBox(height: 22),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (active)
                    OutlinedButton.icon(
                      onPressed: canEdit ? () => action('stop') : null,
                      icon: const Icon(Icons.power_settings_new, size: 16),
                      label: Text(l.stopService),
                    )
                  else
                    FilledButton.icon(
                      onPressed: canEdit ? () => action('start') : null,
                      icon: const Icon(Icons.power_settings_new, size: 16),
                      label: Text(l.startService),
                    ),
                  TextButton(
                    onPressed: () => go(_Section.tools),
                    child: Text(l.manageSharing),
                  ),
                ],
              ),
            ],
          ),
        );
        final art = _Xiaoye(
          palette: p,
          running: running,
          animation: greeting,
          label: l.xiaoye,
        );
        return DecoratedBox(
          key: const ValueKey('desktop-service-card'),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [p.hero, p.heroEnd]),
            border: Border.all(color: p.line),
            borderRadius: BorderRadius.circular(19),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minimal ? 198 : height),
            child: minimal
                ? Align(alignment: Alignment.centerLeft, child: copy)
                : stacked
                ? Column(
                    children: [
                      Align(alignment: Alignment.centerLeft, child: copy),
                      SizedBox(height: 172, child: art),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: copy),
                      SizedBox(
                        width: box.maxWidth * (compact ? .39 : .42),
                        height: height,
                        child: art,
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _overviewLists(BuildContext context, bool iconsOnly) {
    final snapshot = shownPhones;
    final toolList = Column(
      key: const ValueKey('desktop-overview-tools'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        group(
          l.tools,
          count: tools.length,
          action: TextButton.icon(
            onPressed: () => go(_Section.tools),
            icon: const Icon(Icons.arrow_forward, size: 14),
            label: Text(l.manageTools),
          ),
        ),
        if (tools.isEmpty)
          boxText(l.noTools)
        else
          _RowList(
            children: [for (final tool in tools) overviewTool(context, tool)],
          ),
      ],
    );
    final phoneList = Column(
      key: const ValueKey('desktop-overview-phones'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        group(
          l.pairedPhones,
          count: snapshot?.length,
          onTitle: () => go(_Section.pairedDevices),
          action: TextButton.icon(
            onPressed: () => go(_Section.pairedDevices),
            icon: const Icon(Icons.arrow_forward, size: 14),
            label: Text(l.manageDevices),
          ),
        ),
        if (snapshot == null || snapshot.isEmpty)
          boxText(phoneListStatus)
        else
          _RowList(
            children: [
              for (final phone in snapshot) overviewPhone(context, phone),
            ],
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 13),
      child: LayoutBuilder(
        builder: (_, box) =>
            iconsOnly ||
                box.maxWidth < MediaQuery.textScalerOf(context).scale(555)
            ? Column(children: [toolList, phoneList])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: toolList),
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width <= 1110 ? 17 : 26,
                  ),
                  Expanded(child: phoneList),
                ],
              ),
      ),
    );
  }

  Widget group(
    String title, {
    Widget? action,
    int? count,
    VoidCallback? onTitle,
  }) {
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
    );
    final label = Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        onTitle == null ? heading : InkWell(onTap: onTitle, child: heading),
        if (count != null) Text('$count', style: const TextStyle(fontSize: 12)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
      child: action == null
          ? label
          : LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth <
                    MediaQuery.textScalerOf(context).scale(270)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      label,
                      const SizedBox(height: 4),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: action,
                      ),
                    ],
                  );
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(flex: 3, child: label),
                    const SizedBox(width: 8),
                    Flexible(flex: 2, child: action),
                  ],
                );
              },
            ),
    );
  }

  Widget boxText(String message) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Text(message),
    ),
  );
}

class _StatusDot extends StatelessWidget {
  const _StatusDot(this.label, {required this.positive});
  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = positive ? scheme.primary : scheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: positive ? color : Colors.transparent,
            border: Border.all(color: color),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(label, style: TextStyle(fontSize: 12, color: color)),
        ),
      ],
    );
  }
}

class _RowList extends StatelessWidget {
  const _RowList({super.key, required this.children, this.horizontalInset});
  final List<Widget> children;
  final double? horizontalInset;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal:
            horizontalInset ??
            (MediaQuery.sizeOf(context).width <= 920 ? 7 : 13),
      ),
      child: Column(
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index != 0) const Divider(height: 1),
            child,
          ],
        ],
      ),
    ),
  );
}

class _RowMark extends StatelessWidget {
  const _RowMark(this.child, {super.key});
  static const size = 36.0;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(9),
      ),
      child: child,
    );
  }
}

class _Xiaoye extends StatelessWidget {
  const _Xiaoye({
    required this.palette,
    required this.running,
    required this.animation,
    required this.label,
  });
  final _Palette palette;
  final bool running;
  final Animation<double> animation;
  final String label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxHeight < 290;
      final margin = box.maxWidth < 300 ? 12.0 : 25.0;
      final size = (box.maxHeight * (compact ? .65 : .70)).clamp(112.0, 213.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            left: 5,
            right: margin,
            top: 18,
            bottom: 19,
            child: CustomPaint(painter: _ArtFrame(palette, running: running)),
          ),
          Positioned.fill(
            right: margin,
            bottom: compact ? 24 : 30,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedBuilder(
                animation: animation,
                child: Opacity(
                  opacity: running ? 1 : .48,
                  child: Image.asset(
                    'assets/desktop/xiaoye.png',
                    height: size,
                    excludeFromSemantics: true,
                  ),
                ),
                builder: (_, child) {
                  final t = animation.value;
                  final response = const Cubic(
                    .2,
                    .7,
                    .3,
                    1,
                  ).transform(t <= .35 ? t / .35 : (1 - t) / .65);
                  final angle = running ? -5 + 4 * response : -2.0;
                  return Transform.translate(
                    offset: Offset(0, -8 * response),
                    child: Transform.rotate(
                      key: const ValueKey('xiaoye-response'),
                      angle: angle * .01745329252,
                      alignment: const Alignment(0, .76),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            right: margin + 8,
            bottom: 26,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.heroEnd,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                child: Text(
                  label,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _ArtFrame extends CustomPainter {
  const _ArtFrame(this.palette, {required this.running});
  final _Palette palette;
  final bool running;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final frame = RRect.fromRectAndRadius(
      bounds.deflate(.5),
      const Radius.circular(11),
    );
    final fade = LinearGradient(
      colors: [palette.artLine.withAlpha(0), palette.artLine],
      stops: const [0, .30],
    ).createShader(bounds);
    final pattern = Paint()..shader = fade;
    canvas.save();
    canvas.clipRRect(frame);
    for (double y = 6; y < size.height; y += 12) {
      for (double x = 6; x < size.width; x += 12) {
        canvas.drawCircle(Offset(x, y), .8, pattern);
      }
    }
    canvas.restore();
    canvas.drawRRect(frame, pattern..style = PaintingStyle.stroke);
    final center = Offset(size.width * .49, size.height * .46);
    final radius = (size.shortestSide * .41).clamp(40.0, 109.0);
    final line = Paint()
      ..color = palette.artLine
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, line);
    canvas.drawCircle(
      center,
      radius * .86,
      Paint()
        ..color = Color.lerp(
          palette.heroEnd,
          palette.artDisc,
          running ? 1 : .45,
        )!,
    );
    canvas.drawCircle(center, radius * .86, line);
    if (!running) return;
    final spark = Paint()..color = palette.muted.withValues(alpha: .64);
    for (final (x, y, arm) in const [(.19, .31, 9.0), (.84, .27, 13.0)]) {
      final cx = size.width * x, cy = size.height * y;
      canvas.drawPath(
        Path()
          ..moveTo(cx, cy - arm)
          ..lineTo(cx + 1.4, cy - 1.4)
          ..lineTo(cx + arm, cy)
          ..lineTo(cx + 1.4, cy + 1.4)
          ..lineTo(cx, cy + arm)
          ..lineTo(cx - 1.4, cy + 1.4)
          ..lineTo(cx - arm, cy)
          ..lineTo(cx - 1.4, cy - 1.4)
          ..close(),
        spark,
      );
    }
    canvas.drawCircle(
      Offset(size.width * .76, size.height * .64),
      2.5,
      spark..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_ArtFrame oldDelegate) =>
      palette != oldDelegate.palette || running != oldDelegate.running;
}
