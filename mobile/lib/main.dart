import 'dart:async';
import 'dart:convert' show LineSplitter;
import 'dart:io';
import 'dart:math' as math;

import 'package:clovertap_about/clovertap_about.dart';
import 'package:clovertap_about/app_icon_setting.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import 'monitor.dart';
import 'devices.dart';
import 'follows.dart';
import 'notifications.dart';
import 'session_cache.dart';
import 'model_art/model_art.dart';
import 'model_families.dart'
    show cloverModelFamilyNames, cloverReportedModelFamily, cloverToolBrand, isOpenCodeTool;
import 'user_avatar.dart';

part 'home.dart';
part 'device_overview.dart';
part 'tool_wallet.dart';
part 'wallet_preview.dart';
part 'tool_model_style.dart';
part 'tool_sessions.dart';
part 'conversation.dart';
part 'followup_composer.dart';
part 'theme.dart';
part 'shell.dart';
part 'settings.dart';

void main() => runApp(const CloverTapApp());

class CloverTapApp extends StatefulWidget {
  const CloverTapApp({super.key});

  @override
  State<CloverTapApp> createState() => _CloverTapAppState();
}

class _CloverTapAppState extends State<CloverTapApp>
    with WidgetsBindingObserver {
  final book = DeviceBook();
  final _home = GlobalKey<_MonitorHomeState>();
  final _notices = const AndroidFollowNotices();
  late final SessionFollows _follows;
  late final Future<void> _restored;
  bool _openingNotice = false, _pendingNotice = false;
  CloverTheme _theme = CloverTheme.moe;
  StreamSubscription<dynamic>? _network;
  Timer? _networkSettle;
  String? _networkPath;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    book.addListener(_updateTheme);
    _follows = SessionFollows(book, _notices);
    _restored = book.restore().then((_) => _follows.restore());
    if (Platform.isAndroid) {
      _notices.listen(
        onOpen: () => unawaited(_openNotice()),
        onStop: _follows.nativeStopped,
      );
      unawaited(_openNotice());
    }
    if (Platform.isAndroid) {
      _network = const EventChannel('clovertap/network')
          .receiveBroadcastStream()
          .listen(
        _onNetworkSnapshot,
        onError: (Object _) {
          // Periodic synchronization still handles environments without this event.
        },
      );
    }
  }

  void _onNetworkSnapshot(Object? event) {
    if (event is! String) return;
    _networkSettle?.cancel();
    if (_networkPath == null) {
      _networkPath = event;
    } else if (_networkPath != event) {
      _networkSettle = Timer(const Duration(milliseconds: 300), () {
        _networkPath = event;
        book.networkChanged();
      });
    }
  }

  void _updateTheme() {
    if (mounted && _theme != book.theme) setState(() => _theme = book.theme);
  }

  Future<void> _openNotice() async {
    if (_openingNotice) {
      _pendingNotice = true;
      return;
    }
    _openingNotice = true;
    try {
      await _restored;
      if (!mounted) return;
      final target = await _notices.takeOpen();
      if (target == null || !mounted) return;
      final address = _follows.resolve(target);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _home.currentState
          ?.openNotification(address, target.turn, toolOnly: target.isTool);
    } catch (_) {
      // A notification arriving during shutdown can be retrieved on next start.
    } finally {
      _openingNotice = false;
      if (mounted && _pendingNotice) {
        _pendingNotice = false;
        unawaited(_openNotice());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android reports inactive for the notification shade and permission dialogs.
    if (state == AppLifecycleState.inactive) return;
    final resumed = state == AppLifecycleState.resumed;
    if (_foreground == resumed) return;
    _foreground = resumed;
    book.foreground(resumed);
    _follows.foreground(resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _networkSettle?.cancel();
    unawaited(_network?.cancel());
    if (Platform.isAndroid) _notices.listen();
    _follows.dispose();
    book.removeListener(_updateTheme);
    book.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        onGenerateTitle: _appName,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en'), Locale('zh')],
        theme: cloverThemeData(_theme),
        builder: (context, child) =>
            _FollowScope(follows: _follows, child: child!),
        home: MonitorHome(key: _home, book: book),
      );
}

class _FollowScope extends InheritedWidget {
  const _FollowScope({required this.follows, required super.child});

  final SessionFollows follows;

  static SessionFollows? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FollowScope>()?.follows;

  @override
  bool updateShouldNotify(_FollowScope oldWidget) =>
      follows != oldWidget.follows;
}

String _appName(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'zh' ? '三叶窗' : 'CloverTap';

String _clock(DateTime? date, {bool includeDate = false}) {
  if (date == null) return '—';
  final local = date.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final time = '${two(local.hour)}:${two(local.minute)}';
  if (!includeDate || DateUtils.isSameDay(local, DateTime.now())) return time;
  final year = local.year == DateTime.now().year ? '' : '${local.year}年';
  return '$year${local.month}月${local.day}日 $time';
}

Future<void> _pairScreen(
  BuildContext context,
  DeviceBook book,
  ValueChanged<String> openDevice,
) async {
  final host = await Navigator.of(
    context,
  ).push<String>(MaterialPageRoute(builder: (_) => PairScreen(book: book)));
  if (host != null && context.mounted) openDevice(host);
}

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.book});
  final DeviceBook book;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _text = TextEditingController();
  bool _busy = false;
  bool _remote = false;
  String? _error;

  Future<void> _pair(String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final invite = Pairing.parse(code.trim(), saved: false);
      setState(() => _remote = invite.remoteInvitation);
      final device = await widget.book.pairInvitation(invite);
      if (mounted) Navigator.of(context).pop(_remote ? device.hostId : null);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          MissingRemoteIdentity() => '远程配对码缺少 Iroh 电脑身份，请在电脑重新生成远程配对码。',
          RemotePairingError(cause: ApiError(status: 403 || 410)) =>
            '远程配对码已失效，请在电脑重新生成。',
          RemotePairingError(cause: ApiError(status: 404 || 405)) =>
            '电脑的远程配对入口不可用，请更新电脑端并重新生成配对码。',
          RemotePairingError(cause: PinnedIdentityMismatch()) =>
            '电脑证书校验未通过，请确认二维码来自那台电脑。',
          RemotePairingError() => '远程配对未完成。请检查电脑服务和手机网络，再生成新的远程配对码。',
          FormatException() || TypeError() => '配对码格式不正确，请从电脑重新复制。',
          ApiError(status: 403) => '配对码已失效，请在电脑重新生成。',
          PinnedIdentityMismatch() => '电脑证书校验未通过，请确认二维码来自那台电脑。',
          _ => '连接电脑失败。首次配对请连接同一局域网，或使用 USB。',
        };
      });
    }
  }

  Future<void> _scan() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (code != null && mounted) await _pair(code);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('配对电脑')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                '同一局域网时，在电脑服务窗口输入 pair。手机只用流量时，在电脑输入 pair-remote。',
                style: TextStyle(color: _colors(context).muted, height: 1.5),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('扫描二维码'),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _text,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '手动粘贴配对码'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _busy ? null : () => _pair(_text.text),
                child: const Text('连接'),
              ),
              if (_busy)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const LinearProgressIndicator(),
                      if (_remote)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text('正在建立 Iroh 远程连接'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _finished = false;

  @override
  void dispose() {
    unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('扫描电脑配对码')),
        body: MobileScanner(
          controller: controller,
          onDetect: (capture) {
            if (_finished || !mounted) return;
            for (final barcode in capture.barcodes) {
              final value = barcode.rawValue;
              if (value == null || value.isEmpty) continue;
              try {
                Pairing.parse(value, saved: false);
              } on MissingRemoteIdentity {
                // Let the pairing screen explain what is missing from this QR code.
              } catch (_) {
                continue;
              }
              _finished = true;
              Navigator.of(context).pop(value);
              break;
            }
          },
        ),
      );
}
