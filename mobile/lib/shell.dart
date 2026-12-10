part of 'main.dart';

double _previewInset(BuildContext context) => cloverPageInset(context);

class _RootNavigation extends StatelessWidget {
  const _RootNavigation({
    required this.settingsSelected,
    required this.onSelected,
  });

  final bool settingsSelected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    return ColoredBox(
      color: colors.paper,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.symmetric(horizontal: 24),
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 13),
          child: Row(
            spacing: 12,
            children: [
              for (final (settings, icon, label, key) in [
                (
                  false,
                  Icons.desktop_windows_outlined,
                  MobileCopy.devices,
                  'nav-devices'
                ),
                (
                  true,
                  Icons.settings_outlined,
                  MobileCopy.settings,
                  'nav-settings'
                ),
              ])
                Expanded(
                  child: Semantics(
                    selected: settings == settingsSelected,
                    child: TextButton.icon(
                      key: ValueKey(key),
                      onPressed: () => onSelected(settings),
                      style: TextButton.styleFrom(
                        foregroundColor: settings == settingsSelected
                            ? colors.ink
                            : colors.muted,
                        backgroundColor:
                            settings == settingsSelected ? colors.tint : null,
                        minimumSize: const Size.fromHeight(48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: const StadiumBorder(),
                        textStyle: labelStyle?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      icon: Icon(icon, size: 20),
                      label:
                          Text(label.of(context), textAlign: TextAlign.center),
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

class _PreviewHeading extends StatelessWidget {
  const _PreviewHeading(this.title, {required this.moe, this.size = 28});
  final String title;
  final bool moe;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
        title,
        style: moe
            ? cloverHeading(size).copyWith(color: _colors(context).ink)
            : TextStyle(
                color: _colors(context).ink,
                fontSize: size,
                height: 1.24,
                fontWeight: FontWeight.w700,
                letterSpacing: -1,
              ),
      );
}

Widget _meta(BuildContext context, String text, {int? maxLines}) => Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style:
          TextStyle(color: _colors(context).muted, fontSize: 12, height: 1.45),
    );

class _BackLink extends StatelessWidget {
  const _BackLink(this.title, this.onTap);
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: Size(0, isCloverMoe(context) ? 48 : 44),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w400,
              ),
        ),
        icon: Icon(isCloverMoe(context) ? Icons.chevron_left : Icons.arrow_back,
            size: 16),
        label: Text(title),
      );
}

class _TaskStatusTag extends StatelessWidget {
  const _TaskStatusTag(this.status,
      {this.reader = false, this.offline = false});
  final TaskStatus status;
  final bool reader;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    final moe = isCloverMoe(context);
    final icon = switch (status) {
      TaskStatus.running || TaskStatus.lastRunning => null,
      TaskStatus.completed => Icons.check_rounded,
      TaskStatus.failed => Icons.error_outline_rounded,
      TaskStatus.interrupted => Icons.pause_circle_outline_rounded,
      TaskStatus.unknown => Icons.help_outline_rounded,
    };
    final active = !offline && status == TaskStatus.running;
    final historical = status.asRecord == TaskStatus.lastRunning && !active;
    final label = offline
        ? MobileCopy.offlineCache.of(context)
        : historical
            ? MobileCopy.statusUnconfirmed.of(context)
            : status.label;
    final foreground = switch (status) {
      TaskStatus.running when active =>
        reader ? sk.accent : _liveColors(context).ink,
      TaskStatus.failed when moe && !offline => _errorColors(context).ink,
      _ => sk.muted,
    };
    final background = switch (status) {
      TaskStatus.running when active => sk.tint,
      TaskStatus.failed when moe && !offline => _errorColors(context).fill,
      _ when offline || historical || status == TaskStatus.completed =>
        sk.paper,
      _ => Colors.transparent,
    };
    final badge = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * .45,
      ),
      padding: EdgeInsets.symmetric(horizontal: reader ? 8 : 7, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(reader ? 12 : 6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (offline ||
              historical ||
              reader && (active || status == TaskStatus.completed))
            Container(
              key: active ? const ValueKey('running-status-indicator') : null,
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? foreground : null,
                border: active ? null : Border.all(color: foreground),
              ),
            )
          else if (icon == null)
            _RunningBars(
              key: const ValueKey('running-status-indicator'),
              color: _liveColors(context).ink,
              animate: active && !MediaQuery.disableAnimationsOf(context),
            )
          else
            Icon(icon, size: 14, color: foreground),
          SizedBox(width: reader || active ? 5 : 3),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 11,
                height: 1.45,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    if (!historical && (!offline || status == TaskStatus.unknown)) return badge;
    final recorded =
        historical ? MobileCopy.lastRunningSemantics.of(context) : status.label;
    return Tooltip(
      message: historical ? MobileCopy.lastRunningHelp.of(context) : recorded,
      excludeFromSemantics: true,
      child: Semantics(
        label: '$label · $recorded',
        excludeSemantics: true,
        child: badge,
      ),
    );
  }
}

class _RunningBars extends StatefulWidget {
  const _RunningBars({super.key, required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  State<_RunningBars> createState() => _RunningBarsState();
}

class _RunningBarsState extends State<_RunningBars>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _pulse.repeat(count: 3);
  }

  @override
  void didUpdateWidget(covariant _RunningBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate == oldWidget.animate) return;
    if (widget.animate) {
      _pulse.repeat(count: 3);
    } else {
      _pulse.reset();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 15,
        height: 14,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final (i, base) in const [6.0, 12.0, 8.0].indexed)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(1),
                  ),
                  child: SizedBox(
                    width: 2.5,
                    height: base *
                        (_pulse.isAnimating
                            ? 1 -
                                .42 *
                                    math.pow(
                                      math.sin(
                                        math.pi * (_pulse.value + i * .17),
                                      ),
                                      2,
                                    )
                            : 1),
                  ),
                ),
            ],
          ),
        ),
      );
}
