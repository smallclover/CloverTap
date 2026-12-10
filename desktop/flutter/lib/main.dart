import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:clovertap_about/clovertap_about.dart';
import 'package:clovertap_about/app_icon_setting.dart';
import 'package:clovertap_about/clover_locale.dart';
import 'package:clovertap_about/model_families.dart';
import 'desktop_strings.dart';
import 'bridge.dart';
import 'tool_portrait.dart';
part 'appearance.dart';
part 'dashboard.dart';
part 'manage.dart';
part 'phones.dart';
part 'tool_setup.dart';

const channel = MethodChannel('cn.clovertap/desktop');
const _desktopVersion = String.fromEnvironment(
  'FLUTTER_BUILD_NAME',
  defaultValue: '0.4.40',
);
const _desktopBuild = String.fromEnvironment(
  'FLUTTER_BUILD_NUMBER',
  defaultValue: '51',
);
void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString(
      'assets/desktop/xiaoye.LICENSE',
    );
    yield LicenseEntryWithLineBreaks(['CloverTap · 小叶报信'], license);
  });
  runApp(DesktopApp(arguments));
}

class DesktopApp extends StatefulWidget {
  const DesktopApp(this.args, {super.key, this.serviceBridge});
  final DesktopBridge? serviceBridge;
  final List<String> args;
  @override
  State<DesktopApp> createState() => _Desk();
}

extension _LocalizedState on State {
  DesktopStrings get l => DesktopStrings(Localizations.localeOf(context));
}

enum _Section { overview, tools, pairedDevices, settings }

