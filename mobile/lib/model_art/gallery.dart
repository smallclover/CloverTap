part of 'model_art.dart';

/// Opens the character stage, optionally on a specific character.
class CloverGallery extends StatelessWidget {
  const CloverGallery({super.key, this.initialFamily});

  final String? initialFamily;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          minimum: const EdgeInsets.only(bottom: 12),
          child: CloverGalleryContent(
            initialFamily: initialFamily,
            onBack:
                Navigator.canPop(context) ? () => Navigator.pop(context) : null,
          ),
        ),
      );
}

/// The character stage with its own heading, lens selector and profile sheet.
class CloverGalleryContent extends StatelessWidget {
  const CloverGalleryContent({
    super.key,
    this.initialFamily,
    this.onBack,
    this.onFamilyChanged,
    this.backLabel,
  });

  final String? initialFamily;
  final VoidCallback? onBack;
  final ValueChanged<String>? onFamilyChanged;
  final String? backLabel;

  @override
  Widget build(BuildContext context) {
    final family = _reportedFamily(initialFamily);
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: _WithCollection(
        loading: const _CollectionLoading(),
        error: _CollectionError(family),
        builder: (context, collection) => _GalleryBody(
          collection: collection,
          initialFamily: family,
          onBack: onBack,
          onFamilyChanged: onFamilyChanged,
          backLabel: backLabel,
        ),
      ),
    );
  }
}

const _atlasGold = Color(0xfff4d7aa);
const _atlasNight = Color(0xff191729);

String _galleryDisplayName(BuildContext context, _ModelWork? work) {
  if (work?.id == 'qwen' &&
      Localizations.localeOf(context).languageCode == 'zh') {
    return '千问';
  }
  return work?.name ?? MobileCopy.standInTerminal.of(context);
}

_ModelWork _openCodeGalleryWork(BuildContext context) => _ModelWork.fromJson({
      'id': 'opencode',
      'name': 'OpenCode',
      'format': 'standing',
      'profile': MobileCopy.opencodeCharacter.of(context),
      'description': MobileCopy.opencodeCharacter.of(context),
      'trivia': '',
      'author': 'ZipZipPipe',
      'usage': MobileCopy.openCodeArtCredit.of(context),
      'source': 'https://www.bilibili.com/opus/1233069202138464289',
      'notice': 'https://www.bilibili.com/video/BV1bARXBYEZz/',
      'asset': 'tool-opencode-zipzippipe.jpg',
      'assetWidth': 768,
      'assetHeight': 1365,
      'galleryBorderInset': 3,
      'toolPortraitAsset': 'opencode-tool-portrait.png',
    }, Localizations.localeOf(context));

List<_ModelWork?> _galleryWorks(BuildContext context, _Collection collection) =>
    [
      for (final id in _characterArt.keys)
        if (id == 'terminal')
          null
        else if (id == 'opencode')
          _openCodeGalleryWork(context)
        else if (collection.byFamily(id) case final work?)
          work,
    ];

class _GalleryBody extends StatefulWidget {
  const _GalleryBody({
    required this.collection,
    required this.initialFamily,
    required this.backLabel,
    this.onBack,
    this.onFamilyChanged,
  });

  final _Collection collection;
  final String? initialFamily;
  final VoidCallback? onBack;
  final ValueChanged<String>? onFamilyChanged;
  final String? backLabel;

  @override
  State<_GalleryBody> createState() => _GalleryBodyState();
}

