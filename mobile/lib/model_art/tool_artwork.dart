part of 'model_art.dart';

/// Transparent, decorative illustration for a tool detail header.
/// Place this behind the header's text and controls in a bounded area.
class CloverToolBackdrop extends StatelessWidget {
  const CloverToolBackdrop({
    super.key,
    required this.toolId,
    this.alignment = Alignment.bottomRight,
    this.fallbackToTerminal = false,
    this.deviceBanner = false,
    this.softenWalletCrop = false,
    this.animatePortrait = false,
    this.animateCodex = false,
  });

  final String toolId;
  final AlignmentGeometry alignment;
  final bool fallbackToTerminal;

  /// Use the upper-body cutouts for the device home, where art overlays a gradient.
  final bool deviceBanner;
  final bool softenWalletCrop;
  final bool animatePortrait;
  final bool animateCodex;

  @override
  Widget build(BuildContext context) {
    final family = cloverToolModelFamily(toolId);
    final animate = (animatePortrait || (animateCodex && family == 'gpt')) &&
        !MediaQuery.disableAnimationsOf(context);
    const empty = SizedBox.shrink();
    final fallback = fallbackToTerminal
        ? _ToolPortraitImage(
            asset: deviceBanner
                ? 'terminal-device-portrait.webp'
                : _defaultRobotAsset,
            idleAsset: animate && !deviceBanner
                ? 'terminal-tool-idle.webp'
                : null,
            alignment: alignment,
          )
        : empty;
    if (deviceBanner && family == 'doubao') {
      return IgnorePointer(
        child: _ToolPortraitImage(
          asset: 'doubao-device-portrait.webp',
          alignment: alignment,
        ),
      );
    }
    return IgnorePointer(
      child: family == null
          ? isOpenCodeTool(toolId)
              ? _ToolPortraitImage(
                  asset: cloverOpenCodePortrait,
                  idleAsset: animate ? 'opencode-tool-idle.webp' : null,
                  alignment: alignment,
                )
              : fallback
          : _WithCollection(
              loading: empty,
              error: fallback,
              builder: (context, collection) {
                final work = collection.byFamily(family);
                if (work == null) return fallback;
                final portrait =
                    _familyPortrait(work, alignment, animate: animate);
                if (!softenWalletCrop || family != 'grok') return portrait;
                // Grok's cropped axe meets the left edge of the shipped image.
                // Fit the mask to the image, including when the viewport
                // letterboxes it, so the opaque seam is never inside the card.
                return Align(
                  alignment: alignment,
                  child: AspectRatio(
                    aspectRatio: 820 / 698,
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        colors: [Color(0x00ffffff), Colors.white],
                        stops: [0, .15],
                      ).createShader(bounds),
                      child: portrait,
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Offline artwork for an Agent tool, selected by tool ID.
class CloverToolArtwork extends StatelessWidget {
  const CloverToolArtwork({
    super.key,
    required this.toolId,
    this.compact = true,
  });

  final String toolId;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final family = cloverToolModelFamily(toolId);
    final openCode = isOpenCodeTool(toolId);
    if (!compact) {
      if (family != null) return _FamilyToolArtwork(family: family);
      return openCode ? const _OpenCodeProfile() : const _DutyTerminal();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 160,
          constraints.hasBoundedHeight ? constraints.maxHeight : 94,
        );
        return SizedBox.fromSize(
          size: viewport,
          child: family != null
              ? _FamilyToolArtwork(family: family, viewport: viewport)
              : openCode
                  ? _ToolCardPortrait(
                      asset: cloverOpenCodePortrait,
                      semanticLabel: MobileCopy.opencodeCharacter.of(context),
                    )
                  : const _ToolArtworkPlaceholder(),
        );
      },
    );
  }
}

class _FamilyToolArtwork extends StatelessWidget {
  const _FamilyToolArtwork({required this.family, this.viewport});

  final String family;
  final Size? viewport;

  @override
  Widget build(BuildContext context) {
    final viewport = this.viewport;
    final Widget fallback = viewport == null
        ? const _DutyTerminal()
        : const _ToolArtworkPlaceholder();
    return _WithCollection(
      loading:
          viewport == null ? const _CollectionLoading() : const _FaceLoading(),
      error: fallback,
      builder: (context, collection) {
        final work = collection.byFamily(family);
        if (work == null) return fallback;
        if (viewport == null)
          return _ProfileCard(model: work, toolDetail: true);
        final caption = '${work.name} · ${work.description}';
        return _ToolCardInsets(
          child: _familyPortrait(work, Alignment.bottomCenter, label: caption),
        );
      },
    );
  }
}

Widget _familyPortrait(
  _ModelWork work,
  AlignmentGeometry alignment, {
  String? label,
  bool animate = false,
}) {
  final idle = animate ? work.toolIdleAsset : null;
  final portrait = work.toolPortraitAsset;
  if (portrait != null) {
    return _ToolPortraitImage(
      asset: portrait,
      idleAsset: idle,
      alignment: alignment,
      semanticLabel: label,
    );
  }
  final avatar = work.avatarAsset;
  if (avatar != null) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SizedBox.square(
          dimension: 72,
          child: _ToolPortraitImage(
            asset: avatar,
            idleAsset: idle,
            alignment: Alignment.center,
            semanticLabel: label == null ? null : MobileCopy.avatar.format([work.name]),
          ),
        ),
      ),
    );
  }
  return label == null
      ? const SizedBox.shrink()
      : const _ToolArtworkPlaceholder();
}

