part of 'model_art.dart';

/// Opens a model gallery, optionally on a specific character.
class CloverGallery extends StatelessWidget {
  const CloverGallery({super.key, this.initialFamily});

  final String? initialFamily;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: Navigator.canPop(context)
          ? AppBar(
              toolbarHeight: 44,
              titleSpacing: 0,
              foregroundColor: colors.primary,
              title: Text(MobileCopy.back.of(context), style: TextStyle(fontSize: 12)),
            )
          : null,
      body: SafeArea(child: CloverGalleryContent(initialFamily: initialFamily)),
    );
  }
}

/// Scrollable gallery body for a host that provides its own page chrome.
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
    return _WithCollection(
      loading: const _CollectionLoading(),
      error: _CollectionError(family),
      builder: (context, collection) => _GalleryBody(
        collection: collection,
        initialFamily: family,
        onBack: onBack,
        onFamilyChanged: onFamilyChanged,
        backLabel: backLabel,
      ),
    );
  }
}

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

const _thumbnailExtent = 56.0;

String _albumNumber(int value) => value.toString().padLeft(2, '0');

class _GalleryBodyState extends State<_GalleryBody> {
  late List<List<_ModelWork?>> _groups;
  late List<_ModelWork?> _works;
  late int _index;
  late final PageController _pages;
  double? _thumbnailViewportWidth;
  final _scroll = ScrollController();
  final _thumbnails = ScrollController(keepScrollOffset: false);

  @override
  void initState() {
    super.initState();
    _readCollection();
    _pages = PageController(initialPage: _index, keepPage: false);
  }

