part of 'model_art.dart';

class _GalleryArtFraming {
  const _GalleryArtFraming(
      {required this.sheetSize, required this.figureBounds});

  final Size sheetSize;
  final Rect figureBounds;
}

// Landmarks in original asset pixels. Each box includes the full silhouette,
// including accessories and soft edges.
const _galleryArtFrames = {
  'qwen': _GalleryArtFraming(
    sheetSize: Size(1228, 2200),
    figureBounds: Rect.fromLTRB(70, 58, 1174, 2177),
  ),
  'gpt': _GalleryArtFraming(
    sheetSize: Size(1536, 2752),
    figureBounds: Rect.fromLTRB(41, 15, 1527, 2732),
  ),
  'claude': _GalleryArtFraming(
    sheetSize: Size(1536, 2752),
    figureBounds: Rect.fromLTRB(46, 21, 1533, 2752),
  ),
  'gemini': _GalleryArtFraming(
    sheetSize: Size(1228, 2200),
    figureBounds: Rect.fromLTRB(11, 82, 1217, 2104),
  ),
  'glm': _GalleryArtFraming(
    sheetSize: Size(1152, 2048),
    figureBounds: Rect.fromLTRB(82, 69, 1117, 2002),
  ),
  'deepseek': _GalleryArtFraming(
    sheetSize: Size(1152, 2048),
    figureBounds: Rect.fromLTRB(34, 33, 1150, 2047),
  ),
};

final _widestGalleryFigure = _galleryArtFrames.values.fold(0.0, (max, frame) {
  final bounds = frame.figureBounds;
  return math.max(max, bounds.width / bounds.height);
});

/// Fits the same figure in the gallery card and artwork viewer.
class _GalleryArtLayout {
  _GalleryArtLayout(_ModelWork? work, Size stage,
      {bool fullscreen = false, this.character})
      : work = work,
        _frame = character == null ? _galleryArtFrames[work?.id] : null {
    final sheetSize = character?.fullSize ??
        _frame?.sheetSize ??
        (work == null
            ? const Size(1024, 1536)
            : Size(
                work.galleryWidth?.toDouble() ?? 1,
                work.galleryHeight?.toDouble() ?? 1,
              ));
    final bounds = _frame?.figureBounds ?? (Offset.zero & sheetSize);
    final ratio = _portrait ? 1.0 : bounds.width / bounds.height;
    final sizingRatio =
        _frame == null || fullscreen ? ratio : _widestGalleryFigure;
    final maximumHeight = math.min(
      stage.height * (fullscreen ? 1 : .985),
      stage.width / sizingRatio,
    );
    final height = _portrait && !fullscreen
        ? math.min(144.0, maximumHeight)
        : maximumHeight;
    fitted = Size(height * ratio, height);
  }

  final _ModelWork? work;
  final _CharacterArt? character;
  final _GalleryArtFraming? _frame;
  late final Size fitted;

  bool get _portrait => character == null && work?.format == _WorkFormat.avatar;

  Widget artwork(BuildContext context, String name, {Key? imageKey}) {
    final frame = _frame;
    final character = this.character;
    final image = Image.asset(
      character == null
          ? '$_assetDirectory${work?.galleryAsset ?? _defaultRobotAsset}'
          : '$_characterArtDirectory${character.fullAsset}',
      key: imageKey,
      fit: frame == null ? BoxFit.contain : BoxFit.fill,
      semanticLabel: MobileCopy.fullSize.of(context, [name]),
      filterQuality: FilterQuality.high,
      errorBuilder: (context, error, stack) => Center(
        child: Text(
          MobileCopy.imageUnavailable.of(context),
          style: const TextStyle(color: Colors.black87),
        ),
      ),
    );
    if (character != null) return image;
    if (frame == null) {
      return _portrait
          ? ClipOval(child: image)
          : _trimGalleryBorder(image, work);
    }
    final bounds = frame.figureBounds;
    final sheetSize = frame.sheetSize;
    final scale = fitted.height / bounds.height;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: -bounds.left * scale,
          top: -bounds.top * scale,
          width: sheetSize.width * scale,
          height: sheetSize.height * scale,
          child: image,
        ),
      ],
    );
  }
}