class _ToolCardPortrait extends StatelessWidget {
  const _ToolCardPortrait({required this.asset, required this.semanticLabel});

  final String asset;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => _ToolCardInsets(
        child: _ToolPortraitImage(
          asset: asset,
          semanticLabel: semanticLabel,
          alignment: Alignment.bottomCenter,
        ),
      );
}

class _ToolCardInsets extends StatelessWidget {
  const _ToolCardInsets({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding:
              EdgeInsets.only(top: math.min(8, constraints.maxHeight * .08)),
          child: child,
        ),
      );
}

class _ToolPortraitImage extends StatelessWidget {
  const _ToolPortraitImage({
    required this.asset,
    required this.alignment,
    this.semanticLabel,
    this.idleAsset,
  });

  final String asset;
  final AlignmentGeometry alignment;
  final String? semanticLabel;
  final String? idleAsset;

  @override
  Widget build(BuildContext context) {
    final still = Image.asset(
      '$_assetDirectory$asset',
      fit: BoxFit.contain,
      alignment: alignment,
      semanticLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stackTrace) => semanticLabel == null
          ? const SizedBox.shrink()
          : const _ToolArtworkPlaceholder(),
    );
    final idle = idleAsset;
    if (idle == null) return still;
    return Image.asset(
      '$_assetDirectory$idle',
      fit: BoxFit.contain,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: semanticLabel == null,
      semanticLabel: semanticLabel,
      frameBuilder: (context, child, frame, synchronouslyLoaded) =>
          frame == null ? still : child,
      errorBuilder: (context, error, stackTrace) => still,
    );
  }
}

class _FaceLoading extends StatelessWidget {
  const _FaceLoading();

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);
}

class _OpenCodeProfile extends StatelessWidget {
  const _OpenCodeProfile();

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: Colors.white,
              child: Image.asset(
                '${_assetDirectory}tool-opencode-zipzippipe.jpg',
                height: 280,
                fit: BoxFit.contain,
                semanticLabel: MobileCopy.fullLengthOpencodeCharacterPortrait.of(context),
                errorBuilder: (context, error, stackTrace) => SizedBox(
                  height: 120,
                  child: Center(child: Text(MobileCopy.imageUnavailable.of(context))),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    MobileCopy.opencodeCharacter.of(context),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                   Text(MobileCopy.artistZipzippipe.of(context)),
                  Text(
                    MobileCopy.openCodeArtCredit.of(context),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      _SourceLink(
                        label: MobileCopy.originalPost.of(context),
                        url: Uri.parse(
                          'https://www.bilibili.com/opus/1233069202138464289',
                        ),
                      ),
                      _SourceLink(
                        label: MobileCopy.artistStatement.of(context),
                        url: Uri.parse(
                          'https://www.bilibili.com/video/BV1bARXBYEZz/',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _ToolArtworkPlaceholder extends StatelessWidget {
  const _ToolArtworkPlaceholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _terminalBody,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(8),
            child: FittedBox(
              child: Icon(
                Icons.terminal_rounded,
                size: 34,
                color: _terminalGreen,
                semanticLabel: MobileCopy.toolTerminal.of(context),
              ),
            ),
          ),
        ),
      );
}
