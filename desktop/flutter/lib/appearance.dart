part of 'main.dart';

const _palettes = ['mobile', 'apricot', 'mist', 'lilac'];
const _brightnesses = ['system', 'light', 'dark'];

class _Appearance {
  const _Appearance({
    this.palette = 'mobile',
    this.brightness = 'system',
    this.reduce = false,
  });

  factory _Appearance.fromJson(Object? value) {
    if (value is! Json) return const _Appearance();
    return _Appearance(
      palette: _palettes.contains(value['palette'])
          ? value['palette'] as String
          : 'mobile',
      brightness: _brightnesses.contains(value['brightness'])
          ? value['brightness'] as String
          : 'system',
      reduce: value['reduce'] == true,
    );
  }

  final String palette, brightness;
  final bool reduce;

  _Appearance copyWith({String? palette, String? brightness, bool? reduce}) =>
      _Appearance(
        palette: palette ?? this.palette,
        brightness: brightness ?? this.brightness,
        reduce: reduce ?? this.reduce,
      );

  Json toJson() => {
    'palette': palette,
    'brightness': brightness,
    'reduce': reduce,
  };
}

class _Palette {
  const _Palette({
    required this.paper,
    required this.rail,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.line,
    required this.hover,
    required this.selected,
    required this.accent,
    required this.onAccent,
    required this.hero,
    required this.heroEnd,
    required this.artLine,
    required this.artDisc,
  });

  final Color paper, rail, surface, ink, muted, line, hover, selected;
  final Color accent, onAccent, hero, heroEnd, artLine, artDisc;

  static _Palette resolve(String id, bool dark, {bool minimal = false}) {
    if (minimal) {
      return dark
          ? const _Palette(
              paper: Color(0xff181818),
              rail: Color(0xff222222),
              surface: Color(0xff222222),
              ink: Color(0xfff5f5f5),
              muted: Color(0xffbdbdbd),
              line: Color(0xff454545),
              hover: Color(0xff303030),
              selected: Color(0xff373737),
              accent: Color(0xfff5f5f5),
              onAccent: Color(0xff151515),
              hero: Color(0xff222222),
              heroEnd: Color(0xff222222),
              artLine: Colors.transparent,
              artDisc: Colors.transparent,
            )
          : const _Palette(
              paper: Colors.white,
              rail: Color(0xfff6f6f6),
              surface: Colors.white,
              ink: Color(0xff171717),
              muted: Color(0xff545454),
              line: Color(0xffdedede),
              hover: Color(0xffeeeeee),
              selected: Color(0xffe7e7e7),
              accent: Color(0xff171717),
              onAccent: Colors.white,
              hero: Colors.white,
              heroEnd: Colors.white,
              artLine: Colors.transparent,
              artDisc: Colors.transparent,
            );
    }
    return switch ((id, dark)) {
      ('apricot', false) => const _Palette(
        paper: Color(0xfffaf9f5),
        rail: Color(0xfff3f2eb),
        surface: Color(0xfffffefa),
        ink: Color(0xff222923),
        muted: Color(0xff596159),
        line: Color(0xffe4e3d9),
        hover: Color(0xfff1f2e9),
        selected: Color(0xffe5ecdf),
        accent: Color(0xff28644d),
        onAccent: Color(0xfffffdf7),
        hero: Color(0xffeef0e5),
        heroEnd: Color(0xfff5eee1),
        artLine: Color(0x26526b4b),
        artDisc: Color(0xffe0e8d6),
      ),
      ('apricot', true) => const _Palette(
        paper: Color(0xff1c201c),
        rail: Color(0xff222821),
        surface: Color(0xff242924),
        ink: Color(0xfff0f0e7),
        muted: Color(0xffb2baad),
        line: Color(0xff363e34),
        hover: Color(0xff2b352c),
        selected: Color(0xff334438),
        accent: Color(0xffa3d5b5),
        onAccent: Color(0xff192c21),
        hero: Color(0xff2a372d),
        heroEnd: Color(0xff383a2c),
        artLine: Color(0x37c4d8a9),
        artDisc: Color(0xff53664d),
      ),
      ('mist', false) => const _Palette(
        paper: Color(0xfffcfcfd),
        rail: Color(0xfff1f3f6),
        surface: Colors.white,
        ink: Color(0xff202b3b),
        muted: Color(0xff506071),
        line: Color(0xffdee3ea),
        hover: Color(0xffedf1f5),
        selected: Color(0xffe2ecf9),
        accent: Color(0xff2866b6),
        onAccent: Colors.white,
        hero: Color(0xfff0f3f6),
        heroEnd: Color(0xfff0f3f6),
        artLine: Color(0x3561758e),
        artDisc: Color(0xffdae2ec),
      ),
      ('mist', true) => const _Palette(
        paper: Color(0xff181c22),
        rail: Color(0xff1e232b),
        surface: Color(0xff222831),
        ink: Color(0xffedf1f7),
        muted: Color(0xffb2bdcb),
        line: Color(0xff353e4a),
        hover: Color(0xff293442),
        selected: Color(0xff293d56),
        accent: Color(0xff92bfff),
        onAccent: Color(0xff12253e),
        hero: Color(0xff252c37),
        heroEnd: Color(0xff303b49),
        artLine: Color(0x4a9aabc6),
        artDisc: Color(0xff687585),
      ),
      ('lilac', false) => const _Palette(
        paper: Color(0xfffcfbfd),
        rail: Color(0xfff1eff4),
        surface: Colors.white,
        ink: Color(0xff292638),
        muted: Color(0xff5e5769),
        line: Color(0xffe4e0ea),
        hover: Color(0xfff0edf4),
        selected: Color(0xffebe5f6),
        accent: Color(0xff6451a2),
        onAccent: Colors.white,
        hero: Color(0xfff3f0f6),
        heroEnd: Color(0xfff3f0f6),
        artLine: Color(0x3675658e),
        artDisc: Color(0xffe2dce9),
      ),
      ('lilac', true) => const _Palette(
        paper: Color(0xff1c1a21),
        rail: Color(0xff232029),
        surface: Color(0xff27242f),
        ink: Color(0xfff1edf6),
        muted: Color(0xffc0b6cb),
        line: Color(0xff3d3647),
        hover: Color(0xff332d3e),
        selected: Color(0xff3c3251),
        accent: Color(0xffc2b3f0),
        onAccent: Color(0xff292041),
        hero: Color(0xff2d2935),
        heroEnd: Color(0xff3a3346),
        artLine: Color(0x4db3a3c5),
        artDisc: Color(0xff746b83),
      ),
      (_, true) => const _Palette(
        paper: Color(0xff181818),
        rail: Color(0xff252525),
        surface: Color(0xff252525),
        ink: Color(0xfff2f2f2),
        muted: Color(0xffbcbcbf),
        line: Color(0xff414142),
        hover: Color(0xff2c2c2d),
        selected: Color(0xff343434),
        accent: Color(0xff83d9b7),
        onAccent: Color(0xff10251d),
        hero: Color(0xff262627),
        heroEnd: Color(0xff262627),
        artLine: Color(0x529a9a9c),
        artDisc: Color(0xff5b5b5e),
      ),
      _ => const _Palette(
        paper: Colors.white,
        rail: Color(0xfff6f6f6),
        surface: Color(0xfff6f6f6),
        ink: Color(0xff202124),
        muted: Color(0xff5c5d60),
        line: Color(0xffdcdcdf),
        hover: Color(0xffeeeef0),
        selected: Color(0xffe9e9ea),
        accent: Color(0xff086b52),
        onAccent: Colors.white,
        hero: Color(0xfff4f4f5),
        heroEnd: Color(0xfff4f4f5),
        artLine: Color(0x55939397),
        artDisc: Color(0xffe9e9ea),
      ),
    };
  }
}

