part of 'model_art.dart';

/// Transparent, decorative illustration for a tool detail header.
/// Place this behind the header's text and controls in a bounded area.
class CloverToolBackdrop extends StatelessWidget {
  const CloverToolBackdrop({
    super.key,
    required this.toolId,
    this.alignment = Alignment.bottomRight,
    this.fallbackToTerminal = false,
  });

  final String toolId;
  final AlignmentGeometry alignment;
  final bool fallbackToTerminal;

  @override
  Widget build(BuildContext context) {
    final family = cloverToolModelFamily(toolId);
    const empty = SizedBox.shrink();
    final fallback = fallbackToTerminal
        ? _ToolPortraitImage(
            asset: _defaultRobotAsset,
            alignment: alignment,
          )
        : empty;
    return IgnorePointer(
      child: family == null
          ? isOpenCodeTool(toolId)
              ? _ToolPortraitImage(
                  asset: cloverOpenCodePortrait,
                  alignment: alignment,
                )
              : fallback
          : _WithCollection(
              loading: empty,
              error: fallback,
              builder: (context, collection) {
                final work = collection.byFamily(family);
                if (work == null) return fallback;
                return _familyPortrait(work, alignment);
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
                      semanticLabel: 'OpenCode 终端图示',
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
}) {
  final portrait = work.toolPortraitAsset;
  if (portrait != null) {
    return _ToolPortraitImage(
      asset: portrait,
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
            alignment: Alignment.center,
            semanticLabel: label == null ? null : '${work.name}头像',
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
  });

  final String asset;
  final AlignmentGeometry alignment;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Image.asset(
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
              child: const SizedBox(
                height: 240,
                child: _ToolPortraitImage(
                  asset: cloverOpenCodePortrait,
                  alignment: Alignment.center,
                  semanticLabel: 'OpenCode 终端图示',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'OpenCode 终端图示',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  const Text('随应用提供的中性图示'),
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
  Widget build(BuildContext context) => const ColoredBox(
        color: _terminalBody,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(8),
            child: FittedBox(
              child: Icon(
                Icons.terminal_rounded,
                size: 34,
                color: _terminalGreen,
                semanticLabel: '工具终端',
              ),
            ),
          ),
        ),
      );
}
