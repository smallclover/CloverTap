part of 'model_art.dart';

/// The atlas portrait crop for small previews.
class CloverGalleryAvatar extends StatelessWidget {
  const CloverGalleryAvatar(
      {super.key, required this.family, required this.size});

  final String family;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: _WithCollection(
          loading: const SizedBox.shrink(),
          error: const SizedBox.shrink(),
          builder: (context, collection) =>
              _GalleryFramedPortrait(work: collection.byFamily(family)),
        ),
      );
}

class _GalleryRail extends StatelessWidget {
  const _GalleryRail({
    super.key,
    required this.works,
    required this.controller,
    required this.tileKeys,
    required this.selectedId,
    required this.onSelect,
  });

  final List<_ModelWork?> works;
  final ScrollController controller;
  final Map<String?, GlobalKey> tileKeys;
  final String? selectedId;
  final ValueChanged<_ModelWork?> onSelect;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        controller: controller,
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          children: [
            for (final work in works)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _GalleryTile(
                  key: tileKeys.putIfAbsent(work?.id, () => GlobalKey()),
                  work: work,
                  selected: selectedId == work?.id,
                  onTap: () => onSelect(work),
                ),
              ),
          ],
        ),
      );
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    super.key,
    required this.work,
    required this.selected,
    required this.onTap,
  });

  final _ModelWork? work;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        label: _galleryDisplayName(context, work),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              if (selected)
                const BoxShadow(color: Color(0x30e7c1a3), spreadRadius: 3)
              else
                const BoxShadow(
                  color: Color(0x6617132a),
                  blurRadius: 5,
                  offset: Offset(0, 1),
                ),
            ],
          ),
          child: Material(
            color: const Color(0xff343049),
            clipBehavior: Clip.antiAlias,
            shape: CircleBorder(
              side: BorderSide(
                color: selected
                    ? const Color(0xffffcf9d)
                    : const Color(0xffa496b5),
                width: selected ? 2 : 1,
              ),
            ),
            child: Tooltip(
              message: _galleryDisplayName(context, work),
              excludeFromSemantics: true,
              child: InkWell(
                key: ValueKey('gallery-thumb-${work?.id ?? 'unknown'}'),
                onTap: onTap,
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: ClipOval(
                      child: SizedBox.square(
                        dimension: 34,
                        child: ColoredBox(
                          color: const Color(0xff503551),
                          child: ExcludeSemantics(
                            child: _GalleryFramedPortrait(work: work),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _GalleryFramedPortrait extends StatelessWidget {
  const _GalleryFramedPortrait({required this.work});

  final _ModelWork? work;

  @override
  Widget build(BuildContext context) {
    final id = work?.id ?? 'terminal';
    return Image.asset(
      '$_characterArtDirectory${_artFor(id).avatarAsset}',
      key: ValueKey('gallery-thumb-portrait-${work?.id ?? 'unknown'}'),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      filterQuality: FilterQuality.medium,
    );
  }
}
