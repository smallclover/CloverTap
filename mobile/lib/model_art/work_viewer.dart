part of 'model_art.dart';

class _GalleryArtFrame extends StatelessWidget {
  const _GalleryArtFrame({required this.child, this.radius = 18});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final corners = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: dark ? .30 : .11),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: colors.shadow.withValues(alpha: dark ? .24 : .10),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      // Paint the full rim over the artwork, outside the artwork's clip.
      foregroundDecoration: BoxDecoration(
        borderRadius: corners,
        border: Border.all(
          color: Color.lerp(colors.surface, colors.outline, dark ? .70 : .44)!,
        ),
      ),
      child: ClipRRect(borderRadius: corners, child: child),
    );
  }
}

class _WorkViewer extends StatefulWidget {
  const _WorkViewer({required this.work, this.unlistedName});

  final _ModelWork? work;
  final String? unlistedName;

  @override
  State<_WorkViewer> createState() => _WorkViewerState();
}

class _WorkViewerState extends State<_WorkViewer> {
  final _transform = TransformationController();
  bool _artOnly = false;
  late Offset _tap;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleView() {
    _transform.value = Matrix4.identity();
    setState(() => _artOnly = !_artOnly);
  }

  void _zoom() {
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _transform.value = Matrix4.identity();
    } else {
      _transform.value = Matrix4.diagonal3Values(2, 2, 1)
        ..setTranslationRaw(-_tap.dx, -_tap.dy, 0);
    }
  }

  void _showDetails() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        final work = widget.work?.inLocale(Localizations.localeOf(context));
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .76),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(work?.name ?? _defaultRobotName,
                      style: Theme.of(context).textTheme.headlineMedium),
                  _GalleryLore(
                      title: MobileCopy.characterProfile.of(context),
                      body: work?.profile ?? _defaultRobotProfile),
                  _GalleryLore(
                    title: MobileCopy.trivia.of(context),
                    body: work?.trivia ?? _defaultRobotTrivia,
                    source: work?.triviaSource ?? work?.gallerySource,
                  ),
                  if (work != null) ...[
                    const SizedBox(height: 12),
                    _GalleryCredit(model: work),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _caption(BuildContext context) {
    final work = widget.work;
    final unlistedName = widget.unlistedName;
    final colors = Theme.of(context).colorScheme;
    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
            header: true,
            child: Text(work?.name ?? _defaultRobotName,
                style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 34,
                    fontWeight: FontWeight.w600,
                    height: 1.12,
                    color: colors.onSurface))),
        const SizedBox(height: 4),
        Text(work?.galleryDescription ?? _defaultRobotDescription,
            style:
                TextStyle(fontSize: 13, color: colors.onSurface, height: 1.45)),
        if (work != null) ...[
          const SizedBox(height: 4),
          Text(MobileCopy.artist.of(context, [work.galleryAuthor]),
              style: TextStyle(
                  fontSize: 12, color: colors.onSurfaceVariant, height: 1.4)),
        ],
        if (work == null && unlistedName != null) ...[
          const SizedBox(height: 4),
          Text(unlistedName,
              style: TextStyle(
                  fontSize: 12, color: colors.onSurfaceVariant, height: 1.4)),
        ],
      ],
    );
    final button = OutlinedButton(
      onPressed: _showDetails,
      child: Text(MobileCopy.artworkDetails.of(context),
          textAlign: TextAlign.center),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: LayoutBuilder(builder: (context, limits) {
        if (limits.maxWidth < MediaQuery.textScalerOf(context).scale(360)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [details, const SizedBox(height: 8), button],
          );
        }
        return Row(children: [
          Expanded(child: details),
          const SizedBox(width: 12),
          button
        ]);
      }),
    );
  }

  Widget _art(BuildContext context) {
    final work = widget.work;
    final portrait = work?.format == _WorkFormat.avatar;
    final image = Image.asset(
      '$_assetDirectory${work?.galleryAsset ?? _defaultRobotAsset}',
      fit: BoxFit.contain,
      semanticLabel:
          MobileCopy.fullSize.of(context, [work?.name ?? _defaultRobotName]),
      filterQuality: FilterQuality.high,
      errorBuilder: (context, error, stack) =>
          Text(MobileCopy.imageUnavailable.of(context)),
    );
    return ColoredBox(
      color: work?.galleryPaper ?? Colors.white,
      child: GestureDetector(
        onDoubleTapDown: (details) => _tap = details.localPosition,
        onDoubleTap: _zoom,
        child: ClipRect(
          child: InteractiveViewer(
            transformationController: _transform,
            maxScale: 4,
            child: Padding(
              padding: EdgeInsets.all(_artOnly ? 0 : 8),
              child: Center(
                  child: portrait
                      ? SizedBox.square(
                          dimension: 144, child: ClipOval(child: image))
                      : _artOnly
                          ? image
                          : _trimGalleryBorder(image, work)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final art = _art(context);
    final toggle = IconButton(
      tooltip: _artOnly
          ? MobileCopy.showArtworkInformation.of(context)
          : MobileCopy.imageOnly.of(context),
      onPressed: _toggleView,
      color: _artOnly ? Colors.black87 : null,
      icon: Icon(
          _artOnly ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
    );
    return Scaffold(
      backgroundColor: _artOnly ? Colors.white : colors.surfaceContainerLow,
      appBar: _artOnly
          ? null
          : AppBar(
              backgroundColor: colors.surfaceContainerLow,
              toolbarHeight: 48,
              title: Text(MobileCopy.gallery.of(context),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface)),
              centerTitle: true,
              actions: [toggle, const SizedBox(width: 4)],
            ),
      body: SafeArea(
        child: _artOnly
            ? Stack(
                fit: StackFit.expand,
                children: [
                  art,
                  Positioned(
                      top: 4,
                      right: 6,
                      child: Material(
                          color: Colors.white.withAlpha(225),
                          shape: const CircleBorder(),
                          child: toggle)),
                ],
              )
            : LayoutBuilder(builder: (context, size) {
                final framed = Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                  child: _GalleryArtFrame(child: art),
                );
                if (size.maxWidth >= 580 && size.maxWidth > size.maxHeight) {
                  return Row(children: [
                    Expanded(
                        child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SizedBox.expand(child: framed))),
                    SizedBox(
                        width: math.min(300.0, size.maxWidth * .4),
                        child: SingleChildScrollView(child: _caption(context))),
                  ]);
                }
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: framed),
                      ConstrainedBox(
                          constraints:
                              BoxConstraints(maxHeight: size.maxHeight * .42),
                          child:
                              SingleChildScrollView(child: _caption(context))),
                    ]);
              }),
      ),
    );
  }
}
