import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/clover_design.dart';
import '../mobile_copy.dart';
import 'portrait_stage_layout.dart';

const _assets = 'assets/card_album';
const _specialSources =
    'https://github.com/deepslit/holo-card-3d/tree/694a939665cdba1028ce25bfc714532592a6ff59/docs/pack-opener';
const _featured = ['gpt', 'claude', 'gemini', 'deepseek'];
const _specials = {
  'claude': (name: MobileCopy.cardAlbumSolaris, badge: 'SP'),
  'gemini': (name: MobileCopy.cardAlbumNeon, badge: 'UR'),
  'deepseek': (name: MobileCopy.cardAlbumWhale, badge: 'SAR'),
};
const _foils = {
  'gpt': Color(0xffd5d5f2),
  'claude': Color(0xfff3d294),
  'qwen': Color(0xffe1c3ed),
  'grok': Color(0xffedc997),
  'gemini': Color(0xffd3d0ff),
  'deepseek': Color(0xffb9e5df),
  'glm': Color(0xffd3e0bf),
  'kimi': Color(0xffc6d6f7),
  'minimax': Color(0xffe7c3a8),
  'mistral': Color(0xffffe19d),
  'llama': Color(0xffe9dbb1),
  'hunyuan': Color(0xfff9cfaa),
  'mimo': Color(0xffded6f4),
  'seed': Color(0xffcae8e5),
  'doubao': Color(0xfff0cab9),
  'opencode': Color(0xffd0cde8),
  'terminal': Color(0xffc2e3bc),
};

class CardAlbumCharacter {
  const CardAlbumCharacter({
    required this.id,
    required this.name,
    required this.description,
    required this.artist,
    required this.usage,
    this.source,
    this.notice,
  });

  final String id, name, description, artist, usage;
  final Uri? source, notice;

  ({MobileCopy name, String badge})? get _special => _specials[id];
}

Route<void> cardAlbumRoute(BuildContext context, Widget page) =>
    MediaQuery.disableAnimationsOf(context)
        ? PageRouteBuilder<void>(
            pageBuilder: (_, __, ___) => page,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
          )
        : MaterialPageRoute<void>(builder: (_) => page);

class CardAlbum extends StatefulWidget {
  const CardAlbum({super.key, required this.characters});

  final List<CardAlbumCharacter> characters;

  @override
  State<CardAlbum> createState() => _CardAlbumState();
}

class _CardAlbumState extends State<CardAlbum> {
  final _specialSelections = <String>{};
  bool _onlySpecial = false;

  Future<void> _open(CardAlbumCharacter character, bool special) async {
    await Navigator.of(context).push<void>(
      cardAlbumRoute(
        context,
        _CardPreview(
          character: character,
          initialSpecial: special,
          onSelect: (special) {
            if (special) {
              _specialSelections.add(character.id);
            } else {
              _specialSelections.remove(character.id);
            }
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final inset = cloverPageInset(context);
    final byId = {
      for (final character in widget.characters) character.id: character
    };
    final all = [
      for (final id in _featured)
        if (byId[id] case final character?) character,
      for (final character in widget.characters)
        if (!_featured.contains(character.id)) character,
    ];
    final specials =
        all.where((character) => character._special != null).toList();
    final shown = _onlySpecial ? specials : all;

    return _AlbumFrame(
      child: CustomScrollView(
        key: const ValueKey('album-wall'),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 26, inset, 16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const ValueKey('album-wall-back'),
                        tooltip: MobileCopy.back.of(context),
                        color: colors.accent,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.chevron_left, size: 27),
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(MobileCopy.cardAlbum.of(context),
                              style: cloverHeading(32)
                                  .copyWith(color: colors.ink)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                      MobileCopy.cardAlbumTotals.of(
                        context,
                        [all.length, all.length + specials.length],
                      ),
                      style: cloverBody.copyWith(color: colors.muted)),
                  const SizedBox(height: 12),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: colors.line)),
                    ),
                    child: Row(
                      children: [
                        Flexible(
                            child: _filter(
                          special: false,
                          label: MobileCopy.cardAlbumAll.of(context),
                        )),
                        const SizedBox(width: 20),
                        Flexible(
                            child: _filter(
                          special: true,
                          label: MobileCopy.cardAlbumSpecialCount
                              .of(context, [specials.length]),
                        )),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 0, inset, 16),
            sliver: SliverList.builder(
              itemCount: (shown.length + 1) ~/ 2,
              itemBuilder: (context, row) => Padding(
                padding: const EdgeInsets.only(bottom: 21),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _tile(shown[row * 2])),
                    const SizedBox(width: 12),
                    Expanded(
                        child: row * 2 + 1 < shown.length
                            ? _tile(shown[row * 2 + 1])
                            : const SizedBox.shrink()),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filter({required bool special, required String label}) {
    final colors = cloverPaletteOf(context);
    final selected = _onlySpecial == special;
    return Semantics(
      selected: selected,
      child: TextButton(
        key: ValueKey(special ? 'album-filter-special' : 'album-filter-all'),
        onPressed: () {
          if (!selected) setState(() => _onlySpecial = special);
        },
        style: TextButton.styleFrom(
          foregroundColor: selected ? colors.accent : colors.muted,
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          textStyle: cloverBody.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
          shape: const RoundedRectangleBorder(),
        ),
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 14),
              child: Text(label),
            ),
            if (selected)
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  )),
          ],
        ),
      ),
    );
  }

  Widget _tile(CardAlbumCharacter character) {
    final colors = cloverPaletteOf(context);
    final edition = character._special;
    final special = edition != null &&
        (_onlySpecial || _specialSelections.contains(character.id));
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('album-card-${character.id}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _open(character, special),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.group,
                borderRadius: BorderRadius.circular(7),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  )
                ],
              ),
              child: _CardFace(character: character, special: special),
            ),
            const SizedBox(height: 7),
            LayoutBuilder(builder: (context, constraints) {
              final name = Text(character.name,
                  style: TextStyle(
                    color: colors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ));
              if (edition == null) return name;
              final badge = Text(
                special
                    ? edition.badge
                    : MobileCopy.cardAlbumTwoEditions.of(context),
                style: cloverCaption.copyWith(color: colors.muted),
              );
              if (MediaQuery.textScalerOf(context).scale(14) >= 21) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, badge],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: name),
                  const SizedBox(width: 4),
                  badge
                ],
              );
            }),
            if (special) ...[
              const SizedBox(height: 2),
              Text(edition.name.of(context),
                  style: cloverCaption.copyWith(color: colors.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlbumFrame extends StatelessWidget {
  const _AlbumFrame({required this.child, this.bottomInset = 0});
  final Widget child;
  final double bottomInset;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          minimum: EdgeInsets.only(bottom: bottomInset),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450),
              child: child,
            ),
          ),
        ),
      );
}

