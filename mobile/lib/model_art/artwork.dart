part of 'model_art.dart';

ImageProvider<Object> _providerFor(String asset, {int cacheWidth = 720}) =>
    ResizeImage.resizeIfNeeded(
      cacheWidth,
      null,
      AssetImage('$_assetDirectory$asset'),
    );

// Some bundled photos have a JPEG perimeter just outside the artwork. The
// album crops that measured perimeter in the fitted photo, not in its frame.
Widget _trimGalleryBorder(Widget image, _ModelWork? work) {
  if (work == null || work.galleryBorderInset == 0) return image;
  final width = work.galleryWidth;
  final height = work.galleryHeight;
  final inset = work.galleryBorderInset;
  if (width == null || height == null) return image;
  final visibleWidth = width - 2 * inset;
  final visibleHeight = height - 2 * inset;
  return Center(
    child: AspectRatio(
      aspectRatio: visibleWidth / visibleHeight,
      child: ClipRect(
        child: Transform.scale(
          scaleX: width / visibleWidth,
          scaleY: height / visibleHeight,
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: width.toDouble(),
              height: height.toDouble(),
              child: image,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Portrait extends StatelessWidget {
  const _Portrait({
    required this.work,
    required this.size,
  });

  final _ModelWork work;
  final double size;
  static const int cacheWidth = 720;

  @override
  Widget build(BuildContext context) {
    final initials = work.name.characters.first;
    final colors = Theme.of(context).colorScheme;
    final crop = work.avatarAsset == null ? work.avatarCrop : null;
    final asset = work.avatarAsset ?? work.asset;
    return Semantics(
      image: true,
      label: MobileCopy.avatar.of(context, [work.name]),
      child: Image(
        image: _providerFor(asset, cacheWidth: cacheWidth),
        width: size,
        height: size,
        fit: BoxFit.fill,
        excludeFromSemantics: true,
        frameBuilder: (context, child, frame, synchronouslyLoaded) {
          if (frame == null) {
            return ColoredBox(
              color: colors.secondaryContainer,
              child: Center(
                child: Text(
                  initials,
                  style: TextStyle(color: colors.onSecondaryContainer),
                ),
              ),
            );
          }
          if (crop == null) return child;
          return _cropFace(child, Size.square(size), crop);
        },
        errorBuilder: (context, error, stackTrace) => _AvatarSymbol(
            Icons.broken_image_outlined,
            MobileCopy.imageUnavailable.of(context)),
      ),
    );
  }
}

Widget _cropFace(Widget image, Size viewport, _AvatarCrop crop) {
  final width = math.max(
    viewport.shortestSide / crop.widthFraction,
    math.max(viewport.width, viewport.height / crop.heightToWidth),
  );
  final height = width * crop.heightToWidth;
  final left = (viewport.width / 2 - width * crop.centerX)
      .clamp(viewport.width - width, 0.0)
      .toDouble();
  final top = (viewport.height / 2 - height * crop.centerY)
      .clamp(math.min(viewport.height - height, 0.0), 0.0)
      .toDouble();
  return Stack(
    fit: StackFit.expand,
    children: [
      Positioned(
        left: left,
        top: top,
        width: width,
        height: height,
        child: image,
      ),
    ],
  );
}

class _AvatarSymbol extends StatelessWidget {
  const _AvatarSymbol(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: FittedBox(
            child: Icon(icon, semanticLabel: label, color: colors.onSurface),
          ),
        ),
      ),
    );
  }
}

class _TerminalAvatar extends StatelessWidget {
  const _TerminalAvatar(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: MobileCopy.standInTerminalMessage.of(context, [name]),
        excludeSemantics: true,
        child: const ColoredBox(
          color: _terminalBody,
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(4),
              child: FittedBox(child: Text('>_', style: _promptStyle)),
            ),
          ),
        ),
      );
}

const _terminalBody = Color(0xff123228);
const _terminalScreen = Color(0xff092116);
const _terminalGreen = Color(0xffa8f3a7);
const _promptStyle = TextStyle(
  fontFamily: 'monospace',
  fontWeight: FontWeight.w700,
  color: _terminalGreen,
  fontSize: 24,
);

class _DutyTerminal extends StatelessWidget {
  const _DutyTerminal();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: _terminalBody,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Column(
            children: [
              ExcludeSemantics(child: _TerminalScreen()),
              SizedBox(height: 10),
              Text(
                MobileCopy.standInTerminal.of(context),
                style: TextStyle(
                  color: _terminalGreen,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
}

class _TerminalScreen extends StatelessWidget {
  const _TerminalScreen();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 124,
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: _terminalScreen,
                border: Border.all(color: _terminalGreen, width: 2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('>_', style: _promptStyle),
                ),
              ),
            ),
            const SizedBox(
              width: 12,
              height: 6,
              child: ColoredBox(color: _terminalGreen),
            ),
            Container(
              width: 66,
              height: 6,
              decoration: BoxDecoration(
                color: _terminalGreen,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      );
}

class _FullArtwork extends StatefulWidget {
  const _FullArtwork({
    required this.model,
    required this.standingHeight,
    super.key,
  });

  final _ModelWork? model;
  final double standingHeight;

  @override
  State<_FullArtwork> createState() => _FullArtworkState();
}

class _FullArtworkState extends State<_FullArtwork> {
  int _attempt = 0;

  Future<void> _retry(ImageProvider<Object> provider) async {
    await provider.evict(configuration: createLocalImageConfiguration(context));
    if (mounted) setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final asset = model?.asset ?? _defaultRobotAsset;
    final provider = _providerFor(asset);
    final standing = model?.format != _WorkFormat.avatar;
    final height = standing ? widget.standingHeight : 160.0;
    final label = model == null
        ? MobileCopy.portraitLabel.of(context, [_defaultRobotName])
        : MobileCopy.modelArtLabel.of(context, [
            model.name,
            (standing
                    ? MobileCopy.fullLengthPortrait
                    : MobileCopy.officialAvatar)
                .of(context)
          ]);
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: Colors.white,
        child: Image(
          key: ValueKey(_attempt),
          image: provider,
          width: double.infinity,
          height: height,
          fit: standing ? BoxFit.contain : BoxFit.scaleDown,
          semanticLabel: label,
          frameBuilder: (context, child, frame, synchronouslyLoaded) {
            if (frame != null) return child;
            return ColoredBox(
              color: colors.surfaceContainerHighest,
              child: SizedBox(
                height: height,
                child:
                    Center(child: Text(MobileCopy.loadingArtwork.of(context))),
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) => ColoredBox(
            color: colors.surfaceContainerHighest,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image_outlined),
                      const SizedBox(height: 8),
                      Text(MobileCopy.imageUnavailable.of(context),
                          textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () => _retry(provider),
                        child: Text(MobileCopy.retryImage.of(context)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