  @override
  void didUpdateWidget(covariant _GalleryBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFamily != widget.initialFamily ||
        oldWidget.collection != widget.collection) {
      final previous = _index;
      _readCollection();
      if (oldWidget.initialFamily == widget.initialFamily && previous < _works.length) _index = previous;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pages.jumpToPage(_index);
        _scroll.jumpTo(0);
        _centerThumbnail(animate: false);
      });
    }
  }

  void _readCollection() {
    final groups = widget.collection.groups;
    _groups = [
      for (var i = 0; i < groups.length; i++)
        [...groups[i], if (i == groups.length - 1) null],
    ];
    _works = _groups.expand((group) => group).toList();
    final initial = widget.initialFamily;
    _index = initial == null
        ? 0
        : _works.indexOf(widget.collection.byFamily(initial));
  }

  void _centerThumbnail({required bool animate}) {
    if (!_thumbnails.hasClients || !_thumbnails.position.hasContentDimensions) {
      return;
    }
    final position = _thumbnails.position;
    final center = (_index + .5) * _thumbnailExtent;
    final target = (center - position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() < .5) return;
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      _thumbnails.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    } else {
      _thumbnails.jumpTo(target);
    }
  }

  void _onPageChanged(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    widget.onFamilyChanged?.call(_works[index]?.id ?? 'terminal');
    _centerThumbnail(animate: true);
  }

  void _jumpTo(int index) {
    _pages.jumpToPage(index);
    if (index == _index) _centerThumbnail(animate: true);
  }

  Future<void> _openDirectory() async {
    final collection = widget.collection;
    final index = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) =>
          _GalleryDirectory(groups: _groups, selectedIndex: _index),
    );
    if (!mounted || index == null || collection != widget.collection) return;
    _jumpTo(index);
  }

  @override
  void dispose() {
    _pages.dispose();
    _scroll.dispose();
    _thumbnails.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final model = _works[_index];
    final initial = widget.initialFamily;
    final unlistedName = model == null &&
            initial?.toLowerCase() != 'unknown' &&
            widget.collection.byFamily(initial) == null
        ? initial
        : null;
    final scrollBehavior = ScrollConfiguration.of(context);
    final horizontalScroll = scrollBehavior.copyWith(
      dragDevices: {...scrollBehavior.dragDevices, PointerDeviceKind.mouse},
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = constraints.maxWidth <= 390 ? 12.0 : 20.0;
        final width = (constraints.maxWidth - inset * 2).clamp(0.0, 560.0);
        final artHeight = (width * .98).clamp(220.0, 440.0);
        return SingleChildScrollView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(inset, 12, inset, 8),
          child: Center(
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.onBack != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: widget.onBack,
                        icon: const Icon(Icons.arrow_back_rounded, size: 15),
                        label: Text(widget.backLabel ?? MobileCopy.back.of(context)),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            MobileCopy.gallery.of(context),
                            style: TextStyle(
                              fontFamily: 'serif',
                              fontSize: 26,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      TextButton.icon(
                        onPressed: _openDirectory,
                        icon: const Icon(Icons.grid_view_rounded, size: 16),
                        label: Text(MobileCopy.characterIndex.of(context)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _GalleryArtFrame(
                    radius: 16,
                    child: SizedBox(
                      height: artHeight,
                      child: ColoredBox(
                        color: model?.galleryPaper ?? Colors.white,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            PageView.builder(
                              key: const ValueKey('gallery-art-pages'),
                              controller: _pages,
                              scrollBehavior: horizontalScroll,
                              onPageChanged: _onPageChanged,
                              itemCount: _works.length,
                              itemBuilder: (context, index) {
                                final work = _works[index];
                                return ExcludeSemantics(
                                  excluding: index != _index,
                                  child: ColoredBox(
                                    color: work?.galleryPaper ?? Colors.white,
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: _FullArtwork(
                                        key: ValueKey(work?.id ?? 'unknown'),
                                        model: work,
                                        standingHeight: artHeight - 16,
                                        avatarHeight: artHeight - 16,
                                        inGallery: true,
                                        onView: () => _openGalleryArtwork(
                                          context,
                                          work,
                                          unlistedName: unlistedName,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                            const Positioned(
                                left: 10,
                                top: 10,
                                child: _GalleryFrameCorner()),
                            const Positioned(
                              right: 10,
                              bottom: 10,
                              child: RotatedBox(
                                  quarterTurns: 2,
                                  child: _GalleryFrameCorner()),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _GalleryCaption(model: model, unlistedName: unlistedName),
                  SizedBox(
                    height:
                        53 + MediaQuery.textScalerOf(context).scale(10) * 1.2,
                    child: NotificationListener<ScrollMetricsNotification>(
                      onNotification: (notification) {
                        final width = notification.metrics.viewportDimension;
                        if (_thumbnailViewportWidth != width) {
                          _thumbnailViewportWidth = width;
                          _centerThumbnail(animate: false);
                        }
                        return false;
                      },
                      child: ScrollConfiguration(
                        behavior: horizontalScroll,
                        child: ListView.builder(
                          key: const ValueKey('gallery-filmstrip'),
                          controller: _thumbnails,
                          scrollDirection: Axis.horizontal,
                          itemExtent: _thumbnailExtent,
                          itemCount: _works.length,
                          itemBuilder: (context, index) => _GalleryThumbnail(
                            work: _works[index],
                            index: index,
                            selected: index == _index,
                            onTap: () => _jumpTo(index),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GalleryFrameCorner extends StatelessWidget {
  const _GalleryFrameCorner();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SizedBox.square(
          dimension: 11,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Theme.of(context).colorScheme.outline),
                left: BorderSide(color: Theme.of(context).colorScheme.outline),
              ),
            ),
          ),
        ),
      );
}

class _GalleryPortrait extends StatelessWidget {
  const _GalleryPortrait({required this.work});

  final _ModelWork? work;
  static const _size = 38.0;

  @override
  Widget build(BuildContext context) {
    final cacheWidth =
        (_size * 2.2 * MediaQuery.devicePixelRatioOf(context)).ceil();
    final work = this.work;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox.square(
        dimension: _size,
        child: work != null
            ? _Portrait(
                work: work,
                size: _size,
                cacheWidth: cacheWidth,
                inGallery: true)
            : _TerminalAvatar(_defaultRobotName),
      ),
    );
  }
}

class _GalleryThumbnail extends StatelessWidget {
  const _GalleryThumbnail({
    required this.work,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final _ModelWork? work;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final work = this.work;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Semantics(
        selected: selected,
        label: work?.name ?? _defaultRobotName,
        button: true,
        child: Material(
          color: work?.galleryPaper ?? colors.surface,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('gallery-thumb-${work?.id ?? 'unknown'}'),
            onTap: onTap,
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 2,
                      color: selected ? colors.primary : colors.outlineVariant,
                    ),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _GalleryPortrait(work: work),
                    const SizedBox(height: 3),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected ? colors.tertiaryContainer : null,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          work == null ? MobileCopy.defaultLabel.of(context) : _albumNumber(index + 1),
                          style: TextStyle(
                            color: selected
                                ? colors.primary
                                : colors.onSurfaceVariant,
                            fontFamily: 'monospace',
                            fontSize: 10,
                            height: 1.2,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryDirectory extends StatefulWidget {
  const _GalleryDirectory({required this.groups, required this.selectedIndex});

  final List<List<_ModelWork?>> groups;
  final int selectedIndex;

  @override
  State<_GalleryDirectory> createState() => _GalleryDirectoryState();
}

class _GalleryDirectoryState extends State<_GalleryDirectory> {
  static const _groupNames = [MobileCopy.commonModels, MobileCopy.moreModels, MobileCopy.otherAndDefault];
  late int _group;

  @override
  void initState() {
    super.initState();
    final work =
        widget.groups.expand((group) => group).elementAt(widget.selectedIndex);
    _group = widget.groups.indexWhere((group) => group.contains(work));
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.groups[_group];
    final first =
        widget.groups.take(_group).fold(0, (sum, group) => sum + group.length);
    return FractionallySizedBox(
      heightFactor: .72,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(MobileCopy.characterIndex.of(context),
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: MobileCopy.closeIndex.of(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var index = 0; index < _groupNames.length; index++)
                  _GalleryGroupButton(
                    label: _groupNames[index],
                    selected: index == _group,
                    onPressed: () => setState(() => _group = index),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final label = MediaQuery.textScalerOf(context).scale(12);
                  final columns =
                      (constraints.maxWidth / math.max(84.0, label * 6))
                          .floor()
                          .clamp(1, 3);
                  return GridView.builder(
                    key: ValueKey(_group),
                    padding: EdgeInsets.zero,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                      mainAxisExtent: 54 + label * 2.4,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) => _GalleryEntry(
                      work: entries[index],
                      selected: first + index == widget.selectedIndex,
                      onTap: () => Navigator.of(context).pop(first + index),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GalleryGroupButton extends StatelessWidget {
  const _GalleryGroupButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final MobileCopy label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        key: ValueKey('gallery-group-${label.zh}'),
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: selected ? colors.primary : colors.onSurface,
          backgroundColor: selected ? colors.tertiaryContainer : colors.surface,
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: theme.textTheme.labelMedium?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Text(label.of(context)),
      ),
    );
  }
}

class _GalleryEntry extends StatelessWidget {
  const _GalleryEntry({
    required this.work,
    required this.selected,
    required this.onTap,
  });

  final _ModelWork? work;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final work = this.work;
    final label = work?.name ?? _defaultRobotName;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: work?.galleryPaper ?? colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('gallery-entry-${work?.id ?? 'unknown'}'),
          onTap: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _GalleryPortrait(work: work),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 12,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryCaption extends StatelessWidget {
  const _GalleryCaption({required this.model, required this.unlistedName});

  final _ModelWork? model;
  final String? unlistedName;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final model = this.model;
    final muted = TextStyle(
      color: colors.onSurfaceVariant,
      fontSize: 12,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 12, 7, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              model?.name ?? _defaultRobotName,
              style: TextStyle(
                color: colors.onSurface,
                fontFamily: 'serif',
                fontSize: 29,
                height: 1.13,
                letterSpacing: -.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            model?.galleryDescription ?? _defaultRobotDescription,
            style: muted,
          ),
          const SizedBox(height: 3),
          Text(
            model == null ? MobileCopy.usedForUnlistedModels.of(context) : MobileCopy.artist.of(context, [model.galleryAuthor]),
            style: muted,
          ),
          if (unlistedName != null) Text(unlistedName!, style: muted),
        ],
      ),
    );
  }
}

class _GalleryCredit extends StatelessWidget {
  const _GalleryCredit({required this.model});

  final _ModelWork model;

  @override
  Widget build(BuildContext context) {
    final sourceIsAvatar = model.gallerySource == model.avatarSource;
    final muted = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 11,
      height: 1.35,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(MobileCopy.artist.of(context, [model.galleryAuthor]), style: muted),
              _SourceLink(
                label: sourceIsAvatar ? MobileCopy.referenceAvatar.of(context) : MobileCopy.originalWork.of(context),
                url: model.gallerySource,
                compact: true,
              ),
              if (model.avatarSource != null && !sourceIsAvatar)
                _SourceLink(
                    label: MobileCopy.officialAvatar.of(context), url: model.avatarSource!, compact: true),
              if (model.originalDesigner != null)
                _SourceLink(
                  label: '上善无形',
                  url: model.originalDesigner!,
                  compact: true,
                ),
              if (model.license != null)
                _SourceLink(label: MobileCopy.licenseTerms.of(context), url: model.license!, compact: true),
              if (model.galleryNotice != model.gallerySource)
                _SourceLink(
                    label: MobileCopy.artistStatement.of(context), url: model.galleryNotice, compact: true),
            ],
          ),
          Text(model.galleryUsage, style: muted),
        ],
      ),
    );
  }
}

class _GalleryLore extends StatefulWidget {
  const _GalleryLore({required this.title, required this.body, this.source});

  final String title;
  final String body;
  final Uri? source;

  @override
  State<_GalleryLore> createState() => _GalleryLoreState();
}

class _GalleryLoreState extends State<_GalleryLore> {
  final _tapLink = TapGestureRecognizer();

  @override
  void dispose() {
    _tapLink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final source = widget.source;
    _tapLink.onTap =
        source == null ? null : () => _openSourceLink(context, source);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, thickness: 1, color: colors.outlineVariant),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(
              widget.title,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              text: widget.body,
              children: [
                if (source != null)
                  TextSpan(
                    text: MobileCopy.viewSource.of(context),
                    recognizer: _tapLink,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.primary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
              ],
            ),
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 14,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

void _openGalleryArtwork(BuildContext context, _ModelWork? work,
    {String? unlistedName}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => _WorkViewer(
        work: work?.inLocale(Localizations.localeOf(context)),
        unlistedName: unlistedName,
      ),
    ),
  );
}
