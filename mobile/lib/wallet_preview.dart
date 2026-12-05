part of 'main.dart';

class _WalletPortraitLayer extends StatelessWidget {
  const _WalletPortraitLayer({required this.portrait});

  final String portrait;

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          FractionallySizedBox(
            widthFactor: .66,
            heightFactor: .91,
            alignment: Alignment.bottomRight,
            child: CloverToolBackdrop(
              toolId: portrait,
              fallbackToTerminal: true,
            ),
          ),
          const DecoratedBox(decoration: BoxDecoration(gradient: _artTextFade)),
        ],
      );
}

class _CharacterGallery extends StatefulWidget {
  const _CharacterGallery({
    this.initialFamily,
    this.onBack,
    this.backLabel = '返回',
  });
  final String? initialFamily;
  final VoidCallback? onBack;
  final String backLabel;

  @override
  State<_CharacterGallery> createState() => _CharacterGalleryState();
}

class _CharacterGalleryState extends State<_CharacterGallery> {
  bool _deck = false;
  late String _entry = widget.initialFamily ?? 'gpt';
  late String _current = _entry;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.collections_outlined),
                  label: Text('角色立绘'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.style_outlined),
                  label: Text('动态卡包'),
                ),
              ],
              selected: {_deck},
              showSelectedIcon: false,
              onSelectionChanged: (choice) => setState(() {
                _entry = _current;
                _deck = choice.single;
              }),
            ),
          ),
          Expanded(
            child: _deck
                ? _WalletPreview(
                    initialFamily: _entry,
                    onFamilyChanged: (id) => _current = id,
                  )
                : _entry == 'opencode'
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            const CloverToolArtwork(
                                toolId: 'opencode', compact: false),
                            TextButton(
                              onPressed: () =>
                                  setState(() => _entry = _current = 'gpt'),
                              child: const Text('浏览其他角色'),
                            ),
                          ],
                        ),
                      )
                    : CloverGalleryContent(
                        initialFamily:
                            _entry == 'terminal' ? 'unknown' : _entry,
                        onFamilyChanged: (id) => _current = id,
                        onBack: widget.onBack,
                        backLabel: widget.backLabel,
                      ),
          ),
        ],
      );
}

class _WalletPreview extends StatefulWidget {
  const _WalletPreview({
    required this.initialFamily,
    required this.onFamilyChanged,
  });
  final String initialFamily;
  final ValueChanged<String> onFamilyChanged;
  @override
  State<_WalletPreview> createState() => _WalletPreviewState();
}