extension _DesktopAppearance on _Desk {
  _Palette paletteOf(BuildContext context) => _Palette.resolve(
    appearance.palette,
    Theme.of(context).brightness == Brightness.dark,
    minimal: minimal,
  );

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final p = _Palette.resolve(appearance.palette, dark, minimal: minimal);
    final quiet = !minimal && appearance.palette != 'mobile' ? p.accent : p.ink;
    final colors =
        ColorScheme.fromSeed(
          seedColor: p.accent,
          brightness: brightness,
        ).copyWith(
          primary: p.accent,
          onPrimary: p.onAccent,
          primaryContainer: p.selected,
          onPrimaryContainer: quiet,
          secondaryContainer: p.selected,
          onSecondaryContainer: quiet,
          surface: p.surface,
          onSurface: p.ink,
          onSurfaceVariant: p.muted,
          surfaceContainerLow: p.paper,
          surfaceContainer: p.surface,
          surfaceContainerHigh: p.rail,
          surfaceContainerHighest: p.hover,
          outline: p.muted,
          outlineVariant: p.line,
        );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: p.paper,
      dividerColor: p.line,
      fontFamily: switch (locale.languageCode) {
        'zh' => 'Microsoft YaHei UI',
        'ja' => 'Yu Gothic UI',
        _ => 'Segoe UI',
      },
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: buttonShape,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          foregroundColor: p.ink,
          backgroundColor: p.surface,
          side: BorderSide(color: p.line),
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 13),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: buttonShape,
          foregroundColor: p.muted,
          minimumSize: const Size(36, 36),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: buttonShape,
          foregroundColor: quiet,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 9),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.muted,
        selectedColor: quiet,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: p.surface,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: p.line),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.line),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      pageTransitionsTheme: reduceMotion
          ? const PageTransitionsTheme(
              builders: {TargetPlatform.windows: _InstantPageTransition()},
            )
          : const PageTransitionsTheme(),
      splashFactory: reduceMotion ? NoSplash.splashFactory : null,
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: 340,
      ),
    );
  }

  Widget paletteMenu(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopupMenuButton<String>(
      tooltip: l.palette,
      enabled: started && !savingAppearance && !minimal,
      initialValue: appearance.palette,
      onSelected: (value) =>
          saveAppearance(appearance.copyWith(palette: value)),
      itemBuilder: (_) => [
        for (final id in _palettes)
          PopupMenuItem(
            value: id,
            child: Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: _Palette.resolve(id, dark).accent,
                ),
                const SizedBox(width: 9),
                Expanded(child: Text(l.paletteName(id))),
                if (id == appearance.palette) const Icon(Icons.check, size: 16),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 12, color: paletteOf(context).accent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l.paletteName(appearance.palette),
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down, size: 15),
          ],
        ),
      ),
    );
  }
}

class _InstantPageTransition extends PageTransitionsBuilder {
  const _InstantPageTransition();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
