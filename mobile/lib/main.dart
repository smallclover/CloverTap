import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:clovertap_about/clovertap_about.dart';
import 'package:clovertap_about/app_icon_setting.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show OverflowBoxFit, RenderAbstractViewport, ScrollDirection;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:clovertap_about/clover_locale.dart';
import 'mobile_copy.dart';
import 'monitor.dart';
import 'devices.dart';
import 'follows.dart';
import 'notifications.dart';
import 'model_art/model_art.dart';
import 'model_families.dart'
    show
        ToolCardModel,
        ToolCardModelSource,
        cloverReportedModelFamily,
        cloverBundledToolMarks,
        cloverToolBrand,
        isOpenCodeTool;
import 'user_avatar.dart';
import 'design/clover_design.dart';
import 'design/clover_panel.dart';
import 'features/devices/device_groups.dart';
import 'features/devices/device_status_metric.dart';
import 'features/pairing/pair_screen.dart';
import 'features/sessions/conversation_markdown.dart';
import 'features/sessions/conversation_reply.dart';
import 'features/sessions/followup_presentation.dart';
import 'features/sessions/reader_panels.dart';
import 'features/sessions/reader_menu.dart';
import 'features/sessions/reader_turn_order.dart';
import 'features/sessions/session_search.dart';
import 'features/sessions/turn_directory.dart';

export 'features/sessions/turn_directory.dart' show TurnDirectory;

export 'features/pairing/pair_screen.dart' show PairScreen, ScanScreen;

part 'home.dart';
part 'device_overview.dart';
part 'design/model_card_art.dart';
part 'features/devices/device_banner.dart';
part 'tool_wallet.dart';
part 'character_gallery.dart';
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
  Locale _locale = resolveCloverLocale(
      null, WidgetsBinding.instance.platformDispatcher.locales);
  String _language = 'system';
  CloverTheme _theme = CloverTheme.moe;
  CloverAppearance _appearance = CloverAppearance.light;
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
    final available = snapshot.isNotEmpty;
    _networkSettle?.cancel();
    if (_networkPath == null) {
      _networkPath = snapshot;
      if (cellularOnly || !available) {
        book.networkChanged(cellularOnly: cellularOnly, available: available);
      }
    } else if (_networkPath != snapshot) {
      _networkSettle = Timer(const Duration(milliseconds: 150), () {
        _networkPath = snapshot;
        book.networkChanged(cellularOnly: cellularOnly, available: available);
      });
    }
  }

  (String, String)? _nativeLocale;
  void _syncNativeLocale() {
    if (!Platform.isAndroid || book.loading || book.loadFailed) return;
    final resolved = resolveCloverLocale(
        book.language, WidgetsBinding.instance.platformDispatcher.locales);
    final next = (book.language, resolved.languageCode);
    if (next == _nativeLocale) return;
    _nativeLocale = next;
    unawaited(const MethodChannel('clovertap/notifications').invokeMethod<void>(
      'setDisplayLocale',
      {'preference': next.$1, 'language': next.$2},
    ).catchError((Object _) {
      if (_nativeLocale == next) _nativeLocale = null;
    }));
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    final next = resolveCloverLocale(_language, locales ?? const []);
    if (next != _locale)
      setState(() => MobileCopy.activeLocale = _locale = next);
    _syncNativeLocale();
  }

  void _updateTheme() {
    _syncNativeLocale();
    if (mounted &&
        (_theme != book.theme ||
            _appearance != book.appearance ||
            _language != book.language)) {
      setState(() {
        _theme = book.theme;
        _appearance = book.appearance;
        _language = book.language;
        MobileCopy.activeLocale = _locale = resolveCloverLocale(
            _language, WidgetsBinding.instance.platformDispatcher.locales);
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
      await _home.currentState?.openNotification(
        address ?? (target.isTool ? null : target.address),
        target.turn,
        toolOnly: target.isTool,
        completion: target.completion,
        turnOrder: target.turnOrder,
      );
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
        theme: cloverThemeData(_theme, appearance: _appearance),
        themeAnimationDuration:
            _theme == CloverTheme.moe ? Duration.zero : kThemeAnimationDuration,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: Theme.of(context).appBarTheme.systemOverlayStyle!,
          child: SessionFollowsScope(follows: _follows, child: child!),
        ),
        home: MonitorHome(key: _home, book: book),
      );
}

class SessionFollowsScope extends InheritedWidget {
  const SessionFollowsScope(
      {super.key, required this.follows, required super.child});

  final SessionFollows follows;

  static SessionFollows? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SessionFollowsScope>()
      ?.follows;

  @override
  bool updateShouldNotify(SessionFollowsScope oldWidget) =>
      follows != oldWidget.follows;
}

String _appName(BuildContext context) => MobileCopy.clovertap.of(context);

String _clock(DateTime? date, {bool includeDate = false}) {
  if (date == null) return '—';
  final local = date.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final time = '${two(local.hour)}:${two(local.minute)}';
  if (!includeDate || DateUtils.isSameDay(local, DateTime.now())) return time;
  final year = local.year == DateTime.now().year
      ? ''
      : MobileCopy.yearPrefix.format([local.year]);
  return MobileCopy.dateAndTime.format([year, local.month, local.day, time]);
}
