part of 'main.dart';

typedef _CloverColors = ({
  Color ink,
  Color muted,
  Color paper,
  Color surface,
  Color tint,
  Color selected,
  Color line,
  Color accent,
  Color hero,
  Color signal,
});

const _moeColors = (
  ink: Color(0xff211e26),
  muted: Color(0xff64616c),
  paper: Colors.white,
  surface: Colors.white,
  tint: Color(0xfff6f5f7),
  selected: Color(0xfff1ebfa),
  line: Color(0xffe6e4e9),
  accent: Color(0xff6444a4),
  hero: Color(0xff29252f),
  signal: Color(0xffe4d6fb),
);

const _moeSelectionBorder = Color(0xffd5c7ec);
const _moePressed = Color(0xff44394e);
const _moeDisabled = Color(0xff77737d);
const _moeLive = (ink: Color(0xff196746), fill: Color(0xffe8f5ec));
const _moeHistory = (
  ink: Color(0xff80551b),
  fill: Color(0xfffbf3e2),
  line: Color(0xffe1cea9),
);
const _moeError = (ink: Color(0xffa03b46), fill: Color(0xfffbeef0));

const _simpleColors = (
  ink: Color(0xff151515),
  muted: Color(0xff555555),
  paper: Colors.white,
  surface: Colors.white,
  tint: Color(0xfff2f2f2),
  selected: Color(0xffe6e6e6),
  line: Color(0xffd7d7d7),
  accent: Color(0xff151515),
  hero: Color(0xff1a1a1a),
  signal: Color(0xffeeeeee),
);

_CloverColors _colors(BuildContext context) =>
    Theme.of(context).colorScheme.primary == _moeColors.accent
        ? _moeColors
        : _simpleColors;

