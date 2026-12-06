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

import 'package:clovertap_about/clover_locale.dart';
import 'mobile_copy.dart';
import 'monitor.dart';
import 'devices.dart';
import 'follows.dart';
import 'notifications.dart';
import 'session_cache.dart';
import 'model_art/model_art.dart';
import 'model_families.dart'
    show cloverModelFamilyNames, cloverModelFamilyName, cloverReportedModelFamily, cloverToolBrand, isOpenCodeTool;
import 'user_avatar.dart';

part 'home.dart';
part 'device_overview.dart';
part 'tool_wallet.dart';
part 'wallet_preview.dart';
part 'tool_model_style.dart';
part 'tool_sessions.dart';
part 'conversation.dart';
part 'followup_composer.dart';
part 'codex_interactions.dart';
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
  Locale _locale = resolveCloverLocale(null, WidgetsBinding.instance.platformDispatcher.locales);
  String _language = 'system';
  CloverTheme _theme = CloverTheme.moe;
  StreamSubscription<dynamic>? _network;
  Timer? _networkSettle;
  String? _networkPath;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MobileCopy.activeLocale = _locale;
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
    if (event is! Map || event['key'] is! String) return;
    final snapshot = event['key'] as String;
    final cellularOnly = event['cellularOnly'] == true;
    _networkSettle?.cancel();
    if (_networkPath == null) {
      _networkPath = snapshot;
      if (cellularOnly) book.networkChanged(cellularOnly: true);
    } else if (_networkPath != snapshot) {
      _networkSettle = Timer(const Duration(milliseconds: 300), () {
        _networkPath = snapshot;
        book.networkChanged(cellularOnly: cellularOnly);
      });
    }
  }

  (String, String)? _nativeLocale;
  void _syncNativeLocale() {
    if (!Platform.isAndroid || book.loading || book.loadFailed) return;
    final resolved = resolveCloverLocale(book.language, WidgetsBinding.instance.platformDispatcher.locales);
    final next = (book.language, resolved.languageCode);
    if (next == _nativeLocale) return;
    _nativeLocale = next;
    unawaited(const MethodChannel('clovertap/notifications').invokeMethod<void>(
      'setDisplayLocale', {'preference': next.$1, 'language': next.$2},
    ).catchError((Object _) { if (_nativeLocale == next) _nativeLocale = null; }));
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    final next = resolveCloverLocale(_language, locales ?? const []);
    if (next != _locale) setState(() => MobileCopy.activeLocale = _locale = next);
    _syncNativeLocale();
  }

  void _updateTheme() {
    _syncNativeLocale();
    if (mounted && (_theme != book.theme || _language != book.language)) {
      setState(() {
        _theme = book.theme;
        _language = book.language;
        MobileCopy.activeLocale = _locale = resolveCloverLocale(_language, WidgetsBinding.instance.platformDispatcher.locales);
      });
    }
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
        supportedLocales: cloverSupportedLocales,
        locale: _locale,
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
    MobileCopy.clovertap.of(context);

String _clock(DateTime? date, {bool includeDate = false}) {
  if (date == null) return '—';
  final local = date.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final time = '${two(local.hour)}:${two(local.minute)}';
  if (!includeDate || DateUtils.isSameDay(local, DateTime.now())) return time;
  final year = local.year == DateTime.now().year ? '' : MobileCopy.yearPrefix.format([local.year]);
  return MobileCopy.dateAndTime.format([year, local.month, local.day, time]);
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
  String? _lastScan;
  MobileCopy? _error;

  Future<void> _pair(String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final device = await widget.book.pair(code);
      if (mounted) Navigator.of(context).pop(device.hostId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          PairingIdentityUnavailable() ||
          RemotePairingError(cause: PairingIdentityUnavailable()) =>
            MobileCopy.pairingKeyUnavailable,
          ApiError(status: 404 || 405) =>
            MobileCopy.pairingEndpointUnavailable,
          MissingRemoteIdentity() => MobileCopy.pairingIdentityMissing,
          RemotePairingError(cause: ApiError(status: 403 || 410)) =>
            MobileCopy.generateNewPairingCode,
          RemotePairingError(cause: ApiError(status: 404 || 405)) =>
            MobileCopy.pairingEndpointUnavailable,
          RemotePairingError(cause: PinnedIdentityMismatch()) =>
            MobileCopy.pairingCertificateMismatch,
          RemotePairingError() => MobileCopy.pairingRetrySameCode,
          FormatException() || TypeError() => MobileCopy.pasteNewPairingCode,
          ApiError(status: 403) => MobileCopy.expiredPairingCode,
          PinnedIdentityMismatch() => MobileCopy.pairingCertificateMismatch,
          _ => MobileCopy.computerUnreachable,
        };
      });
    }
  }

  Future<void> _scan() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (code == null || !mounted) return;
    _text.clear();
    _lastScan = code;
    await _pair(code);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(MobileCopy.pairPhone.of(context))),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                MobileCopy.pairOnDesktopHelp.of(context),
                style: TextStyle(color: _colors(context).muted, height: 1.5),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: Text(MobileCopy.scanQrCode.of(context)),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _text,
                enabled: !_busy,
                onChanged: (_) => _lastScan = null,
                autocorrect: false,
                enableSuggestions: false,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(labelText: MobileCopy.pastePairingCode.of(context)),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!.of(context),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _busy ? null : () => _pair(_text.text.trim().isEmpty
                    ? _lastScan ?? '' : _text.text),
                child: Text(MobileCopy.connect.of(context)),
              ),
              if (_busy)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: const LinearProgressIndicator(),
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
        appBar: AppBar(title: Text(MobileCopy.scanPairingCode.of(context))),
        body: MobileScanner(
          controller: controller,
          errorBuilder: (context, error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(error.errorCode == MobileScannerErrorCode.permissionDenied
                  ? MobileCopy.cameraPermissionHelp.of(context) : MobileCopy.cameraUnavailableHelp.of(context)),
            ),
          ),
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