class _Desk extends State<DesktopApp>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String preference = 'system';
  List<Locale>? windowsLocales;
  bool savingLanguage = false;
  Locale get locale => resolveCloverLocale(
    preference,
    windowsLocales ?? WidgetsBinding.instance.platformDispatcher.locales,
  );
  DesktopStrings get l => DesktopStrings(locale);

  Future<void> readLanguages({bool startup = false}) async {
    try {
      final settings = await channel.invokeMapMethod<String, dynamic>(
        'getLanguages',
      );
      if (!mounted || settings == null) return;
      final languages = (settings['locales'] as List)
          .whereType<String>()
          .map((tag) => Locale(tag.split('-').first.toLowerCase()))
          .toList();
      update(() {
        windowsLocales = languages.isEmpty ? null : languages;
        if (startup) preference = settings['preference'] as String? ?? 'system';
      });
    } on Exception {
      // Flutter also reports platform locales when a native preference is unavailable.
    }
  }

  Future<void> syncLanguage() async {
    final strings = l;
    try {
      await channel.invokeMethod<void>('setLabels', [
        strings.windowTitle,
        strings.openApp,
        strings.pair,
        strings.exitApp,
      ]);
    } on Exception {
      /* The Windows channel is optional in widget tests. */
    }
    if (started) {
      try {
        await bridge.call('uiLocale', {'language': locale.languageCode});
      } catch (e) {
        if (mounted) announce(l.diagnostic(clean(e)));
      }
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    unawaited(systemLanguageChanged());
  }

  Future<void> systemLanguageChanged() async {
    if (!mounted) return;
    await readLanguages();
    if (mounted && preference == 'system') {
      setState(() {});
      await syncLanguage();
    }
  }

  Future<void> chooseLanguage(String next) async {
    if (savingLanguage || next == preference) return;
    update(() => savingLanguage = true);
    try {
      await channel.invokeMethod<void>('saveLanguage', next);
      if (!mounted) return;
      update(() => preference = next);
      await syncLanguage();
    } on Exception {
      if (mounted) announce(l.saveLanguageFailed);
    } finally {
      update(() => savingLanguage = false);
    }
  }

  late final bridge = widget.serviceBridge ?? DesktopBridge();
  final nav = GlobalKey<NavigatorState>(),
      messages = GlobalKey<ScaffoldMessengerState>();
  Json info = {}, device = {};
  List<Json>? phones;
  List<Json>? lastKnownPhones;
  _Appearance appearance = const _Appearance();
  bool savingAppearance = false;
  bool reduceMotion = false;
  bool nativeReduceMotion = false;
  late final greeting = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 470),
  );
  bool darkIcon = false;
  String? phonesError;
  _Section section = _Section.overview;
  int pollGeneration = 0;
  bool initializing = false;
  bool busy = false,
      polling = false,
      minimal = false,
      pendingPair = false,
      started = false;
  String? error;
  Timer? timer;
  List<Json> get tools => rows(info['tools']);
  List<String> get roots =>
      (info['roots'] as List? ?? []).whereType<String>().toList();
  bool get running => info['running'] == true;
  bool get canEdit => !busy && info['valid'] == true && info['foreign'] != true;
  void update(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  String clean(Object e) => e
      .toString()
      .replaceFirst('Bad state: ', '')
      .replaceFirst('Exception: ', '');
  void announce(String text) {
    messages.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
        snackBarAnimationStyle: reduceMotion
            ? AnimationStyle.noAnimation
            : null,
      );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pendingPair =
        widget.args.contains('--pair') || widget.args.contains('--pair-remote');
    channel.setMethodCallHandler((call) async {
      if (call.method == 'languagesChanged') await systemLanguageChanged();
      if (call.method == 'motionChanged') await readWindowMotion();
      if (call.method == 'pair') {
        pendingPair = true;
        await tick();
      }
    });
    unawaited(initialize());
    unawaited(readIcon());
    reduceMotion = motionDisabled;
    unawaited(readWindowMotion());
  }

  Future<void> readIcon() async {
    try {
      final dark = await channel.invokeMethod<bool>('getDarkIcon');
      if (dark != null) update(() => darkIcon = dark);
    } on Exception {
      // The icon preference tile retries a failed native read.
    }
  }

  Future<void> initialize() async {
    if (initializing) return;
    initializing = true;
    try {
      await readLanguages(startup: true);
      if (!mounted) return;
      await syncLanguage();
      await bridge.open(widget.args);
      final initial =
          await bridge.call('init', {'language': locale.languageCode}) as Json;
      update(() {
        info = initial;
        minimal = info['minimal'] == true;
        appearance = _Appearance.fromJson(info['appearance']);
        started = true;
        error = null;
      });
      syncMotion();
      unawaited(syncWindowTheme());
      await syncLanguage();
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 2), (_) => tick());
      unawaited(tick());
      final queued = await channel
          .invokeMethod<bool>('ready')
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (queued == true) {
        pendingPair = true;
        unawaited(tick());
      }
    } catch (e) {
      update(() => error = clean(e));
    } finally {
      initializing = false;
    }
  }

  Future<void> tick() async {
    if (!started || busy || polling) return;
    polling = true;
    final generation = pollGeneration;
    bool current() => mounted && generation == pollGeneration;
    try {
      final state = await bridge.call('info') as Json;
      if (!current()) return;
      update(() {
        info = state;
        error = null;
      });
      if (running) {
        if (pendingPair) {
          pendingPair = false;
          await bridge.call('pair');
        }
        if (!current()) return;
        try {
          final latest =
              await bridge.call('read', {'path': '/v2/tool-status'}) as Json;
          if (current()) update(() => device = latest['device'] as Json? ?? {});
        } catch (_) {
          if (current()) update(() => device = {});
        }
        if (!current()) return;
        try {
          final latest = await bridge.call('listPhones') as Json;
          if (current()) {
            update(() {
              phones = rows(latest['phones']);
              lastKnownPhones = phones;
              phonesError = null;
            });
          }
        } catch (e) {
          if (current()) {
            update(() {
              phones = null;
              phonesError = clean(e);
            });
          }
        }
      } else {
        update(() {
          device = {};
          phones = null;
          phonesError = null;
        });
      }
    } catch (e) {
      if (current()) {
        update(() {
          error = clean(e);
          phones = null;
          phonesError = error;
        });
      }
    } finally {
      polling = false;
      if (!current() && mounted && !busy) unawaited(tick());
    }
  }

  Future<void> action(String op, [Json fields = const {}]) async {
    if (busy) return;
    // A poll issued before this operation can still return after it.
    pollGeneration++;
    update(() => busy = true);
    try {
      final value = await bridge.call(op, fields);
      switch (op) {
        case 'refresh':
          announce(l.refreshed);
          respond();
        case 'start':
          announce(l.startRequested);
          respond();
        case 'stop':
          announce(l.serviceStopped);
          respond();
        case 'pair':
          respond();
      }
      if (op == 'revokePhones') announce(l.revokedAll);
      if (op == 'unbindPhones') announce(l.unboundAll);
      if (value is Json && value.containsKey('phones')) {
        update(() {
          phones = rows(value['phones']);
          lastKnownPhones = phones;
          phonesError = null;
        });
      }
      if (value is Json && value.containsKey('running')) {
        update(() {
          info = value;
          error = null;
          if (!running) {
            phones = null;
            phonesError = null;
          }
        });
      }
    } catch (e) {
      announce(l.diagnostic(clean(e)));
    } finally {
      update(() => busy = false);
      unawaited(tick());
    }
  }

  void go(_Section dest) {
    if (section != dest) update(() => section = dest);
  }

  Future<void> refresh() => started ? action('refresh') : initialize();

  bool get motionDisabled =>
      appearance.reduce ||
      nativeReduceMotion ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;

  @override
  void didChangeAccessibilityFeatures() => syncMotion();

  @override
  void didChangePlatformBrightness() => unawaited(syncWindowTheme());

  Future<void> readWindowMotion() async {
    try {
      final disabled = await channel.invokeMethod<bool>('getReduceMotion');
      if (mounted && disabled != null) {
        nativeReduceMotion = disabled;
        syncMotion();
      }
    } on Exception {
      // Use the platform dispatcher when the native channel is unavailable.
    }
  }

  void syncMotion() {
    final next = motionDisabled;
    if (next) greeting.reset();
    if (reduceMotion != next) update(() => reduceMotion = next);
  }

  void respond() {
    if (!reduceMotion && !minimal) greeting.forward(from: 0);
  }

  ThemeMode get themeMode => switch (appearance.brightness) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> syncWindowTheme() async {
    final dark = switch (themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark,
    };
    try {
      await channel.invokeMethod<void>('setTitleDark', dark);
    } on Exception {
      // Native decorations are not available in widget tests.
    }
  }

  Future<void> saveAppearance(_Appearance next) async {
    if (!started ||
        savingAppearance ||
        next.brightness == appearance.brightness &&
            next.palette == appearance.palette &&
            next.reduce == appearance.reduce)
      return;
    update(() => savingAppearance = true);
    try {
      await bridge.call('appearance', next.toJson());
      if (!mounted) return;
      update(() => appearance = next);
      syncMotion();
      unawaited(syncWindowTheme());
    } catch (e) {
      announce(l.diagnostic(clean(e)));
    } finally {
      update(() => savingAppearance = false);
    }
  }

  Future<void> requestPair() async {
    if (running) {
      await action('pair');
    } else {
      pendingPair = true;
      await action('start');
    }
  }

  List<String> get lanAddresses =>
      (info['lanUrls'] as List? ?? const []).whereType<String>().map((url) {
        final uri = Uri.parse(url);
        return '${uri.host}:${uri.port}';
      }).toList();

  String get remoteStatus => switch (info['remoteState']) {
    'ready' => l.remoteReady,
    'starting' => l.remoteStarting,
    'stopped' => l.remoteStopped,
    _ => l.remoteUnavailable,
  };

  @override
  void dispose() {
    timer?.cancel();
    greeting.dispose();
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    navigatorKey: nav,
    scaffoldMessengerKey: messages,
    title: l.windowTitle,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: cloverSupportedLocales,
    locale: locale,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    themeMode: themeMode,
    themeAnimationDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: Builder(builder: dashboard),
  );
}
