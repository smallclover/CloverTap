import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:clovertap_about/clovertap_about.dart';
import 'package:clovertap_about/app_icon_setting.dart';
import 'package:clovertap_about/clover_locale.dart';
import 'desktop_strings.dart';
import 'bridge.dart';
import 'tool_portrait.dart';
part 'manage.dart';
part 'phones.dart';
part 'tool_setup.dart';

const channel = MethodChannel('cn.clovertap/desktop');
const _desktopVersion = String.fromEnvironment(
  'FLUTTER_BUILD_NAME',
  defaultValue: '0.4.30',
);
const _desktopBuild = String.fromEnvironment(
  'FLUTTER_BUILD_NUMBER',
  defaultValue: '41',
);
const _iris = Color(0xff684899);
const _irisInk = Color(0xff59427e);
const _irisTint = Color(0xfff1ebfa);
const _irisBorder = Color(0xffd5c7ec);
const _neutralLine = Color(0xffe5e3e7);
void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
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

class _Desk extends State<DesktopApp> with WidgetsBindingObserver {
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
  bool darkIcon = false;
  String? phonesError;
  int section = 0;
  bool busy = false,
      polling = false,
      minimal = false,
      pendingPair = false,
      started = false;
  String? error;
  Timer? timer;
  BuildContext get page => nav.currentContext!;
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
    messages.currentState?.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pendingPair =
        widget.args.contains('--pair') || widget.args.contains('--pair-remote');
    channel.setMethodCallHandler((call) async {
      if (call.method == 'languagesChanged') await systemLanguageChanged();
      if (call.method == 'pair') {
        pendingPair = true;
        await tick();
      }
    });
    unawaited(initialize());
    unawaited(readIcon());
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
        started = true;
        error = null;
      });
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
    }
  }

  Future<void> tick() async {
    if (!started || busy || polling) return;
    polling = true;
    try {
      final state = await bridge.call('info') as Json;
      update(() => info = state);
      if (running) {
        if (pendingPair) {
          pendingPair = false;
          await bridge.call('pair');
        }
        try {
          final latest =
              await bridge.call('read', {'path': '/v2/tool-status'}) as Json;
          if (!busy) update(() => device = latest['device'] as Json? ?? {});
        } catch (_) {
          if (!busy) update(() => device = {});
        }
        if (busy) return;
        try {
          final latest = await bridge.call('listPhones') as Json;
          if (!busy)
            update(() {
              phones = rows(latest['phones']);
              phonesError = null;
            });
        } catch (e) {
          if (!busy)
            update(() {
              phones = null;
              phonesError = clean(e);
            });
        }
      } else {
        update(() {
          device = {};
          phones = null;
          phonesError = null;
        });
      }
    } catch (e) {
      update(() => error = clean(e));
    } finally {
      polling = false;
    }
  }

  Future<void> action(String op, [Json fields = const {}]) async {
    if (busy) return;
    update(() => busy = true);
    try {
      final value = await bridge.call(op, fields);
      if (op == 'revokePhones') announce(l.revokedAll);
      if (op == 'unbindPhones') announce(l.unboundAll);
      if (value is Json && value.containsKey('phones')) {
        update(() => phones = rows(value['phones']));
      }
      if (value is Json && value.containsKey('running'))
        update(() {
          info = value;
          error = null;
        });
    } catch (e) {
      announce(l.diagnostic(clean(e)));
    } finally {
      update(() => busy = false);
      unawaited(tick());
    }
  }

  void go(int dest) => update(() => section = dest);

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
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = minimal
        ? const ColorScheme.light(
            primary: Colors.black,
            onPrimary: Colors.white,
            secondary: Colors.black,
            onSecondary: Colors.white,
            primaryContainer: Color(0xffe8e8e8),
            onPrimaryContainer: Colors.black,
            secondaryContainer: Color(0xffededed),
            onSecondaryContainer: Colors.black,
            surface: Colors.white,
            onSurface: Colors.black,
            onSurfaceVariant: Color(0xff434343),
            outline: Color(0xff777777),
            outlineVariant: Color(0xffdedede),
            surfaceContainerHighest: Color(0xffededed),
            error: Color(0xff333333),
          )
        : const ColorScheme.light(
            primary: _iris,
            onPrimary: Colors.white,
            secondary: _iris,
            primaryContainer: _irisTint,
            onPrimaryContainer: _irisInk,
            secondaryContainer: _irisTint,
            onSecondaryContainer: _irisInk,
            surface: Colors.white,
            onSurface: Color(0xff17161a),
            onSurfaceVariant: Color(0xff57535c),
            outline: Color(0xff79747e),
            outlineVariant: _neutralLine,
            surfaceContainerHighest: Color(0xfff3f2f4),
            error: Color(0xffaa252b),
          );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: nav,
      scaffoldMessengerKey: messages,
      title: l.windowTitle,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: cloverSupportedLocales,
      locale: locale,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        scaffoldBackgroundColor: colors.surface,
        fontFamily: switch (locale.languageCode) {
          'zh' => 'Microsoft YaHei UI',
          'ja' => 'Yu Gothic UI',
          _ => 'Segoe UI',
        },
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xff17161a),
            foregroundColor: Colors.white,
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: colors.surface,
          indicatorColor: colors.secondaryContainer,
        ),
        listTileTheme: ListTileThemeData(
          selectedColor: colors.onSecondaryContainer,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
            side: BorderSide(color: colors.outlineVariant),
          ),
        ),
      ),
      home: Builder(
        builder: (context) => LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 740;
            final ds = [
              (l.overview, Icons.dashboard_outlined),
              (l.tools, Icons.terminal),
              (l.settings, Icons.tune),
            ];
            final gutter = wide ? 34.0 : 18.0;
            final header = Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ds[section].$1,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        info['host']?.toString() ?? l.localComputer,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l.refresh,
                  onPressed: busy
                      ? null
                      : () async {
                          if (!started) {
                            await initialize();
                          } else {
                            await action('refresh');
                          }
                        },
                  icon: const Icon(Icons.refresh),
                ),
              ],
            );
            final feedback = [
              if (error != null) boxText(l.diagnostic(error!)),
              if (info['fault'] != null)
                boxText(l.diagnostic(info['fault'].toString())),
              if (!started && error == null) const LinearProgressIndicator(),
            ];
            final body = CustomScrollView(
              key: PageStorageKey('section-$section'),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 26, gutter, 34),
                  sliver: SliverList.list(
                    children: [
                      if (!wide) ...[brand(), const SizedBox(height: 18)],
                      header,
                      const SizedBox(height: 24),
                      ...feedback,
                      if (section == 0)
                        ...overview(context)
                      else if (section == 1)
                        ...toolPage(context)
                      else
                        ...settingsPage(context),
                    ],
                  ),
                ),
              ],
            );
            return Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    if (wide)
                      SizedBox(
                        width: locale.languageCode == 'zh' ? 168 : 200,
                        child: Material(
                          color: minimal
                              ? const Color(0xfff5f5f5)
                              : const Color(0xfffaf9fb),
                          child: Column(
                            children: [
                              const SizedBox(height: 30),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: brand(),
                              ),
                              const SizedBox(height: 36),
                              for (int i = 0; i < ds.length; i++)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  child: ListTile(
                                    leading: Icon(ds[i].$2),
                                    title: Text(ds[i].$1),
                                    selected: i == section,
                                    selectedTileColor:
                                        colors.secondaryContainer,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    onTap: () => go(i),
                                  ),
                                ),
                              const Spacer(),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: TextButton.icon(
                                  onPressed: () => channel.invokeMethod('hide'),
                                  icon: const Icon(Icons.keyboard_arrow_down),
                                  label: Text(l.hideToTray),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Expanded(child: body),
                  ],
                ),
              ),
              bottomNavigationBar: wide
                  ? null
                  : NavigationBar(
                      selectedIndex: section,
                      onDestinationSelected: (i) => go(i),
                      destinations: ds
                          .map(
                            (d) => NavigationDestination(
                              icon: Icon(d.$2),
                              label: d.$1,
                            ),
                          )
                          .toList(),
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget brand() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          darkIcon ? 'assets/icons/black.png' : 'assets/icons/white.png',
          package: 'clovertap_about',
          width: 38,
          height: 38,
          excludeFromSemantics: true,
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          l.brand,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );

  Widget group(String title, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 24, 0, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
        ?action,
      ],
    ),
  );
  Widget boxText(String message) => Card(
    child: Padding(padding: const EdgeInsets.all(18), child: Text(message)),
  );
  List<Widget> overview(BuildContext c) => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 24,
          runSpacing: 15,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.computer,
                  size: 30,
                  color: Theme.of(c).colorScheme.primary,
                ),
                const SizedBox(width: 13),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info['foreign'] == true
                            ? l.portBusy
                            : !started
                            ? (error == null
                                  ? l.checkingService
                                  : l.checkFailed)
                            : running
                            ? l.serviceRunning
                            : info['started'] == true && info['fault'] == null
                            ? l.serviceStarting
                            : l.serviceStopped,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (started && info['foreign'] != true)
                        Text(
                          '${lanAddresses.isEmpty ? l.lanUnavailable : l.lanReady}  ·  $remoteStatus',
                        ),
                    ],
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: canEdit ? requestPair : null,
              style: !minimal ? _toolEntryStyle : null,
              icon: const Icon(Icons.qr_code_2),
              label: Text(l.pair),
            ),
            OutlinedButton(
              onPressed: !canEdit
                  ? null
                  : () => action(info['started'] == true ? 'stop' : 'start'),
              child: Text(
                info['started'] == true ? l.stopService : l.startService,
              ),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 12),
    Card(
      child: ListTile(
        leading: const Icon(Icons.devices),
        title: Text(l.pairedPhones),
        subtitle: Text(
          phones == null ? l.startToView : l.pairedCount(phones!.length),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => go(2),
      ),
    ),
    group(
      l.tools,
      action: TextButton(onPressed: () => go(1), child: Text(l.manageTools)),
    ),
    toolGrid(c),
  ];
}