ThemeData cloverThemeData(CloverTheme theme) {
  final moe = theme == CloverTheme.moe;
  final sk = moe ? _moeColors : _simpleColors;
  final scheme = ColorScheme.fromSeed(
    seedColor: sk.accent,
    dynamicSchemeVariant:
        moe ? DynamicSchemeVariant.tonalSpot : DynamicSchemeVariant.monochrome,
  ).copyWith(
    primary: sk.accent,
    onPrimary: Colors.white,
    primaryContainer: sk.selected,
    onPrimaryContainer: moe ? sk.accent : sk.hero,
    secondary: sk.accent,
    onSecondary: Colors.white,
    secondaryContainer: sk.selected,
    onSecondaryContainer: sk.ink,
    tertiary: sk.accent,
    onTertiary: Colors.white,
    tertiaryContainer: moe ? sk.selected : sk.tint,
    onTertiaryContainer: moe ? sk.accent : sk.ink,
    error: moe ? _moeError.ink : sk.hero,
    onError: Colors.white,
    errorContainer: moe ? _moeError.fill : sk.selected,
    onErrorContainer: moe ? _moeError.ink : sk.ink,
    surface: sk.surface,
    onSurface: sk.ink,
    onSurfaceVariant: sk.muted,
    outline: sk.muted,
    outlineVariant: sk.line,
    surfaceTint: Colors.transparent,
    surfaceBright: sk.surface,
    surfaceDim: sk.tint,
    surfaceContainerLowest: sk.surface,
    surfaceContainerLow: sk.paper,
    surfaceContainer: sk.tint,
    surfaceContainerHigh: sk.tint,
    surfaceContainerHighest: sk.selected,
    inverseSurface: sk.hero,
    onInverseSurface: Colors.white,
    inversePrimary: sk.signal,
    primaryFixed: sk.selected,
    primaryFixedDim: sk.signal,
    onPrimaryFixed: sk.ink,
    onPrimaryFixedVariant: sk.hero,
    secondaryFixed: sk.tint,
    secondaryFixedDim: sk.selected,
    onSecondaryFixed: sk.ink,
    onSecondaryFixedVariant: sk.hero,
    tertiaryFixed: sk.tint,
    tertiaryFixedDim: sk.selected,
    onTertiaryFixed: sk.ink,
    onTertiaryFixedVariant: sk.hero,
  );
  final outline = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
    side: BorderSide(color: sk.line),
  );
  final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.disabled)) return null;
    if (states.contains(WidgetState.pressed) ||
        states.contains(WidgetState.focused)) {
      return sk.selected;
    }
    return states.contains(WidgetState.hovered) ? sk.tint : null;
  });
  final controlInk = WidgetStateProperty.resolveWith<Color>((states) {
    if (states.contains(WidgetState.disabled)) return _moeDisabled;
    if (states.contains(WidgetState.selected) ||
        states.contains(WidgetState.focused)) {
      return sk.accent;
    }
    return sk.ink;
  });
  BorderSide buttonBorder(Set<WidgetState> states, {required bool outlined}) {
    if (states.contains(WidgetState.focused)) {
      return BorderSide(color: sk.accent, width: 2);
    }
    if (outlined && !states.contains(WidgetState.disabled)) {
      return BorderSide(color: sk.line);
    }
    return BorderSide.none;
  }

  OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: sk.paper,
    focusColor: moe ? sk.selected : null,
    highlightColor: moe ? sk.selected : null,
    hoverColor: moe ? sk.tint : null,
    appBarTheme: AppBarTheme(
      backgroundColor: sk.paper,
      foregroundColor: sk.ink,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: sk.surface,
      indicatorColor: sk.selected,
      elevation: 0,
    ),
    cardTheme: CardThemeData(color: sk.surface, shape: outline, elevation: 0),
    popupMenuTheme: PopupMenuThemeData(color: sk.surface, shape: outline),
    dialogTheme: DialogThemeData(backgroundColor: sk.surface, shape: outline),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: sk.surface,
      modalBackgroundColor: sk.surface,
      dragHandleColor: moe ? const Color(0xffd8d4dd) : sk.muted,
    ),
    filledButtonTheme: moe
        ? FilledButtonThemeData(
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) return sk.tint;
                if (states.contains(WidgetState.pressed)) return _moePressed;
                return sk.hero;
              }),
              foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.disabled)
                      ? _moeDisabled
                      : Colors.white),
              overlayColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.focused) ||
                          states.contains(WidgetState.hovered)
                      ? Colors.white.withValues(alpha: .10)
                      : Colors.transparent),
              side: WidgetStateProperty.resolveWith(
                  (states) => buttonBorder(states, outlined: false)),
            ),
          )
        : null,
    textButtonTheme: moe
        ? TextButtonThemeData(
            style: ButtonStyle(
              foregroundColor: controlInk,
              overlayColor: overlay,
              side: WidgetStateProperty.resolveWith(
                  (states) => buttonBorder(states, outlined: false)),
            ),
          )
        : null,
    outlinedButtonTheme: moe
        ? OutlinedButtonThemeData(
            style: ButtonStyle(
              foregroundColor: controlInk,
              overlayColor: overlay,
              backgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.disabled) ? sk.tint : sk.surface),
              side: WidgetStateProperty.resolveWith(
                  (states) => buttonBorder(states, outlined: true)),
            ),
          )
        : null,
    iconButtonTheme: moe
        ? IconButtonThemeData(
            style: ButtonStyle(
                foregroundColor: controlInk,
                overlayColor: overlay,
                side: WidgetStateProperty.resolveWith(
                    (states) => buttonBorder(states, outlined: false))),
          )
        : null,
    textSelectionTheme: moe
        ? TextSelectionThemeData(
            cursorColor: sk.accent,
            selectionColor: sk.selected,
            selectionHandleColor: sk.accent,
          )
        : null,
    listTileTheme: moe
        ? ListTileThemeData(
            selectedColor: sk.accent,
            selectedTileColor: sk.selected,
          )
        : null,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: sk.surface,
      enabledBorder: inputBorder(sk.line),
      focusedBorder: inputBorder(sk.accent, 2),
      disabledBorder: moe ? inputBorder(sk.line) : null,
      errorBorder: moe ? inputBorder(_moeError.ink) : null,
      focusedErrorBorder: moe ? inputBorder(_moeError.ink, 2) : null,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: sk.selected,
      foregroundColor: sk.ink,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: sk.hero,
      contentTextStyle: const TextStyle(color: Colors.white),
      actionTextColor: sk.signal,
    ),
  );
}
