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
    this.walletCard = false,
    this.softenWalletCrop = false,
    this.animatePortrait = false,
    this.animateCodex = false,
    this.portraitMotion = (seconds: 3, onTap: true),
    this.portraitDelay = Duration.zero,
    this.portraitPulse,
    this.portraitPulseKey,
    this.suspendPortraitMotion = false,
  });

  final String toolId;
  final AlignmentGeometry alignment;
  final bool fallbackToTerminal;

  /// Use the upper-body cutouts for the device home, where art overlays a gradient.
  final bool deviceBanner;
  final bool walletCard;
  final bool softenWalletCrop;
  final bool animatePortrait;
  final bool animateCodex;
  final ({int seconds, bool onTap}) portraitMotion;
  final Duration portraitDelay;
  final ValueListenable<String?>? portraitPulse;
  final String? portraitPulseKey;
  final bool suspendPortraitMotion;

  @override
  Widget build(BuildContext context) {
    final family = cloverToolModelFamily(toolId);
    if (walletCard) {
      final role = family ?? (isOpenCodeTool(toolId) ? 'opencode' : 'terminal');
      return CloverStationPortrait(
        key: ValueKey(role),
        family: role,
        walletCard: true,
        onTap: portraitMotion.onTap,
        trigger: portraitPulse,
        triggerKey: portraitPulseKey,
        suspended: suspendPortraitMotion,
      );
    }
    if (family != null &&
        (deviceBanner || softenWalletCrop || portraitPulse != null) &&
        CloverStationPortrait.supports(family)) {
      return CloverStationPortrait(
        key: ValueKey(family),
        family: family,
        onTap: !deviceBanner && portraitMotion.onTap,
        playOnMount: deviceBanner,
        duration: Duration(milliseconds: deviceBanner ? 1150 : 800),
        delay: portraitDelay,
        trigger: portraitPulse,
        triggerKey: portraitPulseKey,
        suspended: suspendPortraitMotion,
      );
    }
    final animate = !deviceBanner &&
        (animatePortrait || (animateCodex && family == 'gpt')) &&
        !MediaQuery.disableAnimationsOf(context) &&
        (portraitMotion.seconds > 0 || portraitMotion.onTap);
    final fallback = fallbackToTerminal
        ? _ToolPortraitImage(
            asset: deviceBanner || softenWalletCrop
                ? 'terminal-device-portrait.webp'
                : _defaultRobotAsset,
            idleAsset: animate && softenWalletCrop && family == null
                ? 'terminal-tool-idle.webp'
                : null,
            alignment: alignment,
            motion: portraitMotion,
            pulse: portraitPulse,
            pulseKey: portraitPulseKey,
            suspendMotion: suspendPortraitMotion,
          )
        : const SizedBox.shrink();
    if (deviceBanner && family == 'doubao') {
      return IgnorePointer(
        child: _ToolPortraitImage(
          asset: 'doubao-device-portrait.webp',
          alignment: alignment,
        ),
      );
    }
    if (family == null) {
      if (!isOpenCodeTool(toolId)) return fallback;
      return _ToolPortraitImage(
        asset: cloverOpenCodePortrait,
        idleAsset: animate ? 'opencode-tool-idle.webp' : null,
        alignment: alignment,
        motion: portraitMotion,
        pulse: portraitPulse,
        pulseKey: portraitPulseKey,
        suspendMotion: suspendPortraitMotion,
      );
    }
    return _WithCollection(
      loading: fallback,
      error: fallback,
      builder: (context, collection) {
        final work = collection.byFamily(family);
        if (work == null ||
            (work.toolPortraitAsset == null && work.avatarAsset == null)) {
          return fallback;
        }
        final portrait = _familyPortrait(
          work,
          alignment,
          motion: animate ? portraitMotion : null,
          pulse: portraitPulse,
          pulseKey: portraitPulseKey,
          suspendMotion: suspendPortraitMotion,
        );
        if (!softenWalletCrop || family != 'grok') return portrait;
        // Fit the fade to the image so the cropped axe does not leave
        // a hard left edge when the portrait is letterboxed.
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
  ({int seconds, bool onTap})? motion,
  ValueListenable<String?>? pulse,
  String? pulseKey,
  bool suspendMotion = false,
}) {
  final idle = motion != null ? work.toolIdleAsset : null;
  final portrait = work.toolPortraitAsset;
  if (portrait != null) {
    return _ToolPortraitImage(
      asset: portrait,
      idleAsset: idle,
      alignment: alignment,
      semanticLabel: label,
      motion: motion,
      pulse: pulse,
      pulseKey: pulseKey,
      suspendMotion: suspendMotion,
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
            semanticLabel:
                label == null ? null : MobileCopy.avatar.format([work.name]),
            motion: motion,
            pulse: pulse,
            pulseKey: pulseKey,
            suspendMotion: suspendMotion,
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
    this.motion,
    this.pulse,
    this.pulseKey,
    this.suspendMotion = false,
  });

  final String asset;
  final AlignmentGeometry alignment;
  final String? semanticLabel;
  final String? idleAsset;
  final ({int seconds, bool onTap})? motion;
  final ValueListenable<String?>? pulse;
  final String? pulseKey;
  final bool suspendMotion;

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
    final motion = this.motion;
    if (idle == null || motion == null) return IgnorePointer(child: still);
    return _ToolPortraitMotion(
      key: ValueKey(idle),
      path: '$_assetDirectory$idle',
      alignment: alignment,
      interval:
          pulse == null ? Duration(seconds: motion.seconds) : Duration.zero,
      allowTap: motion.onTap,
      suspended: suspendMotion,
      pulse: pulse,
      pulseKey: pulseKey,
      still: still,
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
                semanticLabel:
                    MobileCopy.fullLengthOpencodeCharacterPortrait.of(context),
                errorBuilder: (context, error, stackTrace) => SizedBox(
                  height: 120,
                  child: Center(
                      child: Text(MobileCopy.imageUnavailable.of(context))),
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
