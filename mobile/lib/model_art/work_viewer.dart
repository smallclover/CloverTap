part of 'model_art.dart';

class _WorkViewer extends StatefulWidget {
  const _WorkViewer({required this.work, this.unlistedName});

  final _ModelWork? work;
  final String? unlistedName;

  @override
  State<_WorkViewer> createState() => _WorkViewerState();
}

class _WorkViewerState extends State<_WorkViewer> {
  static const _zoomFactor = 2.0;
  static const _maxScale = 4.0;
  static const _fullscreenChannel = MethodChannel(
    'clovertap/gallery_fullscreen',
  );
  double _scale = 1;
  Offset _pan = Offset.zero;
  double _gestureScale = 1;
  Offset _gestureFocalPoint = Offset.zero;
  bool _fullscreen = false;
  bool _transparent = false;
  bool _routeIsCurrent = false;
  bool _systemBarsHidden = false;
  late bool _appIsVisible;
  late TargetPlatform _platform;
  late final AppLifecycleListener _lifecycle;

  bool get _zoomed => _scale > 1;

  // Android's first immersive-mode prompt takes focus while the viewer is
  // still visible. Showing bars on focus loss would dismiss and reopen it.
  bool _viewerCanBeVisible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _appIsVisible = _viewerCanBeVisible(state);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _appIsVisible = _viewerCanBeVisible(state);
        _updateSystemBars();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _platform = Theme.of(context).platform;
    _routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _updateSystemBars();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _routeIsCurrent = false;
    _updateSystemBars();
    super.dispose();
  }

  void _updateSystemBars() {
    final hide = _fullscreen && _routeIsCurrent && _appIsVisible;
    if (hide == _systemBarsHidden) return;
    _systemBarsHidden = hide;
    switch (_platform) {
      case TargetPlatform.android:
        unawaited(_setAndroidSystemBars(hide));
      case TargetPlatform.iOS:
        unawaited(
          SystemChrome.setEnabledSystemUIMode(
            hide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
          ),
        );
      default:
        break;
    }
  }

  Future<void> _setAndroidSystemBars(bool hide) async {
    try {
      await _fullscreenChannel.invokeMethod<void>('setFullscreen', hide);
    } on MissingPluginException {
      // A host without the Android activity still has the Flutter viewer.
    }
  }

  void _setFullscreen(bool fullscreen) {
    setState(() {
      _fullscreen = fullscreen;
      _scale = 1;
      _pan = Offset.zero;
    });
    _updateSystemBars();
  }

  void _setZoom(bool zoomed) {
    setState(() {
      _scale = zoomed ? _zoomFactor : 1;
      _pan = Offset.zero;
    });
  }

  Offset _boundedPan(Offset offset, Size stage, Size fitted, double scale) {
    final maxX = math.max(0.0, (fitted.width * scale - stage.width) / 2);
    final maxY = math.max(0.0, (fitted.height * scale - stage.height) / 2);
    return Offset(
      offset.dx.clamp(-maxX, maxX).toDouble(),
      offset.dy.clamp(-maxY, maxY).toDouble(),
    );
  }

  Widget _canvas(BuildContext context, _ModelWork? work, String name) {
    final framing = _galleryArtFrames[work?.id];
    return ColoredBox(
      color: _transparent
          ? _atlasNight
          : framing == null
              ? work?.galleryPaper ?? Colors.white
              : Colors.white,
      child: Padding(
        padding: _fullscreen
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stage = constraints.biggest;
            final layout = _GalleryArtLayout(
              work,
              stage,
              fullscreen: _fullscreen,
              character: _transparent ? _artFor(work?.id) : null,
            );
            final fitted = layout.fitted;
            final center = stage.center(Offset.zero);
            final pan = _boundedPan(_pan, stage, fitted, _scale);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () => _setZoom(!_zoomed),
              onScaleStart: (details) {
                _gestureScale = 1;
                _gestureFocalPoint = details.localFocalPoint;
              },
              onScaleUpdate: (details) {
                final gestureScale = math.max(details.scale, .0001);
                final scale = (_scale * gestureScale / _gestureScale)
                    .clamp(1.0, _maxScale)
                    .toDouble();
                final origin = _boundedPan(_pan, stage, fitted, _scale);
                final anchor = (_gestureFocalPoint - center - origin) / _scale;
                final offset =
                    details.localFocalPoint - center - anchor * scale;
                _gestureScale = gestureScale;
                _gestureFocalPoint = details.localFocalPoint;
                setState(() {
                  _scale = scale;
                  _pan = _boundedPan(offset, stage, fitted, scale);
                });
              },
              child: ClipRect(
                child: Center(
                  child: Transform.translate(
                    offset: pan,
                    child: Transform.scale(
                      scale: _scale,
                      child: SizedBox.fromSize(
                        size: fitted,
                        child: layout.artwork(context, name),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showProfile() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      constraints: const BoxConstraints(maxWidth: 430),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => _GalleryPersonalProfile(
        work: widget.work?.inLocale(Localizations.localeOf(context)),
        unlistedName: widget.unlistedName,
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final corners = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final buttonStyle = TextButton.styleFrom(
      foregroundColor: colors.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      minimumSize: const Size(44, 44),
      shape: corners,
      textStyle: theme.textTheme.labelLarge?.copyWith(fontSize: 13),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              style: buttonStyle,
              icon: const Icon(Icons.info_outline_rounded, size: 17),
              onPressed: _showProfile,
              label: Text(MobileCopy.galleryPersonalProfile.of(context)),
            ),
            TextButton.icon(
              key: const ValueKey('gallery-artwork-treatment'),
              style: buttonStyle,
              icon: Icon(
                  _transparent ? Icons.image_outlined : Icons.layers_outlined,
                  size: 17),
              onPressed: () => setState(() {
                _transparent = !_transparent;
                _scale = 1;
                _pan = Offset.zero;
              }),
              label: Text((_transparent
                      ? MobileCopy.atlasPaperArtwork
                      : MobileCopy.atlasTransparentArtwork)
                  .of(context)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final work = widget.work?.inLocale(locale);
    final displayName = _galleryDisplayName(context, work);
    final name = work?.id == 'qwen' && locale.languageCode == 'zh'
        ? '$displayName Qwen'
        : displayName;
    final colors = Theme.of(context).colorScheme;
    if (_fullscreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _setFullscreen(false);
        },
        child: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              _canvas(context, work, name),
              Positioned.fill(
                child: SafeArea(
                  minimum: const EdgeInsets.all(8),
                  child: Align(
                    alignment: AlignmentDirectional.topEnd,
                    child: IconButton.filled(
                      tooltip: MobileCopy.galleryExitFullscreen.of(context),
                      style: IconButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.black54,
                      ),
                      icon: const Icon(Icons.fullscreen_exit_rounded),
                      onPressed: () => _setFullscreen(false),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 51,
        titleSpacing: 5,
        centerTitle: false,
        title: Text(
          name,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: MobileCopy.galleryFullscreen.of(context),
            icon: const Icon(Icons.fullscreen_rounded),
            onPressed: () => _setFullscreen(true),
          ),
        ],
        shape: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _canvas(context, work, name)),
            _toolbar(context),
          ],
        ),
      ),
    );
  }
}

class _GalleryPersonalProfile extends StatelessWidget {
  const _GalleryPersonalProfile({
    required this.work,
    this.unlistedName,
    this.onClose,
    this.onOpenArtwork,
  });

  final _ModelWork? work;
  final String? unlistedName;
  final VoidCallback? onClose;
  final VoidCallback? onOpenArtwork;

  @override
  Widget build(BuildContext context) {
    final work = this.work;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = _galleryDisplayName(context, work);
    final description =
        work?.galleryDescription ?? MobileCopy.standInDescription.of(context);
    final labelStyle = TextStyle(color: colors.onSurfaceVariant);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: SingleChildScrollView(
          padding: onClose == null
              ? const EdgeInsets.fromLTRB(23, 23, 23, 22)
              : const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        (onOpenArtwork == null
                                ? MobileCopy.galleryPersonalProfile
                                : MobileCopy.atlasProfile)
                            .of(context),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (onClose case final close?)
                    TextButton(
                      onPressed: close,
                      style: TextButton.styleFrom(
                        backgroundColor: colors.primaryContainer,
                        foregroundColor: colors.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(fontSize: 12),
                        minimumSize: const Size(44, 35),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(19)),
                      ),
                      child: Text(MobileCopy.collapse.of(context)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (onClose != null) ...[
                Text(name, style: _galleryNameStyle(theme, 28)),
                const SizedBox(height: 4),
                Text(description, style: labelStyle),
              ] else
                Text('$name · $description', style: labelStyle),
              if (onOpenArtwork != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const ValueKey('gallery-open-artwork'),
                    onPressed: onOpenArtwork,
                    icon: const Icon(Icons.open_in_full_rounded, size: 17),
                    label: Text(MobileCopy.viewFullImage.of(context)),
                  ),
                ),
              if (work == null && unlistedName != null) ...[
                const SizedBox(height: 7),
                Text(unlistedName!, style: labelStyle),
              ],
              if (work != null) ...[
                const SizedBox(height: 17),
                const Divider(height: 1),
                const SizedBox(height: 15),
                Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.top,
                  columnWidths: const {
                    0: IntrinsicColumnWidth(),
                    1: FlexColumnWidth(),
                  },
                  children: [
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            end: 18,
                            bottom: 12,
                          ),
                          child: Text(
                            MobileCopy.galleryArtistLabel.of(context),
                            style: labelStyle,
                          ),
                        ),
                        Text(work.galleryAuthor),
                      ],
                    ),
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 18),
                          child: Text(
                            MobileCopy.galleryUsageLabel.of(context),
                            style: labelStyle,
                          ),
                        ),
                        Text(work.galleryUsage),
                      ],
                    ),
                  ],
                ),
              ],
              if (work != null || onClose == null) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (work == null)
                      const Spacer()
                    else
                      Flexible(
                        child: TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: () =>
                              _openSourceLink(context, work.gallerySource),
                          child:
                              Text(MobileCopy.galleryViewOriginal.of(context)),
                        ),
                      ),
                    if (onClose == null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor:
                              colors.primary.withValues(alpha: .10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(MobileCopy.close.of(context)),
                      ),
                    ],
                  ],
                ),
              ],
              ExpansionTile(
                initiallyExpanded: onOpenArtwork != null,
                tilePadding: EdgeInsets.zero,
                minTileHeight: 44,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(MobileCopy.characterProfile.of(context)),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      work?.profile ?? MobileCopy.standInProfile.of(context),
                    ),
                  ),
                  if (work?.trivia.isNotEmpty ?? true) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        MobileCopy.trivia.of(context),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        work?.trivia ?? MobileCopy.standInTrivia.of(context),
                      ),
                    ),
                  ],
                  if (work != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(
                        spacing: 6,
                        children: [
                          _SourceLink(
                            label: MobileCopy.viewSource.of(context).trim(),
                            url: work.triviaSource ?? work.gallerySource,
                            compact: true,
                          ),
                          if (work.avatarSource != null &&
                              work.avatarSource != work.gallerySource)
                            _SourceLink(
                              label: MobileCopy.officialAvatar.of(context),
                              url: work.avatarSource!,
                              compact: true,
                            ),
                          if (work.originalDesigner != null)
                            _SourceLink(
                              label: '上善无形',
                              url: work.originalDesigner!,
                              compact: true,
                            ),
                          if (work.license != null)
                            _SourceLink(
                              label: MobileCopy.licenseTerms.of(context),
                              url: work.license!,
                              compact: true,
                            ),
                          if (work.galleryNotice != work.gallerySource)
                            _SourceLink(
                              label: MobileCopy.artistStatement.of(context),
                              url: work.galleryNotice,
                              compact: true,
                            ),
                        ],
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
