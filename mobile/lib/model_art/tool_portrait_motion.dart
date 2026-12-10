part of 'model_art.dart';

/// The cropped portraits and eye overlays shared by the device and tool cards.
class CloverStationPortrait extends StatefulWidget {
  const CloverStationPortrait({
    super.key,
    required this.family,
    this.walletCard = false,
    this.onTap = false,
    this.playOnMount = false,
    this.duration = const Duration(milliseconds: 800),
    this.delay = Duration.zero,
    this.trigger,
    this.triggerKey,
    this.suspended = false,
  });

  static bool supports(String? family) => _atlasFeatured.containsKey(family);

  final String family;
  final bool walletCard, onTap, playOnMount, suspended;
  final Duration duration, delay;
  final ValueListenable<String?>? trigger;
  final String? triggerKey;

  @override
  State<CloverStationPortrait> createState() => _CloverStationPortraitState();
}

class _CloverStationPortraitState extends State<CloverStationPortrait>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static final _half = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 22),
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 8),
    TweenSequenceItem(tween: ConstantTween(1), weight: 16),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 7),
    TweenSequenceItem(tween: ConstantTween(0), weight: 47),
  ]);
  static final _shut = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 29),
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 6),
    TweenSequenceItem(tween: ConstantTween(1), weight: 5),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 8),
    TweenSequenceItem(tween: ConstantTween(0), weight: 52),
  ]);

  late final _blink =
      AnimationController(vsync: this, duration: widget.duration);
  bool _visible = false;
  bool _playedOnMount = false;
  bool _foreground = true;
  Timer? _delayed;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.trigger?.addListener(_onTrigger);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _updatePlayback();
  }

  @override
  void didUpdateWidget(covariant CloverStationPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    _blink.duration = widget.duration;
    if (oldWidget.trigger != widget.trigger) {
      oldWidget.trigger?.removeListener(_onTrigger);
      widget.trigger?.addListener(_onTrigger);
    }
    _updatePlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updatePlayback();
  }

  bool get _canPlay => _visible && _foreground && !widget.suspended;
  bool get _hasEyes =>
      !widget.walletCard ||
      _artFor(widget.family).eyesFor(widget.family, full: true) != null;

  void _updatePlayback() {
    if (!_canPlay) {
      _delayed?.cancel();
      _blink.reset();
      return;
    }
    if (widget.playOnMount && !_playedOnMount) {
      _playedOnMount = true;
      _delayed = Timer(widget.delay, _play);
    }
  }

  void _onTrigger() {
    if (widget.trigger?.value == widget.triggerKey) _play();
  }

  void _play() {
    if (_canPlay && _hasEyes) _blink.forward(from: 0);
  }

  @override
  void dispose() {
    _delayed?.cancel();
    _blink.dispose();
    widget.trigger?.removeListener(_onTrigger);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    final allowTap = widget.onTap && _visible && !widget.suspended && _hasEyes;
    final portrait = LayoutBuilder(
      builder: (context, constraints) => widget.walletCard
          ? _walletPortrait(family, constraints.maxWidth)
          : ClipRect(child: _devicePortrait(family, constraints.biggest)),
    );
    if (!allowTap) return IgnorePointer(child: portrait);
    return Semantics(
      button: true,
      label: MobileCopy.playPortraitMotion.of(context),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _play,
        child: portrait,
      ),
    );
  }

  Widget _walletPortrait(String family, double width) {
    final art = _artFor(family);
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        _CharacterPlane(
          id: family,
          art: art,
          full: true,
          frame: art.walletFrame(width),
          eyes: _visible && !widget.suspended
              ? art.eyesFor(family, full: true)
              : null,
          half: _blink.drive(_half),
          shut: _blink.drive(_shut),
          halfKey: const ValueKey('station-portrait-half'),
          shutKey: const ValueKey('station-portrait-shut'),
          artKey: ValueKey('wallet-character-$family'),
          softenLeftEdge: art.bounds.left < .02,
        ),
      ],
    );
  }

  Widget _devicePortrait(String family, Size size) {
    final featured = _atlasFeatured[family]!;
    final eyes = featured.closeEyes;
    final artSize = featured.closeSize;
    final scale = math.max(
      size.width / artSize.width,
      size.height / artSize.height,
    );
    final width = artSize.width * scale;
    final height = artSize.height * scale;
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: (size.width - width) / 2,
          width: width,
          height: height,
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: _providerFor('$family-atlas-image.webp',
                      cacheWidth: 1320),
                  fit: BoxFit.fill,
                  excludeFromSemantics: true,
                  filterQuality: FilterQuality.medium,
                ),
                if (_visible && !widget.suspended)
                  for (final (suffix, opacity) in [
                    ('half', _half),
                    ('shut', _shut),
                  ])
                    Positioned(
                      left: eyes.left * width,
                      top: eyes.top * height,
                      width: eyes.width * width,
                      height: eyes.height * height,
                      child: FadeTransition(
                        key: ValueKey('station-portrait-$suffix'),
                        opacity: _blink.drive(opacity),
                        child: Image.asset(
                          '$_assetDirectory$family-atlas-$suffix.webp',
                          fit: BoxFit.fill,
                          excludeFromSemantics: true,
                          filterQuality: FilterQuality.medium,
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
}

class _ToolPortraitMotion extends StatefulWidget {
  const _ToolPortraitMotion({
    super.key,
    required this.path,
    required this.alignment,
    required this.interval,
    required this.allowTap,
    required this.suspended,
    required this.still,
    this.pulse,
    this.pulseKey,
  });

  final String path;
  final AlignmentGeometry alignment;
  final Duration interval;
  final bool allowTap;
  final bool suspended;
  final Widget still;
  final ValueListenable<String?>? pulse;
  final String? pulseKey;

  @override
  State<_ToolPortraitMotion> createState() => _ToolPortraitMotionState();
}

class _ToolPortraitMotionState extends State<_ToolPortraitMotion>
    with WidgetsBindingObserver {
  ui.Codec? _codec;
  ui.Image? _neutral;
  ui.FrameInfo? _current, _next;
  Timer? _timer;
  bool _routeVisible = false;
  bool _foreground = true;
  bool _loading = false;
  bool _decoding = false;
  bool _failed = false;
  bool _tapPending = false;
  bool _frameDue = false;
  int _frameIndex = 0;

  bool get _active => _foreground && _routeVisible && !widget.suspended;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.pulse?.addListener(_onPulse);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    if (_routeVisible != visible) {
      _routeVisible = visible;
      _refreshSchedule();
    }
    if (!_loading) {
      _loading = true;
      unawaited(_load(DefaultAssetBundle.of(context)));
    }
  }

  @override
  void didUpdateWidget(covariant _ToolPortraitMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse != oldWidget.pulse) {
      oldWidget.pulse?.removeListener(_onPulse);
      widget.pulse?.addListener(_onPulse);
    }
    if (!widget.allowTap) _tapPending = false;
    if (oldWidget.suspended != widget.suspended ||
        (oldWidget.interval != widget.interval && _current == null)) {
      _refreshSchedule();
    }
  }

  void _onPulse() {
    if (widget.pulse?.value == widget.pulseKey) _play();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    _refreshSchedule();
  }

  Future<void> _load(AssetBundle bundle) async {
    ui.Codec? codec;
    try {
      final bytes = await bundle.load(widget.path);
      if (!mounted) return;
      codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        targetWidth: 432,
        allowUpscaling: false,
      );
      if (!mounted) return;
      if (codec.frameCount < 2) {
        throw StateError('The portrait action needs at least two frames.');
      }
      final first = await codec.getNextFrame();
      if (!mounted) {
        first.image.dispose();
        return;
      }
      _codec = codec;
      codec = null;
      setState(() => _neutral = first.image);
      unawaited(_decodeNext());
    } catch (error) {
      if (mounted) _fail(error);
    } finally {
      codec?.dispose();
    }
  }

  Future<void> _decodeNext({bool rewind = false}) async {
    final codec = _codec!;
    _decoding = true;
    try {
      // The codec wraps after its final frame. The neutral image is retained
      // separately, so skip the duplicate first frame when preparing a replay.
      if (rewind) {
        final neutral = await codec.getNextFrame();
        neutral.image.dispose();
        if (!mounted) return;
      }
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      _next = frame;
    } catch (error) {
      if (mounted) _fail(error);
      return;
    } finally {
      _decoding = false;
      if (!mounted || _failed) codec.dispose();
    }
    if (_tapPending) {
      _play();
    } else if (_frameDue) {
      _showNext();
    } else if (_current == null) {
      _refreshSchedule();
    }
  }

  void _fail(Object error) {
    debugPrint('Could not decode portrait motion ${widget.path}: $error');
    _timer?.cancel();
    _current?.image.dispose();
    _neutral?.dispose();
    setState(() {
      _current = null;
      _neutral = null;
      _failed = true;
      _codec = null;
    });
  }

  void _refreshSchedule() {
    _timer?.cancel();
    if (!_active) {
      _tapPending = false;
      if (_current == null) _frameDue = false;
      return;
    }
    if (_current != null) {
      if (_frameDue) {
        _showNext();
      } else {
        _holdFrame();
      }
    } else if (_next != null && widget.interval > Duration.zero) {
      _timer = Timer(widget.interval, _play);
    }
  }

  void _play() {
    if (!_active || _failed || _current != null) return;
    _timer?.cancel();
    if (_next == null) {
      _tapPending = true;
      return;
    }
    _tapPending = false;
    _frameDue = true;
    _showNext();
  }

  void _showNext() {
    final frame = _next;
    if (!_active || frame == null) return;
    _current?.image.dispose();
    _next = null;
    _frameDue = false;
    _frameIndex++;
    setState(() => _current = frame);
    _holdFrame();
    if (_frameIndex < _codec!.frameCount - 1) unawaited(_decodeNext());
  }

  void _holdFrame() {
    final duration = _current!.duration;
    _timer = Timer(
      duration < const Duration(milliseconds: 16)
          ? const Duration(milliseconds: 16)
          : duration,
      () {
        if (_frameIndex == _codec!.frameCount - 1) {
          _current!.image.dispose();
          setState(() => _current = null);
          _frameIndex = 0;
          unawaited(_decodeNext(rewind: true));
          _refreshSchedule();
        } else {
          _frameDue = true;
          _showNext();
        }
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.pulse?.removeListener(_onPulse);
    _timer?.cancel();
    // An in-flight native frame request releases its codec on completion.
    if (!_decoding) _codec?.dispose();
    _neutral?.dispose();
    _current?.image.dispose();
    _next?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _current?.image ?? _neutral;
    final art = frame == null
        ? widget.still
        : RawImage(
            key: ValueKey(widget.path),
            image: frame,
            fit: BoxFit.contain,
            alignment: widget.alignment,
            filterQuality: FilterQuality.medium,
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(child: RepaintBoundary(child: art)),
        if (widget.allowTap && !_failed)
          FractionallySizedBox(
            widthFactor: .7,
            alignment: Alignment.centerRight,
            child: Semantics(
              button: true,
              label: MobileCopy.playPortraitMotion.of(context),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _play,
              ),
            ),
          ),
      ],
    );
  }
}
