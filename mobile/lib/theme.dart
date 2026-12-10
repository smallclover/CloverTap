part of 'main.dart';

const _moeSelectionBorder = Color(0xff939397);
const _moePressed = cloverMoePressed;
const _moeDisabled = Color(0xff77737d);
const _moeLive = cloverMoeLive;
const _moeError = (ink: Color(0xffa03b46), fill: Color(0xfffbeef0));

CloverPalette _colors(BuildContext context) => cloverPaletteOf(context);

({Color ink, Color fill}) _liveColors(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? (ink: const Color(0xff83d9b7), fill: const Color(0xff252525))
        : _moeLive;

({Color ink, Color fill}) _errorColors(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return (ink: scheme.error, fill: scheme.errorContainer);
}

/// The approved phone prototype changes pages immediately and animates the
/// controls inside each page independently.
class _DirectPageTransition extends PageTransitionsBuilder {
  const _DirectPageTransition();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      child;
}

ThemeData cloverThemeData(
  CloverTheme theme, {
  CloverAppearance appearance = CloverAppearance.light,
}) {
  final moe = theme == CloverTheme.moe;
  final dark = appearance == CloverAppearance.dark;
  final brightness = dark ? Brightness.dark : Brightness.light;
  final sk = cloverPaletteFor(brightness, moe: moe);
  final onAccent = dark && moe
      ? const Color(0xff10251d)
      : dark
          ? sk.paper
          : Colors.white;
  final disabled = dark ? sk.muted : _moeDisabled;
  final error = dark
      ? (ink: const Color(0xffffb4bc), fill: const Color(0xff532a35))
      : _moeError;
  final scheme = ColorScheme.fromSeed(
    seedColor: sk.accent,
    brightness: brightness,
    dynamicSchemeVariant:
        moe ? DynamicSchemeVariant.tonalSpot : DynamicSchemeVariant.monochrome,
  ).copyWith(
    primary: sk.accent,
    onPrimary: onAccent,
    primaryContainer: sk.selected,
    onPrimaryContainer: moe ? sk.accent : sk.hero,
    secondary: sk.accent,
    onSecondary: onAccent,
    secondaryContainer: sk.selected,
    onSecondaryContainer: sk.ink,
    tertiary: sk.accent,
    onTertiary: onAccent,
    tertiaryContainer: moe ? sk.selected : sk.tint,
    onTertiaryContainer: moe ? sk.accent : sk.ink,
    error: error.ink,
    onError: onAccent,
    errorContainer: error.fill,
    onErrorContainer: error.ink,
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
    inverseSurface: moe ? sk.ink : sk.hero,
    onInverseSurface: moe ? sk.paper : onAccent,
    inversePrimary: dark ? sk.paper : sk.signal,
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
    if (states.contains(WidgetState.disabled)) return disabled;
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

  final data = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [CloverThemeMarker(moe: moe)],
    pageTransitionsTheme: moe
        ? const PageTransitionsTheme(builders: {
            TargetPlatform.android: _DirectPageTransition(),
          })
        : null,
    scaffoldBackgroundColor: sk.paper,
    splashFactory: moe ? NoSplash.splashFactory : null,
    focusColor: moe ? sk.selected : null,
    highlightColor: moe ? sk.selected : null,
    hoverColor: moe ? sk.tint : null,
    appBarTheme: AppBarTheme(
      backgroundColor: sk.paper,
      foregroundColor: sk.ink,
      systemOverlayStyle:
          (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: sk.paper,
        systemNavigationBarDividerColor: sk.paper,
      ),
      scrolledUnderElevation: 0,
      titleTextStyle: cloverHeading(20).copyWith(color: sk.ink),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: moe ? sk.paper : sk.surface,
      indicatorColor: sk.selected,
      elevation: 0,
    ),
    cardTheme: CardThemeData(color: sk.surface, shape: outline, elevation: 0),
    popupMenuTheme: PopupMenuThemeData(color: sk.surface, shape: outline),
    dialogTheme: DialogThemeData(backgroundColor: sk.surface, shape: outline),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: sk.surface,
      modalBackgroundColor: sk.surface,
      dragHandleColor: dark ? sk.muted : sk.line,
    ),
    filledButtonTheme: moe
        ? FilledButtonThemeData(
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) return sk.tint;
                if (states.contains(WidgetState.pressed)) {
                  return dark ? const Color(0xff7ed0b0) : _moePressed;
                }
                return sk.hero;
              }),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.disabled) ? disabled : onAccent,
              ),
              overlayColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused) ||
                        states.contains(WidgetState.hovered)
                    ? onAccent.withValues(alpha: .10)
                    : Colors.transparent,
              ),
              side: WidgetStateProperty.resolveWith(
                (states) => buttonBorder(states, outlined: false),
              ),
            ),
          )
        : null,
    textButtonTheme: moe
        ? TextButtonThemeData(
            style: ButtonStyle(
              foregroundColor: controlInk,
              overlayColor: overlay,
              side: WidgetStateProperty.resolveWith(
                (states) => buttonBorder(states, outlined: false),
              ),
            ),
          )
        : null,
    outlinedButtonTheme: moe
        ? OutlinedButtonThemeData(
            style: ButtonStyle(
              foregroundColor: controlInk,
              overlayColor: overlay,
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? sk.tint
                    : sk.surface,
              ),
              side: WidgetStateProperty.resolveWith(
                (states) => buttonBorder(states, outlined: true),
              ),
            ),
          )
        : null,
    iconButtonTheme: moe
        ? IconButtonThemeData(
            style: ButtonStyle(
              foregroundColor: controlInk,
              overlayColor: overlay,
              side: WidgetStateProperty.resolveWith(
                (states) => buttonBorder(states, outlined: false),
              ),
            ),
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
      errorBorder: inputBorder(error.ink),
      focusedErrorBorder: inputBorder(error.ink, 2),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: sk.selected,
      foregroundColor: sk.ink,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(color: scheme.onInverseSurface),
      actionTextColor: moe
          ? (dark ? cloverMoePalette.accent : cloverDarkPalette.accent)
          : dark
              ? sk.paper
              : sk.signal,
    ),
  );
  return moe
      ? data.copyWith(textTheme: cloverMoeTypography(data.textTheme))
      : data;
}