class _CardPreview extends StatefulWidget {
  const _CardPreview({
    required this.character,
    required this.initialSpecial,
    required this.onSelect,
  });

  final CardAlbumCharacter character;
  final bool initialSpecial;
  final ValueChanged<bool> onSelect;

  @override
  State<_CardPreview> createState() => _CardPreviewState();
}

class _CardPreviewState extends State<_CardPreview> {
  late bool _special = widget.initialSpecial;
  bool _creditsOpen = false;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final inset = cloverPageInset(context);
    final character = widget.character;
    final edition = character._special;
    final still = MediaQuery.disableAnimationsOf(context);
    final hint = still
        ? MobileCopy.cardAlbumStatic
        : _special
            ? MobileCopy.cardAlbumDragSpecial
            : MobileCopy.cardAlbumDragRegular;

    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(math.max(4, inset - 13), 6, inset, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('album-preview-back'),
              tooltip: MobileCopy.back.of(context),
              color: colors.accent,
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.chevron_left, size: 27),
            ),
            const SizedBox(width: 4),
            Expanded(
                child: Semantics(
              header: true,
              child: Text(MobileCopy.cardAlbumPreview.of(context),
                  style: cloverHeading(22).copyWith(color: colors.ink)),
            )),
          ],
        ),
      ),
    );
    final stage = LayoutBuilder(
      key: const ValueKey('album-stage'),
      builder: (context, constraints) => _PreviewStage(
        key: ValueKey(_special),
        size: constraints.biggest,
        portrait: portrait,
        character: character,
        special: _special,
      ),
    );
    final controls = Padding(
      padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(character.name,
                  style: TextStyle(
                    color: colors.ink,
                    fontFamily: 'serif',
                    letterSpacing: -1.25,
                    fontSize: 36,
                    height: 1.08,
                  )),
              if (_special)
                DecoratedBox(
                  decoration: BoxDecoration(
                      color: colors.group,
                      borderRadius: BorderRadius.circular(6)),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    child: Text(edition!.badge,
                        style: cloverCaption.copyWith(
                          color: colors.muted,
                          fontWeight: FontWeight.w700,
                        )),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(_special ? edition!.name.of(context) : character.description,
              style: cloverBody.copyWith(fontSize: 13, color: colors.muted)),
          if (edition != null) ...[
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >=
                  MediaQuery.textScalerOf(context).scale(132) * 2 + 8;
              final width = sideBySide
                  ? (constraints.maxWidth - 8) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final special in [false, true])
                    SizedBox(
                      width: width,
                      child: _EditionButton(
                        character: character,
                        special: special,
                        selected: special == _special,
                        onTap: () {
                          if (special == _special) return;
                          setState(() => _special = special);
                          widget.onSelect(special);
                        },
                      ),
                    ),
                ],
              );
            }),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Text(hint.of(context),
                style: cloverBody.copyWith(fontSize: 13, color: colors.muted)),
          ),
          Divider(height: 1, color: colors.line),
          Semantics(
            expanded: _creditsOpen,
            child: InkWell(
              key: const ValueKey('album-credits'),
              onTap: () => setState(() => _creditsOpen = !_creditsOpen),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                        child: Text(
                      MobileCopy.cardAlbumCredits.of(context),
                      style: cloverBody.copyWith(color: colors.ink),
                    )),
                    Icon(
                      _creditsOpen ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: colors.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final credits = _creditsOpen
        ? Padding(
            padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
            child: _CardCredits(character: character, special: _special),
          )
        : const SizedBox.shrink();
    return _AlbumFrame(
      bottomInset: portrait ? 12 : 0,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          key: const ValueKey('album-preview'),
          primary: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (portrait)
                PortraitStageLayout(
                  viewportHeight: constraints.maxHeight,
                  minimumStageHeight:
                      (constraints.maxWidth * .78).clamp(250, 355),
                  heading: heading,
                  stage: stage,
                  controls: controls,
                )
              else ...[
                heading,
                SizedBox(
                  height: (constraints.maxWidth * 1.15).clamp(370, 540),
                  child: stage,
                ),
                controls,
              ],
              if (still)
                credits
              else
                AnimatedSize(
                  alignment: Alignment.topCenter,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  child: credits,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditionButton extends StatelessWidget {
  const _EditionButton({
    required this.character,
    required this.special,
    required this.selected,
    required this.onTap,
  });

  final CardAlbumCharacter character;
  final bool special, selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
              color: selected ? colors.accent : colors.line,
              width: selected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey(
              special ? 'album-edition-special' : 'album-edition-regular'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SizedBox(
                        width: 36,
                        child: _CardFace(
                          character: character,
                          special: special,
                          radius: 3,
                          signature: false,
                        )),
                    if (selected)
                      Positioned(
                        right: -4,
                        bottom: -2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.accent,
                            border: Border.all(color: colors.surface),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(Icons.check,
                                size: 10, color: colors.paper),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (special
                                ? MobileCopy.cardAlbumSpecial
                                : MobileCopy.cardAlbumRegular)
                            .of(context),
                        style: cloverBody.copyWith(
                          fontWeight: FontWeight.w600,
                          color: selected ? colors.accent : colors.ink,
                        ),
                      ),
                      Text(
                          special
                              ? character._special!.name.of(context)
                              : MobileCopy.cardAlbumGalleryArt.of(context),
                          style: cloverCaption.copyWith(color: colors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardCredits extends StatelessWidget {
  const _CardCredits({required this.character, required this.special});

  final CardAlbumCharacter character;
  final bool special;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final source = special ? Uri.parse(_specialSources) : character.source;
    final notice = character.notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
            special
                ? MobileCopy.cardAlbumSpecialCredit.of(context)
                : MobileCopy.artist.of(context, [character.artist]),
            style: cloverBody.copyWith(fontSize: 13, color: colors.muted)),
        const SizedBox(height: 4),
        Text(
            special
                ? MobileCopy.cardAlbumSpecialLicense.of(context)
                : character.usage,
            style: cloverBody.copyWith(fontSize: 13, color: colors.muted)),
        Wrap(
          spacing: 16,
          children: [
            if (source != null) _link(context, MobileCopy.originalWork, source),
            if (!special && notice != null && notice != source)
              _link(context, MobileCopy.artistStatement, notice),
          ],
        ),
      ],
    );
  }

  Widget _link(BuildContext context, MobileCopy title, Uri uri) => TextButton(
        style: TextButton.styleFrom(
          foregroundColor: cloverPaletteOf(context).accent,
          padding: EdgeInsets.zero,
          minimumSize: const Size(48, 48),
        ),
        onPressed: () async {
          var opened = false;
          try {
            opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
          } on PlatformException {
            // The device may have no application available to open the source.
          }
          if (!opened && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(MobileCopy.couldNotOpenLink.of(context)),
            ));
          }
        },
        child: Text(title.of(context)),
      );
}

class _PreviewStage extends StatefulWidget {
  const _PreviewStage({
    super.key,
    required this.size,
    required this.portrait,
    required this.character,
    required this.special,
  });

  final Size size;
  final bool portrait;
  final CardAlbumCharacter character;
  final bool special;

  @override
  State<_PreviewStage> createState() => _PreviewStageState();
}

class _PreviewStageState extends State<_PreviewStage>
    with WidgetsBindingObserver {
  Offset _drag = Offset.zero;
  Offset _origin = Offset.zero;
  int? _pointer;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (_foreground != visible) {
      setState(() {
        _foreground = visible;
        _pointer = null;
        _drag = Offset.zero;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _start(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    setState(() {
      _pointer = event.pointer;
      _origin = event.position;
      _drag = Offset.zero;
    });
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    setState(() => _drag = event.position - _origin);
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pointer) return;
    setState(() {
      _pointer = null;
      _drag = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final interactive = !still && _foreground;
    final webgl = interactive &&
        widget.special &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android;
    final size = widget.size;
    final cardWidth = widget.portrait && !widget.special
        ? math.min(size.width * .90, size.height * .75 - 22)
        : math.min(size.width * .85, size.height * .82 * .75);
    return ColoredBox(
      color: const Color(0xff1c1928),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SizedBox(
              width: cardWidth,
              child: RawGestureDetector(
                gestures: interactive && !webgl
                    ? {
                        EagerGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                                EagerGestureRecognizer>(
                          EagerGestureRecognizer.new,
                          (_) {},
                        ),
                      }
                    : const {},
                child: Listener(
                  key: const ValueKey('album-card-drag'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: interactive ? _start : null,
                  onPointerMove: interactive ? _move : null,
                  onPointerUp: interactive ? _release : null,
                  onPointerCancel: interactive ? _release : null,
                  child: TweenAnimationBuilder<Offset>(
                    tween: Tween(
                        begin: Offset.zero,
                        end: interactive
                            ? Offset((_drag.dx / 95).clamp(-1.0, 1.0),
                                (_drag.dy / 100).clamp(-1.0, 1.0))
                            : Offset.zero),
                    duration: _pointer != null || still
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    builder: (context, tilt, _) => Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 1 / 800)
                        ..rotateX(-tilt.dy * math.pi / 15)
                        ..rotateY(tilt.dx * math.pi / 10),
                      child: _CardFace(
                        character: widget.character,
                        special: widget.special,
                        radius: 5,
                        tilt: tilt,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (webgl)
            Padding(
              // Keep an edge available for the page's vertical scroll.
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ExcludeSemantics(
                child: AndroidView(
                  viewType: 'clovertap/card_album_stage',
                  creationParams: widget.character.id,
                  creationParamsCodec: const StandardMessageCodec(),
                  gestureRecognizers: {
                    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new)
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CardFace extends StatelessWidget {
  const _CardFace({
    required this.character,
    required this.special,
    this.radius = 7,
    this.signature = true,
    this.tilt = Offset.zero,
  });

  final CardAlbumCharacter character;
  final bool special, signature;
  final double radius;
  final Offset tilt;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: AspectRatio(
            aspectRatio: .75,
            child: LayoutBuilder(builder: (context, size) {
              final id = character.id;
              final width = size.maxWidth;
              final height = size.maxHeight;
              final pixels = MediaQuery.devicePixelRatioOf(context);
              final cacheWidth = (width * pixels).round().clamp(1, 640);
              if (special) {
                return Image.asset('$_assets/$id-special.webp',
                    fit: BoxFit.fill, cacheWidth: cacheWidth);
              }
              final line = .14 + tilt.dx * .38;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset('$_assets/$id-paper.webp',
                      fit: BoxFit.fill, cacheWidth: cacheWidth),
                  Positioned.fill(
                    left: width * .02,
                    right: width * .02,
                    top: height * .02,
                    bottom: height * .02,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(-1.15 + line, -.26),
                          end: Alignment(1.15 + line, .26),
                          colors: const [
                            Colors.transparent,
                            Color(0x2bc0f3ef),
                            Color(0x3eecd7fa),
                            Color(0x2ff7e7c7),
                            Colors.transparent,
                          ],
                          stops: const [.24, .40, .48, .54, .66],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: width * .04 + tilt.dx * 4,
                    top: height * .03 + tilt.dy * 3,
                    width: width * .92,
                    height: height * .87,
                    child: Image.asset('$_assets/$id-figure.webp',
                        fit: BoxFit.contain, cacheWidth: cacheWidth),
                  ),
                  if (signature)
                    Positioned(
                      bottom: height * .021,
                      left: width * .04,
                      right: width * .04,
                      child: Text(
                        character.name,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: _foils[id],
                          fontSize: (width * .062).clamp(9.0, 17.0),
                          height: 1,
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w500,
                          letterSpacing: .55,
                          shadows: const [
                            Shadow(
                                color: Color(0xff151321),
                                blurRadius: 3,
                                offset: Offset(0, 1))
                          ],
                        ),
                      ),
                    ),
                ],
              );
            }),
          ),
        ),
      );
}