class _WalletPreviewState extends State<_WalletPreview>
    with SingleTickerProviderStateMixin {
  static const _portraits = {
    ...cloverModelFamilyNames,
    'opencode': 'OpenCode',
    'terminal': '代班终端',
  };
  static final _ids = _portraits.keys.toList(growable: false);
  late final _deal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 980),
  );
  final _gridScroll = ScrollController(keepScrollOffset: false);
  final _deckScroll = ScrollController(keepScrollOffset: false);
  late int _selected;
  bool _opening = false;
  double _gridOffset = 0;
  double _deckOffset = 0;

  @override
  void initState() {
    super.initState();
    final index = _ids.indexOf(widget.initialFamily.toLowerCase());
    _selected = index == -1 ? _ids.indexOf('terminal') : index;
  }

  @override
  void dispose() {
    _deal.dispose();
    _gridScroll.dispose();
    _deckScroll.dispose();
    super.dispose();
  }

  void _select(int i) {
    _selected = i;
    widget.onFamilyChanged(_ids[i]);
  }

  void _toggle(bool open, {int? selection}) {
    if (_deal.isCompleted && _gridScroll.hasClients)
      _gridOffset = _gridScroll.offset;
    if (_deal.isDismissed) {
      _gridOffset = 0;
      _deckOffset = _deckScroll.hasClients ? _deckScroll.offset : 0;
    }
    if (!open) _deckOffset = 0;
    setState(() {
      if (selection != null) _select(selection);
      _opening = open;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _deal.value = open ? 1 : 0;
    } else if (open) {
      _deal.forward();
    } else {
      _deal.reverse();
    }
  }

  int _indexAtDepth(int depth) => (_selected + depth) % _ids.length;

  Widget _card(int i, {required bool compact}) {
    final id = _ids[i];
    return _PreviewCard(
      key: ValueKey('preview-${compact ? 'choice' : 'cover'}-$id'),
      id: id,
      name: id == 'gpt' ? 'Codex · GPT' : _portraits[id]!,
      count: _ids.length,
      compact: compact,
      selected: i == _selected,
      onTap: compact ? () => _toggle(false, selection: i) : () => _toggle(true),
    );
  }

  Widget _back(int i) => DecoratedBox(
        decoration: BoxDecoration(
          color: Color(
            _DevicePalette.forModel(_ids[i], _ToolModelEffect.neutral).end,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffc9c1cc)),
        ),
      );

  Widget _folded(_DealLayout layout) => SingleChildScrollView(
        controller: _deckScroll,
        child: GestureDetector(
          excludeFromSemantics: true,
          onTap: () => _toggle(true),
          child: SizedBox(
            height: layout.pile(0).bottom + 16,
            child: Stack(
              children: [
                for (final depth in [2, 1])
                  Positioned.fromRect(
                    rect: layout.pile(depth),
                    child: Transform.rotate(
                      angle: layout.tilt(depth),
                      child: _back(_indexAtDepth(depth)),
                    ),
                  ),
                Positioned.fromRect(
                  rect: layout.pile(0),
                  child: _PreviewPager(
                    initialPage: _selected,
                    count: _ids.length,
                    onPageChanged: (i) => setState(() => _select(i)),
                    itemBuilder: (context, i) => _card(i, compact: false),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _flight(_DealLayout layout, Size viewport) {
    final layers = <Widget>[];
    // The front card leaves first and lands last when the same timeline reverses.
    for (var depth = _ids.length - 1; depth >= 0; depth--) {
      final i = _indexAtDepth(depth);
      final start = .58 * depth / (_ids.length - 1);
      final t = Curves.easeInOutCubic.transform(
        ((_deal.value - start) / .42).clamp(0.0, 1.0),
      );
      final previousStart = .58 * (depth - 1) / (_ids.length - 1);
      if (t == 0 && depth > 2 && _deal.value <= previousStart) continue;
      final from = layout.pile(depth).shift(Offset(0, -_deckOffset));
      final to = layout.tile(i).shift(Offset(0, -_gridOffset));
      final rect = Rect.lerp(
        from,
        to,
        t,
      )!
          .shift(Offset(0, -10 * math.sin(math.pi * t)));
      if (!rect.overlaps((Offset.zero & viewport).inflate(16))) continue;
      final reveal = (t / .55).clamp(0.0, 1.0);
      layers.add(
        Positioned.fromRect(
          key: ValueKey('deal-flight-${_ids[i]}'),
          rect: rect,
          child: Transform.rotate(
            angle: layout.tilt(depth) * (1 - t),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (reveal < 1)
                  if (depth == 0)
                    FittedBox(
                      fit: BoxFit.fill,
                      child: SizedBox(
                        width: from.width,
                        height: from.height,
                        child: _card(i, compact: false),
                      ),
                    )
                  else
                    _back(i),
                if (reveal > 0)
                  Opacity(
                    opacity: reveal,
                    child: FittedBox(
                      fit: BoxFit.fill,
                      child: SizedBox(
                        width: to.width,
                        height: to.height,
                        child: _card(i, compact: true),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: IgnorePointer(child: Stack(children: layers)),
    );
  }

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_ids.length} 张卡片',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _toggle(!_opening),
                      icon: Icon(
                        _opening ? Icons.layers_outlined : Icons.unfold_more,
                        size: 17,
                      ),
                      label: Text(_opening ? '收起' : '展开'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final layout = _DealLayout(
                      bounds.maxWidth,
                      MediaQuery.textScalerOf(context),
                      Directionality.of(context),
                    );
                    final grid = GridView.builder(
                      key: const ValueKey('preview-grid'),
                      controller: _gridScroll,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: layout.columns,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        mainAxisExtent: layout.tileHeight,
                      ),
                      itemCount: _ids.length,
                      itemBuilder: (context, i) => _card(i, compact: true),
                    );
                    return AnimatedBuilder(
                      animation: _deal,
                      child: grid,
                      builder: (context, grid) {
                        if (_deal.isDismissed) return _folded(layout);
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Offstage(offstage: !_deal.isCompleted, child: grid),
                            if (!_deal.isCompleted)
                              _flight(layout, bounds.biggest),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
}

// The moving cards and both resting layouts use the same logical coordinates.
class _DealLayout {
  _DealLayout(this.width, this.scale, this.direction);
  final double width;
  final TextScaler scale;
  final TextDirection direction;
  late final columns =
      ((width - 22) / math.max(145, scale.scale(13) * 8)).floor().clamp(1, 4);
  late final tileWidth = (width - 32 - (columns - 1) * 10) / columns;
  late final tileHeight = tileWidth * .68 + 16 + scale.scale(14) * 1.5;
  late final pileWidth = math.min(width, 480.0);
  late final pileHeight = math.max(
    (pileWidth - 60) / 1.56,
    86 + scale.scale(14) * 1.5 + scale.scale(22) * 2.4,
  );

  Rect tile(int i) {
    final column = direction == TextDirection.rtl
        ? columns - 1 - i % columns
        : i % columns;
    return Rect.fromLTWH(
      16 + column * (tileWidth + 10),
      12 + (i ~/ columns) * (tileHeight + 10),
      tileWidth,
      tileHeight,
    );
  }

  Rect pile(int depth) {
    final inset = depth == 0
        ? 24.0
        : depth == 1
            ? 36.0
            : 39.0;
    final top = depth == 0
        ? 35.0
        : depth == 1
            ? 24.0
            : 15.0;
    return Rect.fromLTWH(
      (width - pileWidth) / 2 + inset,
      top,
      pileWidth - 2 * inset,
      pileHeight,
    );
  }

  double tilt(int depth) => depth == 0
      ? 0
      : depth == 1
          ? .035
          : -.052;
}

class _PreviewPager extends StatefulWidget {
  const _PreviewPager({
    required this.initialPage,
    required this.count,
    required this.onPageChanged,
    required this.itemBuilder,
  });
  final int initialPage, count;
  final ValueChanged<int> onPageChanged;
  final IndexedWidgetBuilder itemBuilder;
  @override
  State<_PreviewPager> createState() => _PreviewPagerState();
}

class _PreviewPagerState extends State<_PreviewPager> {
  late final _controller = PageController(
    initialPage: widget.initialPage,
    keepPage: false,
  );
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
        controller: _controller,
        onPageChanged: widget.onPageChanged,
        itemCount: widget.count,
        itemBuilder: widget.itemBuilder,
      );
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    super.key,
    required this.id,
    required this.name,
    required this.count,
    required this.compact,
    required this.selected,
    required this.onTap,
  });
  final String id, name;
  final int count;
  final bool compact, selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xff352e3b);
    return Semantics(
      button: true,
      selected: selected,
      label: compact ? name : '$name，展开全部 $count 张卡片',
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        margin: compact
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        elevation: compact ? 0 : 3,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(compact ? 12 : 15),
          side: BorderSide(
            color: compact && selected
                ? const Color(0xff78638e)
                : const Color(0xffd7d0df),
            width: compact && selected ? 2 : 1,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _ModelPrint(_DevicePalette.forModel(id, _ToolModelEffect.neutral)),
            if (compact)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CloverToolBackdrop(
                      toolId: id,
                      fallbackToTerminal: true,
                      alignment: Alignment.bottomCenter,
                    ),
                  ),
                  ColoredBox(
                    color: const Color(0xecffffff),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            else ...[
              _WalletPortraitLayer(portrait: id),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const _WalletChip(),
                        const Spacer(),
                        Text('$count 张', style: const TextStyle(color: ink)),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      name,
                      style: const TextStyle(
                        color: ink,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.unfold_more, size: 16, color: ink),
                        SizedBox(width: 4),
                        Text('展开全部', style: TextStyle(color: ink)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap),
            ),
          ],
        ),
      ),
    );
  }
}
