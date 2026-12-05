import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:clovertap_about/clovertap_about.dart';
import 'package:clovertap_about/app_icon_setting.dart';
import 'bridge.dart';
import 'tool_portrait.dart';
part 'manage.dart';
part 'phones.dart';
part 'tool_setup.dart';

const channel = MethodChannel('cn.clovertap/desktop');
const _desktopVersion = String.fromEnvironment(
  'FLUTTER_BUILD_NAME',
  defaultValue: '0.4.23',
);
const _desktopBuild = String.fromEnvironment(
  'FLUTTER_BUILD_NUMBER',
  defaultValue: '34',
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

class _Desk extends State<DesktopApp> {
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
    pendingPair = widget.args.contains('--pair-remote');
    channel.setMethodCallHandler((call) async {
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
      await bridge.open(widget.args);
      final initial = await bridge.call('init') as Json;
      update(() {
        info = initial;
        minimal = info['minimal'] == true;
        started = true;
        error = null;
      });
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
      if (op == 'revokePhones') {
        update(() => phones = []);
        announce('已撤销全部手机授权和待用配对码');
      }
      if (value is Json && value.containsKey('phones')) {
        update(() => phones = rows(value['phones']));
      }
      if (value is Json && value.containsKey('running'))
        update(() {
          info = value;
          error = null;
        });
    } catch (e) {
      announce(clean(e));
    } finally {
      update(() => busy = false);
      unawaited(tick());
    }
  }

  void go(int dest) => update(() => section = dest);

  Future<void> requestPair() async {
    if (info['foreign'] == true) {
      announce('端口正由另一进程使用。');
      return;
    }
    if (!running) {
      pendingPair = true;
      await action('start');
    } else
      await action('pair');
  }

  @override
  void dispose() {
    timer?.cancel();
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
      title: '三叶窗 · CloverTap',
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      locale: const Locale('zh', 'CN'),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        scaffoldBackgroundColor: colors.surface,
        fontFamily: 'Microsoft YaHei UI',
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
            final ds = const [
              ('概览', Icons.dashboard_outlined),
              ('本机工具', Icons.terminal),
              ('设置', Icons.tune),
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
                        info['host']?.toString() ?? '本机',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '刷新',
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
              if (error != null) boxText(error!),
              if (info['fault'] != null) boxText(info['fault'].toString()),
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
                        width: 168,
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
                                  label: const Text('收起到托盘'),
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
      const Flexible(
        child: Text(
          '三叶窗',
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
                            ? '端口被其他程序占用'
                            : !started
                            ? (error == null ? '正在确认电脑服务' : '无法确认电脑服务')
                            : running
                            ? '电脑服务运行中'
                            : info['started'] == true && info['fault'] == null
                            ? '电脑服务启动中'
                            : '电脑服务已停止',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (started && info['foreign'] != true)
                        Text(
                          '${info['ip'] ?? '127.0.0.1'}:${info['port'] ?? 47831}'
                          '  ·  ${info['iroh'] == true ? 'Iroh 已就绪' : 'Iroh 未就绪'}',
                        ),
                    ],
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: !canEdit ? null : requestPair,
              style: !minimal ? _toolEntryStyle : null,
              icon: const Icon(Icons.qr_code_2),
              label: const Text('配对新手机'),
            ),
            OutlinedButton(
              onPressed: !canEdit
                  ? null
                  : () => action(info['started'] == true ? 'stop' : 'start'),
              child: Text(info['started'] == true ? '停止服务' : '启动服务'),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 12),
    Card(
      child: ListTile(
        leading: const Icon(Icons.devices),
        title: const Text('已配对手机'),
        subtitle: Text(phones == null ? '启动服务后可查询' : '已配对 ${phones!.length} 台'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => go(2),
      ),
    ),
    group(
      '本机工具',
      action: TextButton(onPressed: () => go(1), child: const Text('管理工具')),
    ),
    toolGrid(c),
  ];
}
