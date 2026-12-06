part of 'main.dart';

bool _narrowPreview(BuildContext context) =>
    MediaQuery.sizeOf(context).width <= 390;
double _previewInset(BuildContext context) => _narrowPreview(context) ? 12 : 20;
double _previewTop(BuildContext context) => _narrowPreview(context) ? 14 : 18;

PreferredSizeWidget _previewBar(BuildContext context, DeviceBook book, {Widget? leading}) {
  final tight = _narrowPreview(context);
  final sk = _colors(context);
  return PreferredSize(
    preferredSize: Size.fromHeight(tight ? 58 : 62),
    child: SafeArea(
      bottom: false,
      child: Container(
        height: tight ? 58 : 62,
        padding: EdgeInsets.fromLTRB(
          _previewInset(context),
          tight ? 13 : 17,
          _previewInset(context),
          13,
        ),
        decoration: BoxDecoration(
          color: sk.paper,
          border: Border(bottom: BorderSide(color: sk.line)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: leading ?? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _HeaderAppIcon(),
                      const SizedBox(width: 8),
                      Text(
                        'CloverTap',
                        style: TextStyle(
                          color: sk.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ThemeSegments(book: book),
                SizedBox(
                  width: 38,
                  child: IconButton(
                    tooltip: MobileCopy.settings.of(context),
                    padding: EdgeInsets.zero,
                    onPressed: () => _openSettings(context, book),
                    icon: const Icon(Icons.settings_outlined, size: 19),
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

class _HeaderAppIcon extends StatefulWidget {
  const _HeaderAppIcon();

  @override
  State<_HeaderAppIcon> createState() => _HeaderAppIconState();
}

class _HeaderAppIconState extends State<_HeaderAppIcon> {
  Future<bool?>? _dark;
  bool _wasCurrent = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && !_wasCurrent) {
      _dark = _appIconChannel.invokeMethod<bool>('getDarkIcon');
    }
    _wasCurrent = current;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool?>(
    future: _dark,
    builder: (context, snapshot) => ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.asset(
        'assets/icons/${snapshot.data == true ? 'black' : 'white'}.png',
        package: 'clovertap_about',
        width: 30,
        height: 30,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
    ),
  );
}

class _ThemeSegments extends StatelessWidget {
  const _ThemeSegments({required this.book});
  final DeviceBook book;

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: sk.tint,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (choice, label) in [
              (CloverTheme.moe, MobileCopy.moe.of(context)),
              (CloverTheme.minimal, MobileCopy.minimal.of(context)),
            ])
              _segment(context, choice, label),
          ],
        ),
      ),
    );
  }

  Widget _segment(BuildContext context, CloverTheme choice, String label) {
    final sk = _colors(context);
    final moe = sk == _moeColors;
    final selected = book.theme == choice;
    final radius = BorderRadius.circular(7);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: moe && selected ? BorderSide(color: sk.line) : BorderSide.none,
        ),
        elevation: selected ? 1 : 0,
        shadowColor: Colors.black.withValues(alpha: .13),
        child: InkWell(
          borderRadius: radius,
          onTap: book.loading || book.loadFailed
              ? null
              : () => _showFailure(context, book.setTheme(choice), MobileCopy.couldNotSaveTheme.of(context)),
          child: Container(
            constraints: const BoxConstraints(minHeight: 26),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: selected ? sk.accent : sk.muted,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget? _previewNav(
  BuildContext context,
  DeviceBook book, {
  required VoidCallback onHome,
  required VoidCallback onGallery,
  bool gallery = false,
}) {
  if (book.theme == CloverTheme.minimal) return null;
  final sk = _colors(context);
  return DecoratedBox(
    decoration: BoxDecoration(
      color: sk.paper,
      border: Border(top: BorderSide(color: sk.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
        child: Row(
          children: [
            const Spacer(),
            Expanded(
              flex: 8,
              child: _navButton(
                context,
                MobileCopy.devices.of(context),
                Icons.desktop_windows_outlined,
                !gallery,
                onHome,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 8,
              child: _navButton(
                context,
                MobileCopy.gallery.of(context),
                Icons.collections_outlined,
                gallery,
                onGallery,
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    ),
  );
}

Widget _navButton(
  BuildContext context,
  String label,
  IconData icon,
  bool selected,
  VoidCallback onTap,
) {
  final sk = _colors(context);
  final radius = BorderRadius.circular(8);
  return Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? sk.selected : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: SizedBox(
          height: 36,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: selected ? sk.accent : sk.muted, size: 17),
              const SizedBox(width: 7),
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(
                label,
                style: TextStyle(
                  color: selected ? sk.accent : sk.muted,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ))),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PreviewHeading extends StatelessWidget {
  const _PreviewHeading(this.title, {required this.moe, this.size = 27});
  final String title;
  final bool moe;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: TextStyle(
      color: _colors(context).ink,
      fontSize: size,
      height: 1.24,
      fontWeight: FontWeight.w700,
      letterSpacing: -1,
      fontFamily: moe ? 'serif' : null,
    ),
  );
}

Widget _meta(BuildContext context, String text, {int? maxLines}) => Text(
  text,
  maxLines: maxLines,
  overflow: maxLines == null ? null : TextOverflow.ellipsis,
  style: TextStyle(color: _colors(context).muted, fontSize: 12, height: 1.45),
);

class _BackLink extends StatelessWidget {
  const _BackLink(this.title, this.onTap);
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 32),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
    ),
    icon: const Icon(Icons.arrow_back, size: 16),
    label: Text(title),
  );
}

class _TaskStatusTag extends StatelessWidget {
  const _TaskStatusTag(this.status);
  final TaskStatus status;

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    final moe = sk == _moeColors;
    final icon = switch (status) {
      TaskStatus.running || TaskStatus.lastRunning => null,
      TaskStatus.completed => Icons.check_rounded,
      TaskStatus.failed => Icons.error_outline_rounded,
      TaskStatus.interrupted => Icons.pause_circle_outline_rounded,
      TaskStatus.unknown => Icons.help_outline_rounded,
    };
    final active = status == TaskStatus.running;
    final historical = status == TaskStatus.lastRunning;
    final foreground = switch (status) {
      TaskStatus.running => moe ? _moeLive.ink : Colors.white,
      TaskStatus.lastRunning => moe ? _moeHistory.ink : sk.ink,
      TaskStatus.failed when moe => _moeError.ink,
      _ => sk.muted,
    };
    final background = switch (status) {
      TaskStatus.running => moe ? _moeLive.fill : sk.accent,
      TaskStatus.lastRunning => moe ? _moeHistory.fill : sk.surface,
      TaskStatus.failed when moe => _moeError.fill,
      _ => Colors.transparent,
    };
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: historical
            ? Border.all(color: moe ? _moeHistory.line : foreground) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon == null)
            _RunningBars(
              color: foreground,
              animate: active && !MediaQuery.disableAnimationsOf(context),
            )
          else
            Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 3),
          Text(
            status.label,
            style: TextStyle(
              color: foreground,
              fontSize: 11,
              height: 1.45,
              fontWeight: active || historical ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    return historical
        ? Tooltip(
            message: MobileCopy.lastRunningHelp.of(context),
            excludeFromSemantics: true,
            child: Semantics(
              label: MobileCopy.lastRunningSemantics.of(context),
              excludeSemantics: true,
              child: badge,
            ),
          )
        : badge;
  }
}

class _RunningBars extends StatefulWidget {
  const _RunningBars({required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  State<_RunningBars> createState() => _RunningBarsState();
}

class _RunningBarsState extends State<_RunningBars> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 950));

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
    width: 14,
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
                width: 2,
                height: base * (_pulse.isAnimating
                  ? 1 - .42 * math.pow(math.sin(math.pi * (_pulse.value + i * .17)), 2)
                  : 1),
              ),
            ),
        ],
      ),
    ),
  );
}

Widget _onlineTag(BuildContext context, String text, {required bool moe}) {
  final sk = _colors(context);
  return Container(
    padding: moe
        ? const EdgeInsets.symmetric(horizontal: 7, vertical: 3)
        : EdgeInsets.zero,
    decoration: moe
        ? BoxDecoration(color: _moeLive.fill, borderRadius: BorderRadius.circular(6))
        : null,
    child: Text(
      text,
      style: TextStyle(
        color: moe ? _moeLive.ink : sk.muted,
        fontSize: moe ? 11 : 12,
        height: 1.45,
      ),
    ),
  );
}

Widget _sectionHeading(BuildContext context, String text, [Widget? detail]) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: _colors(context).ink,
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (detail != null) ...[const SizedBox(width: 6), detail],
        ],
      ),
    );