class _GalleryBodyState extends State<_GalleryBody>
    with TickerProviderStateMixin {
  final _railController = ScrollController(keepScrollOffset: false);
  final _tileKeys = <String?, GlobalKey>{};
  final _answers = <String?, AnimationController>{};
  Timer? _greetingTimer;
  bool _greeting = false;
  bool _full = false;
  String? _selectedId;
  String? _requestedId;
  String? _unlistedName;
  int _request = 0;
  double _swipeDistance = 0;

  AnimationController _answerFor(String? id) => _answers.putIfAbsent(
        id,
        () => AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 880),
        ),
      );

  @override
  void initState() {
    super.initState();
    _readInitialFamily();
  }

  @override
  void didUpdateWidget(covariant _GalleryBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFamily != widget.initialFamily) {
      _readInitialFamily();
    }
  }

  @override
  void dispose() {
    _greetingTimer?.cancel();
    for (final answer in _answers.values) {
      answer.dispose();
    }
    _railController.dispose();
    super.dispose();
  }

  void _readInitialFamily() {
    final family = widget.initialFamily?.trim() ?? 'gpt';
    final name = family.toLowerCase();
    final id =
        name == 'opencode' ? name : widget.collection.byFamily(family)?.id;
    final unlisted = id == null && !const ['unknown', 'terminal'].contains(name)
        ? family
        : null;
    if (_selectedId == id && _unlistedName == unlisted) return;
    _request++;
    _selectedId = _requestedId = id;
    _unlistedName = unlisted;
    _clearGreeting();
    _revealAvatar(id);
  }

  void _revealAvatar(String? id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selectedId != id) return;
      final target = _tileKeys[id]?.currentContext?.findRenderObject();
      if (target == null || !_railController.hasClients) return;
      final position = _railController.position;
      position.ensureVisible(
        target,
        alignment: .5,
      );
    });
  }

  void _clearGreeting() {
    _greetingTimer?.cancel();
    _greeting = false;
  }

  void _call() {
    _greetingTimer?.cancel();
    setState(() => _greeting = true);
    final answer = _answerFor(_selectedId);
    if (_requestedId == _selectedId &&
        !answer.isAnimating &&
        !MediaQuery.disableAnimationsOf(context)) {
      answer.forward(from: 0);
    }
    _greetingTimer = Timer(const Duration(milliseconds: 2100), () {
      if (mounted) setState(() => _greeting = false);
    });
  }

  Future<void> _show(_ModelWork? work, Size artworkViewport,
      {required bool tall}) async {
    final request = ++_request;
    _requestedId = work?.id;
    if (_selectedId == work?.id && _unlistedName == null) {
      _greetingTimer?.cancel();
      if (_greeting) setState(_clearGreeting);
      return;
    }
    final id = work?.id ?? 'terminal';
    final art = _artFor(id);
    final density = MediaQuery.devicePixelRatioOf(context);
    await Future.wait([
      for (final full in [false, true])
        precacheImage(
          art.provider(
            full: full || tall,
            pixelWidth: art
                    .galleryFrame(artworkViewport, full: full, tall: tall)
                    .width *
                density,
          ),
          context,
          onError: (_, __) {},
        ),
      if (art.eyesFor(id, full: true) != null ||
          art.eyesFor(id, full: false) != null)
        for (final eye in ['half', 'shut'])
          precacheImage(
              AssetImage('$_characterArtDirectory$id-$eye.webp'), context,
              onError: (_, __) {}),
    ]);
    if (!mounted || request != _request) return;
    setState(() {
      _clearGreeting();
      _selectedId = work?.id;
      _unlistedName = null;
    });
    _revealAvatar(work?.id);
    widget.onFamilyChanged?.call(work?.id ?? 'terminal');
  }

  void _openProfile(_ModelWork? work) {
    final unlistedName = _unlistedName;
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(23)),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      backgroundColor: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 476),
      builder: (sheetContext) => _GalleryPersonalProfile(
        work: work,
        unlistedName: unlistedName,
        onClose: () => Navigator.pop(sheetContext),
        onOpenArtwork: () {
          Navigator.pop(sheetContext);
          _openGalleryArtwork(context, work, unlistedName: unlistedName);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final openCode = _openCodeGalleryWork(context);
    _ModelWork? findWork(String? id) =>
        id == 'opencode' ? openCode : widget.collection.byFamily(id);
    final model = findWork(_selectedId);
    final works = _galleryWorks(context, widget.collection);
    return LayoutBuilder(
      builder: (context, constraints) {
        final split =
            constraints.maxWidth >= 580 && constraints.maxHeight < 500;
        final width = math.min(constraints.maxWidth, split ? 720.0 : 476.0);
        final compact = width <= 345;
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        final name = _galleryDisplayName(context, model);
        final scene = LayoutBuilder(builder: (context, sceneConstraints) {
          final artLeft = compact ? 57.0 : 62.0;
          final stageSize = sceneConstraints.biggest;
          final tall = !split && stageSize.height > stageSize.width * 1.2;
          final artworkViewport = Size(
            math.max(0.0, stageSize.width - artLeft),
            stageSize.height,
          );
          final stage = Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                left: artLeft,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _swipeDistance = 0,
                  onHorizontalDragUpdate: (details) =>
                      _swipeDistance += details.primaryDelta ?? 0,
                  onHorizontalDragEnd: (_) {
                    if (_swipeDistance.abs() <= 45) return;
                    final index =
                        works.indexWhere((work) => work?.id == _requestedId);
                    final next =
                        (index + (_swipeDistance < 0 ? 1 : -1)) % works.length;
                    _show(works[next], artworkViewport, tall: tall);
                  },
                  child: AnimatedSwitcher(
                    key: const ValueKey('gallery-hero'),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    switchInCurve: const Cubic(0, 0, .58, 1),
                    switchOutCurve: const Cubic(.42, 0, 1, 1),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [...previous, if (current != null) current],
                    ),
                    child: _GalleryHero(
                      key: ValueKey(model?.id ?? 'terminal'),
                      work: model,
                      name: name,
                      full: _full,
                      tall: tall,
                      answer: _answerFor(model?.id),
                    ),
                  ),
                ),
              ),
              if (!tall || _full)
                const Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 30,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00191729), _atlasNight],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                bottom: 0,
                left: compact ? 9 : 11,
                width: 50,
                child: Center(
                  child: FractionallySizedBox(
                    heightFactor: .76,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 247),
                        child: _GalleryRail(
                          key: const ValueKey('gallery-catalog'),
                          works: works,
                          controller: _railController,
                          tileKeys: _tileKeys,
                          selectedId: _selectedId,
                          onSelect: (work) =>
                              _show(work, artworkViewport, tall: tall),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_greeting)
                Positioned(
                  bottom: 8,
                  right: 16,
                  left: 68,
                  child: _GalleryGreeting(workId: model?.id),
                ),
            ],
          );
          return DecoratedBox(
            key: const ValueKey('gallery-stage'),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xff282444),
                  Color(0xff2d2547),
                  _atlasNight,
                ],
                begin: Alignment(-.17, -1),
                end: Alignment(.17, 1),
                stops: [0, .64, 1],
              ),
            ),
            child: CustomPaint(
              painter: _AtlasBackdrop(
                full: _full,
                glow: _artFor(model?.id).glow,
              ),
              child: ClipRect(child: stage),
            ),
          );
        });
        final caption = _GalleryCaption(
          name: name,
          description: _unlistedName ??
              model?.galleryDescription ??
              MobileCopy.standInDescription.of(context),
          onCall: _call,
          onProfile: () => _openProfile(model),
        );
        final heading = _GalleryHeading(
          full: _full,
          onBack: widget.onBack,
          backLabel: widget.backLabel,
          onLens: (full) => setState(() => _full = full),
        );
        return Center(
          child: SizedBox(
            width: width,
            height: constraints.hasBoundedHeight ? constraints.maxHeight : null,
            child: SingleChildScrollView(
              primary: false,
              child: split
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heading,
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: SizedBox(
                                height:
                                    math.max(165, constraints.maxHeight - 72),
                                child: scene,
                              ),
                            ),
                            Expanded(flex: 2, child: caption),
                          ],
                        ),
                      ],
                    )
                  : PortraitStageLayout(
                      viewportHeight: constraints.hasBoundedHeight
                          ? constraints.maxHeight
                          : 0,
                      minimumStageHeight: (width * .82).clamp(260, 385),
                      heading: heading,
                      stage: scene,
                      controls: caption,
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _GalleryGreeting extends StatelessWidget {
  const _GalleryGreeting({required this.workId});

  final String? workId;

  @override
  Widget build(BuildContext context) {
    final reply = switch (workId) {
      'gpt' => MobileCopy.atlasGptGreeting,
      'claude' => MobileCopy.atlasClaudeGreeting,
      'qwen' => MobileCopy.atlasQwenGreeting,
      _ => MobileCopy.atlasGreeting,
    };
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(14),
              bottomLeft: Radius.circular(14),
              bottomRight: Radius.circular(4),
            ),
            border: Border.all(color: const Color(0xff9e8599)),
            color: const Color(0xf5251e36),
            boxShadow: const [
              BoxShadow(
                color: Color(0x4012101c),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Text(
              reply.of(context),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: const Color(0xffffebd3),
                    fontSize: 13,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryHeading extends StatelessWidget {
  const _GalleryHeading({
    required this.full,
    required this.onBack,
    required this.backLabel,
    required this.onLens,
  });

  final bool full;
  final VoidCallback? onBack;
  final String? backLabel;
  final ValueChanged<bool> onLens;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final inset = cloverPageInset(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14);
    final compactTitle =
        MediaQuery.sizeOf(context).width <= 345 && textScale <= 15;
    final title = Row(
      children: [
        if (onBack != null)
          IconButton(
            tooltip: backLabel ?? MobileCopy.back.of(context),
            color: colors.primary,
            onPressed: onBack,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.chevron_left_rounded, size: 25),
          ),
        if (onBack != null) const SizedBox(width: 6),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              MobileCopy.gallery.of(context),
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: compactTitle ? 20 : 22,
                height: 1.25,
                letterSpacing: -.66,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
    final lenses = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.outlineVariant),
        color: Color.lerp(
            theme.scaffoldBackgroundColor, colors.outlineVariant, .55),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: _lens(context, false, MobileCopy.atlasCloseUp)),
            Flexible(child: _lens(context, true, MobileCopy.atlasFullBody)),
          ],
        ),
      ),
    );
    return Padding(
      padding:
          EdgeInsets.fromLTRB(onBack == null ? inset : inset - 8, 6, inset, 6),
      child: textScale < 22
          ? Row(children: [
              Expanded(child: title),
              const SizedBox(width: 4),
              Flexible(
                  child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: lenses,
              )),
            ])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                Align(alignment: AlignmentDirectional.centerEnd, child: lenses),
              ],
            ),
    );
  }

  Widget _lens(BuildContext context, bool value, MobileCopy label) {
    final selected = value == full;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      selected: selected,
      child: TextButton(
        key: ValueKey(value ? 'gallery-lens-full' : 'gallery-lens-close'),
        onPressed: () => onLens(value),
        style: TextButton.styleFrom(
          backgroundColor: selected ? colors.surface : Colors.transparent,
          foregroundColor: selected ? colors.primary : colors.onSurfaceVariant,
          minimumSize: const Size(47, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
          textStyle: theme.textTheme.labelLarge?.copyWith(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(label.of(context), textAlign: TextAlign.center),
      ),
    );
  }
}

class _GalleryCaption extends StatelessWidget {
  const _GalleryCaption({
    required this.name,
    required this.description,
    required this.onCall,
    required this.onProfile,
  });

  final String name;
  final String description;
  final VoidCallback onCall;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final inset = cloverPageInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      name,
                      style: _galleryNameStyle(theme, 36),
                    ),
                    const SizedBox(height: 4),
                    Text(description,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.45,
                            fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('gallery-call'),
                onPressed: onCall,
                style: OutlinedButton.styleFrom(
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.primary,
                  side: BorderSide(color: colors.outlineVariant),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  minimumSize: const Size(44, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                  textStyle: theme.textTheme.labelLarge
                      ?.copyWith(fontSize: 13, fontWeight: FontWeight.w400),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size.square(9),
                      painter: _CallSparkle(colors.primary),
                    ),
                    const SizedBox(width: 4),
                    Flexible(child: Text(MobileCopy.atlasCall.of(context))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.outlineVariant),
          InkWell(
            key: const ValueKey('gallery-profile'),
            onTap: onProfile,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                      child: Text(
                    MobileCopy.atlasProfile.of(context),
                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
                  )),
                  Icon(Icons.chevron_right,
                      size: 20, color: colors.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the collection directly from the device home menu.
void openCloverCardAlbum(BuildContext context) {
  Navigator.of(context)
      .push<void>(cardAlbumRoute(context, const _CardAlbumPage()));
}

class _CardAlbumPage extends StatelessWidget {
  const _CardAlbumPage();

  @override
  Widget build(BuildContext context) => _WithCollection(
        loading: Scaffold(appBar: AppBar(), body: const _CollectionLoading()),
        error: Scaffold(appBar: AppBar(), body: const _CollectionError(null)),
        builder: (context, collection) => CardAlbum(characters: [
          for (final work in _galleryWorks(context, collection))
            CardAlbumCharacter(
              id: work?.id ?? 'terminal',
              name: _galleryDisplayName(context, work),
              description: work?.galleryDescription ??
                  MobileCopy.standInProfile.of(context),
              artist: work?.galleryAuthor ?? 'CloverTap',
              usage: work?.id == 'opencode'
                  ? MobileCopy.cardAlbumOpenCodeCredit.of(context)
                  : work?.galleryUsage ??
                      MobileCopy.cardAlbumTerminalCredit.of(context),
              source: work?.gallerySource,
              notice: work?.galleryNotice,
            ),
        ]),
      );
}

class _CallSparkle extends CustomPainter {
  const _CallSparkle(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(4.5, .75)
      ..quadraticBezierTo(5.15, 3.85, 8.25, 4.5)
      ..quadraticBezierTo(5.15, 5.15, 4.5, 8.25)
      ..quadraticBezierTo(3.85, 5.15, .75, 4.5)
      ..quadraticBezierTo(3.85, 3.85, 4.5, .75)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
  }

  @override
  bool shouldRepaint(_CallSparkle oldDelegate) => oldDelegate.color != color;
}

TextStyle? _galleryNameStyle(ThemeData theme, double size) =>
    theme.textTheme.headlineMedium?.copyWith(
      fontFamily: 'Georgia',
      fontFamilyFallback: [
        'Songti SC',
        'Noto Serif CJK SC',
        'SimSun',
        'serif',
        ...?theme.textTheme.bodyMedium?.fontFamilyFallback,
      ],
      fontSize: size,
      height: 1.05,
      letterSpacing: -.04 * size,
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w600,
    );

void _openGalleryArtwork(
  BuildContext context,
  _ModelWork? work, {
  String? unlistedName,
}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => _WorkViewer(
        work: work?.inLocale(Localizations.localeOf(context)),
        unlistedName: unlistedName,
      ),
    ),
  );
}
