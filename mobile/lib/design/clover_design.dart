import 'package:flutter/material.dart';

typedef CloverPalette = ({
  Color ink,
  Color muted,
  Color paper,
  Color surface,
  Color tint,
  Color selected,
  Color group,
  Color metric,
  Color marker,
  Color line,
  Color accent,
  Color hero,
  Color signal,
});

const cloverMoePalette = (
  ink: Color(0xff202124),
  muted: Color(0xff5c5d60),
  paper: Colors.white,
  surface: Color(0xfff6f6f6),
  tint: Color(0xffe9e9ea),
  selected: Color(0xffe9e9ea),
  group: Color(0xffeeeef0),
  metric: Color(0xfff4f4f5),
  marker: Color(0xff939397),
  line: Color(0xffdcdcdf),
  accent: Color(0xff086b52),
  hero: Color(0xff086b52),
  signal: Color(0xff83d9b7),
);

const cloverMinimalPalette = (
  ink: Color(0xff151515),
  muted: Color(0xff555555),
  paper: Colors.white,
  surface: Colors.white,
  tint: Color(0xfff2f2f2),
  selected: Color(0xffe6e6e6),
  group: Color(0xfff2f2f2),
  metric: Color(0xfff5f5f5),
  marker: Color(0xff999999),
  line: Color(0xffd7d7d7),
  accent: Color(0xff151515),
  hero: Color(0xff1a1a1a),
  signal: Color(0xffeeeeee),
);

const cloverDarkPalette = (
  ink: Color(0xfff2f2f2),
  muted: Color(0xffbcbcbf),
  paper: Color(0xff181818),
  surface: Color(0xff252525),
  tint: Color(0xff343434),
  selected: Color(0xff343434),
  group: Color(0xff2c2c2d),
  metric: Color(0xff262627),
  marker: Color(0xff9a9a9c),
  line: Color(0xff414142),
  accent: Color(0xff83d9b7),
  hero: Color(0xff83d9b7),
  signal: Color(0xff78d4ac),
);

const _cloverDarkMinimalPalette = (
  ink: Color(0xfff5f3f7),
  muted: Color(0xffc3bdcb),
  paper: Color(0xff171719),
  surface: Color(0xff2d3036),
  tint: Color(0xff25262b),
  selected: Color(0xff46474d),
  group: Color(0xff25262b),
  metric: Color(0xff303034),
  marker: Color(0xff99999c),
  line: Color(0xff50515b),
  accent: Color(0xffe9e8ed),
  hero: Color(0xfff4f3f5),
  signal: Color(0xffbab9c2),
);

class CloverThemeMarker extends ThemeExtension<CloverThemeMarker> {
  const CloverThemeMarker({required this.moe});

  final bool moe;

  @override
  CloverThemeMarker copyWith({bool? moe}) =>
      CloverThemeMarker(moe: moe ?? this.moe);

  @override
  CloverThemeMarker lerp(CloverThemeMarker? other, double t) =>
      other == null || t < .5 ? this : other;
}

bool isCloverMoe(BuildContext context) =>
    Theme.of(context).extension<CloverThemeMarker>()?.moe ?? false;

CloverPalette cloverPaletteOf(BuildContext context) =>
    cloverPaletteFor(Theme.of(context).brightness, moe: isCloverMoe(context));

CloverPalette cloverPaletteFor(Brightness brightness, {required bool moe}) {
  if (brightness == Brightness.dark) {
    return moe ? cloverDarkPalette : _cloverDarkMinimalPalette;
  }
  return moe ? cloverMoePalette : cloverMinimalPalette;
}

const cloverMoePressed = Color(0xff08674f);
const cloverMoeLive = (ink: Color(0xff086b52), fill: Color(0xfff6f6f6));

double cloverPageInset(BuildContext context) =>
    MediaQuery.sizeOf(context).width <= 370 ? 14 : 20;

abstract final class CloverSpacing {
  static const tight = 8.0;
  static const related = 12.0;
  static const panel = 16.0;
  static const section = 20.0;
  static const control = 48.0;
}

TextStyle cloverHeading(double size) => TextStyle(
      fontSize: size,
      height: 1.22,
      fontWeight: FontWeight.w700,
      letterSpacing: size >= 24 ? -size * .055 : -.35,
    );

const cloverBody = TextStyle(fontSize: 14, height: 1.5);
const cloverCaption = TextStyle(fontSize: 12, height: 1.45);

TextTheme cloverMoeTypography(TextTheme base) => base.copyWith(
      headlineLarge: base.headlineLarge?.merge(cloverHeading(32)),
      headlineMedium: base.headlineMedium?.merge(cloverHeading(28)),
      headlineSmall: base.headlineSmall?.merge(cloverHeading(24)),
      titleLarge: base.titleLarge?.merge(cloverHeading(20)),
      titleMedium: base.titleMedium?.merge(cloverHeading(16)),
      bodyMedium: base.bodyMedium?.merge(cloverBody),
      bodySmall: base.bodySmall?.merge(cloverCaption),
    );

class CloverSegments<T> extends StatelessWidget {
  const CloverSegments({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(colors.paper, colors.line, .55),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final option in options.entries)
                Flexible(
                  child: Semantics(
                    selected: selected == option.key,
                    child: TextButton(
                      onPressed: onSelected == null
                          ? null
                          : () => onSelected!(option.key),
                      style: TextButton.styleFrom(
                        backgroundColor:
                            selected == option.key ? colors.surface : null,
                        foregroundColor: selected == option.key
                            ? colors.accent
                            : colors.muted,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: labelStyle?.copyWith(
                          fontSize: 13,
                          fontWeight: selected == option.key
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      child: Text(option.value, textAlign: TextAlign.center),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
