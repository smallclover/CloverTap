part of 'model_art.dart';

const _characterArtDirectory = 'assets/character_art/';

_CharacterArt _artFor(String? id) =>
    _characterArt[id] ?? _characterArt['terminal']!;

class _CharacterArt {
  const _CharacterArt({
    required this.fullAsset,
    required this.fullSize,
    required this.closeAsset,
    required this.closeSize,
    required this.avatarAsset,
    required this.bounds,
    required this.glow,
    required this.walletEye,
    required this.walletWidth,
    required this.walletEyeLine,
    this.closeEyes,
    this.fullEyes,
  });

  final String fullAsset, closeAsset, avatarAsset;
  final Size fullSize, closeSize;
  final Rect bounds;
  final Color glow;
  final Offset walletEye;
  final double walletWidth, walletEyeLine;
  final Rect? closeEyes, fullEyes;

  Rect? eyesFor(String id, {required bool full}) => full
      ? fullEyes ?? _calibratedEyes[id]?.full
      : closeEyes ?? _calibratedEyes[id]?.close;

  ImageProvider<Object> provider(
      {required bool full, required double pixelWidth}) {
    final asset =
        AssetImage('$_characterArtDirectory${full ? fullAsset : closeAsset}');
    // Close-ups already use a tightly cropped asset. Keep enough source pixels
    // for the actual stage or wallet density when decoding a full figure.
    final sourceWidth = fullSize.width.toInt();
    final width = pixelWidth.ceil().clamp(1, sourceWidth);
    return full && width < sourceWidth
        ? ResizeImage.resizeIfNeeded(width, null, asset)
        : asset;
  }

  Rect galleryFrame(Size stage, {required bool full, required bool tall}) {
    if (!full) {
      if (tall) {
        final height = stage.height * 1.72 / bounds.height;
        final width = height * fullSize.aspectRatio;
        return Rect.fromLTWH(
          stage.width * .5 - bounds.center.dx * width,
          stage.height * .035 - bounds.top * height,
          width,
          height,
        );
      }
      final width = stage.height * closeSize.aspectRatio;
      return Rect.fromLTWH((stage.width - width) / 2, 0, width, stage.height);
    }
    final fieldHeight = stage.height * .96;
    final width = math.min(
      stage.width * .94 / bounds.width,
      fieldHeight * .95 * fullSize.aspectRatio / bounds.height,
    );
    final height = width / fullSize.aspectRatio;
    return Rect.fromLTWH(
      stage.width * .5 - bounds.center.dx * width,
      stage.height * .01 + fieldHeight * .51 - bounds.center.dy * height,
      width,
      height,
    );
  }

  Rect walletFrame(double viewportWidth) {
    final height = walletWidth / fullSize.aspectRatio;
    return Rect.fromLTWH(
      viewportWidth * .53 - walletEye.dx * walletWidth,
      walletEyeLine - walletEye.dy * height,
      walletWidth,
      height,
    );
  }
}

class _CharacterPlane extends StatelessWidget {
  const _CharacterPlane({
    required this.id,
    required this.art,
    required this.full,
    required this.frame,
    required this.eyes,
    required this.half,
    required this.shut,
    required this.halfKey,
    required this.shutKey,
    this.artKey,
    this.label,
    this.softenLeftEdge = false,
  });

  final String id;
  final _CharacterArt art;
  final bool full;
  final Rect frame;
  final Rect? eyes;
  final Animation<double> half, shut;
  final Key halfKey, shutKey;
  final Key? artKey;
  final String? label;
  final bool softenLeftEdge;

  @override
  Widget build(BuildContext context) {
    final eyes = this.eyes;
    final usesCels = _calibratedEyes.containsKey(id);
    final portrait = RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(
            key: artKey,
            image: art.provider(
              full: full,
              pixelWidth: frame.width * MediaQuery.devicePixelRatioOf(context),
            ),
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
            semanticLabel: label,
            excludeFromSemantics: label == null,
          ),
          if (eyes != null)
            for (final (suffix, opacity, key) in [
              ('half', half, halfKey),
              ('shut', shut, shutKey),
            ])
              Positioned(
                left: eyes.left * frame.width,
                top: eyes.top * frame.height,
                width: eyes.width * frame.width,
                height: eyes.height * frame.height,
                child: FadeTransition(
                  key: key,
                  opacity: usesCels ? opacity.drive(_celVisibility) : opacity,
                  child: Image.asset(
                    '$_characterArtDirectory$id-$suffix.webp',
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
        ],
      ),
    );
    return Positioned.fromRect(
      rect: frame,
      child: softenLeftEdge
          ? ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: const [Colors.transparent, Colors.white],
                stops: [0, (16 / bounds.width).clamp(0.0, 1.0)],
              ).createShader(bounds),
              child: portrait,
            )
          : portrait,
    );
  }
}

// These cels replace the original eye pixels. Briefly blending a cel with
// the still would show two sets of lashes.
final _celVisibility = CurveTween(curve: const _BlinkCelCurve());

class _BlinkCelCurve extends Curve {
  const _BlinkCelCurve();

  @override
  double transformInternal(double t) => t < .5 ? 0 : 1;
}
