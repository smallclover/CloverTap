import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/follows.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/mobile_copy.dart';
import 'package:agent_monitor/model_art/model_art.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/notifications.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../device_book_test.dart'
    show FakeApi, FakeHost, a, fixturePairingBody, invite;

const _portable =
    'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
const _frame = ValueKey('preview-frame');
const _bodyFont = 'PreviewUI';
const _cjkFont = 'PreviewCjk';
const _sessionTitle = '检查手机首页布局';
const _narrowMarkdown = '''
| 范围 | Flutter 入口 |
| --- | --- |
| 设备首页 | [device_overview.dart](https://example.test/device_overview.dart) 负责页头、设备分组和整卡进入工具卡包。 |
| 真实设备筛选 | [device_groups.dart](https://example.test/device_groups.dart) 从 `Monitor` 的实际连接状态分组。重新确认连接时保留设备原位，在线计数只统计已确认在线的设备。 |

```dart
final source = 'mobile/lib/features/devices/device_status_filter_grouping_policy.dart';
```
''';
DateTime _sampleTime(int hour, int minute, {int daysAgo = 0}) {
  final today = DateTime.now();
  return DateTime(today.year, today.month, today.day - daysAgo, hour, minute);
}

typedef _Tool = ({String id, String name, String family, String model});

const _codex = (id: 'codex', name: 'Codex', family: 'gpt', model: 'GPT-5.2');
const _opencode = (
  id: 'opencode',
  name: 'OpenCode',
  family: 'qwen',
  model: 'Qwen3-Coder',
);
const _claude = (
  id: 'claude-code',
  name: 'Claude Code',
  family: 'claude',
  model: 'Claude Sonnet 4.5',
);

const _characterRoles = [
  'gpt',
  'claude',
  'qwen',
  'grok',
  'gemini',
  'deepseek',
  'glm',
  'kimi',
  'minimax',
  'mistral',
  'llama',
  'hunyuan',
  'mimo',
  'seed',
  'doubao',
  'opencode',
  'terminal',
];

_Tool _characterTool(String id) => switch (id) {
      'gpt' => _codex,
      'claude' => _claude,
      'opencode' => (id: id, name: 'OpenCode', family: '', model: ''),
      'terminal' => (id: 'portable', name: 'Terminal', family: '', model: ''),
      _ => (id: id, name: id, family: id, model: id),
    };

class _PreviewHost extends FakeHost {
  _PreviewHost(super.name, this.sharedTools);

  final List<_Tool> sharedTools;

  @override
  Json get device => {
        ...super.device,
        'platform': 'win32',
        'projects': [
          {'id': 'preview-studio', 'name': 'agent-monitor'},
          {'id': 'preview-atlas', 'name': 'character-atlas'},
        ],
        'tools': [
          for (final tool in sharedTools)
            {
              'id': tool.id,
              'name': tool.name,
              'status': 'ready',
              if (tool == _codex)
                'capabilities': {
                  'history': true,
                  'followup': true,
                  'codexInteractive': true,
                  'activity': true,
                  'completion': true,
                },
            },
        ],
        'toolModels': {
          for (final tool in sharedTools)
            if (tool.model.isNotEmpty)
              tool.id: {
                'modelId': tool.model,
                'modelFamily': tool.family,
                'modelSource': 'reported',
                'source': tool == _codex ? 'active' : 'recent',
              },
        },
      };

  @override
  List<Json> get sessions => [
        for (final tool in sharedTools)
          {
            'id': tool == _codex ? 'same-thread' : 'preview-${tool.id}',
            'project': 'agent-monitor',
            'projectId': 'preview-studio',
            'source': tool == _codex ? 'codex-local' : tool.id,
            'tool': {'id': tool.id, 'name': tool.name},
            'title': tool == _codex ? _sessionTitle : '整理设计稿',
            'status': tool == _codex ? 'running' : 'completed',
            if (tool.model.isNotEmpty) ...{
              'modelId': tool.model,
              'modelFamily': tool.family,
              'modelSource': 'reported',
            },
            'updatedAt': _sampleTime(9, 41).toIso8601String(),
          },
        if (sharedTools.contains(_codex))
          {
            'id': 'earlier',
            'project': 'character-atlas',
            'projectId': 'preview-atlas',
            'source': 'codex-local',
            'tool': {'id': _codex.id, 'name': _codex.name},
            'title': '调整角色图鉴头像栏',
            'status': 'completed',
            'modelId': 'GPT-5.1',
            'modelFamily': _codex.family,
            'modelSource': 'reported',
            'updatedAt': _sampleTime(18, 24, daysAgo: 1).toIso8601String(),
          },
      ];
}

class _PreviewApi extends FakeApi {
  _PreviewApi(super.pairing, super.host, {required this.sessionReview});

  final bool sessionReview;

  @override
  Future<Json> fetch(String path,
      {Map<String, String>? query, Json? body, bool authorized = true}) {
    if (path.endsWith('/earlier') && !host.offline) {
      return Future.value({
        'epoch': 'preview-atlas',
        'revision': 1,
        'reset': true,
        'hasEarlier': false,
        'turns': [
          {
            'id': 'avatar-rail',
            'order': 0,
            'status': 'completed',
            if (sessionReview) ...{
              'modelId': 'gpt-6.2-sol',
              'modelSource': 'selected',
            },
            'messages': [
              {
                'id': 'rail-reply',
                'role': 'assistant',
                'phase': 'final',
                'text': sessionReview
                    ? _narrowMarkdown
                    : '头像沿舞台左侧排列，近景和全身两种视图都给面部留出了空间。'
              }
            ]
          },
        ],
      });
    }
    if (path.endsWith('/interactions') && !host.offline) {
      if (sessionReview && path.endsWith('/earlier/interactions')) {
        return Future.value({'pending': <Json>[]});
      }
      return Future.value({
        'pending': [
          {
            'id': 'preview-approval',
            'kind': 'command',
            'command': 'flutter test',
            'cwd': 'agent-monitor',
            'canApprove': true
          }
        ],
      });
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }

  @override
  AccessPath get access => host.offline ? AccessPath.offline : AccessPath.lan;

  @override
  Object followupRouteFor(Json metadata) => followupRoute;
}

Future<void> _loadFont(String family, String path,
    [List<String> additional = const []]) async {
  final font = FontLoader(family);
  for (final face in [path, ...additional]) {
    font.addFont(File(face).readAsBytes().then(ByteData.sublistView));
  }
  await font.load();
}

ThemeData _previewTheme(DeviceBook book) {
  final theme = cloverThemeData(book.theme, appearance: book.appearance);
  TextTheme applyFonts(TextTheme text) =>
      text.apply(fontFamily: _bodyFont, fontFamilyFallback: [_cjkFont]);
  return theme.copyWith(
    platform: TargetPlatform.android,
    textTheme: applyFonts(theme.textTheme),
    primaryTextTheme: applyFonts(theme.primaryTextTheme),
    appBarTheme: theme.appBarTheme.copyWith(
      titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: _bodyFont,
        fontFamilyFallback: [_cjkFont],
      ),
    ),
  );
}

Future<void> _writePng(ui.Image image, File file) async {
  try {
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    await file.writeAsBytes(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
    );
  } finally {
    image.dispose();
  }
}

Future<void> _writeOverview(Directory output) async {
  const width = 1518;
  const height = 820;
  const margin = 22.0;
  const cardWidth = 352.0;
  const top = 54.0;
  const screens = [
    ('device-home', '设备首页'),
    ('device-stack-dark', '工具卡包叠放'),
    ('settings', '设置'),
    ('character-gallery', '日间外框与星夜舞台'),
  ];
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xfff1f1f2), BlendMode.src);
  final screenshots = <ui.Image>[];
  try {
    for (final (index, (file, title)) in screens.indexed) {
      final image = await decodeImageFromList(
        await File('${output.path}/$file.png').readAsBytes(),
      );
      screenshots.add(image);
      final left = margin + index * (cardWidth + margin);
      final destination = Rect.fromLTWH(
        left,
        top,
        cardWidth,
        cardWidth * image.height / image.width,
      );
      final frame =
          RRect.fromRectAndRadius(destination, const Radius.circular(12));
      final label = TextPainter(
        text: TextSpan(
          text: title,
          style: const TextStyle(
            fontFamily: _cjkFont,
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: Color(0xff202124),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(left + (cardWidth - label.width) / 2, 20));
      label.dispose();
      canvas
        ..save()
        ..clipRRect(frame)
        ..drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          destination,
          Paint()..filterQuality = FilterQuality.medium,
        )
        ..restore()
        ..drawRRect(
          frame,
          Paint()
            ..color = const Color(0xffdcdcdf)
            ..style = PaintingStyle.stroke,
        );
    }
    final picture = recorder.endRecording();
    try {
      await _writePng(
        await picture.toImage(width, height),
        File('${output.path}/overview.png'),
      );
    } finally {
      picture.dispose();
    }
  } finally {
    for (final screenshot in screenshots) {
      screenshot.dispose();
    }
  }
}

Future<void> _capture(
  WidgetTester tester,
  Directory output,
  String name,
  Finder ready,
) async {
  // Image asset loading and decoding use native callbacks. Give them a real
  // event loop between fake frames, including art added when the catalog loads.
  var idleFrames = 0;
  for (var frame = 0; frame < 120; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final idle = ready.evaluate().length == 1 &&
        PaintingBinding.instance.imageCache.pendingImageCount == 0;
    idleFrames = idle ? idleFrames + 1 : 0;
    if (idleFrames >= 8) break;
  }
  expect(
    idleFrames,
    greaterThanOrEqualTo(8),
    reason: 'Artwork did not finish loading for $name',
  );
  expect(tester.takeException(), isNull);
  await _writeFrame(tester, output, name);
}

Future<void> _writeFrame(
  WidgetTester tester,
  Directory output,
  String name,
) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_frame),
  );
  await tester.runAsync(() async {
    await _writePng(
      await boundary.toImage(pixelRatio: 2),
      File('${output.path}/$name.png'),
    );
  });
  expect(tester.takeException(), isNull);
}

Future<List<Color>> _frameColors(
    WidgetTester tester, List<Offset> points) async {
  final frame = tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
  return (await tester.runAsync(() async {
    final image = await frame.toImage();
    try {
      final rgba = (await image.toByteData())!;
      return points.map((point) {
        final index = (point.dy.floor() * image.width + point.dx.floor()) * 4;
        return Color.fromARGB(255, rgba.getUint8(index),
            rgba.getUint8(index + 1), rgba.getUint8(index + 2));
      }).toList();
    } finally {
      image.dispose();
    }
  }))!;
}

Map<String, Object> _elementGeometry(
  WidgetTester tester,
  Map<String, Finder> elements,
) {
  Map<String, double> bounds(Element element) {
    final rect = tester.getRect(find.byElementPredicate(
      (candidate) => identical(candidate, element),
    ));
    return {
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    };
  }

  return {
    for (final MapEntry(:key, value: finder) in elements.entries)
      key: finder.evaluate().map(bounds).toList(),
  };
}

void main() {
  testWidgets('exports production screens using synthetic phone data', (
    tester,
  ) async {
    final environment = Platform.environment;
    final characterReview =
        environment['CLOVER_PREVIEW_CHARACTER_REVIEW'] == '1';
    final blinkReview = environment['CLOVER_PREVIEW_BLINK_REVIEW'] == '1';
    final albumLayoutReview = environment['CLOVER_PREVIEW_ALBUM_LAYOUT'] == '1';
    final width =
        double.tryParse(environment['CLOVER_PREVIEW_WIDTH'] ?? '') ?? 390;
    final sessionReview = environment['CLOVER_PREVIEW_SESSION_REVIEW'] == '1';
    final motionPath = environment['CLOVER_PREVIEW_FRAMES'];
    final motionOutput = motionPath == null ? null : Directory(motionPath);
    final systemFonts = '${environment['SystemRoot'] ?? 'C:/Windows'}/Fonts';
    final output = Directory(
      environment['CLOVER_PREVIEW_OUTPUT'] ??
          '../docs/mobile-preview/${sessionReview ? 'session-050' : 'neutral-048'}',
    );
    await tester.runAsync(() async {
      final cjkPath = environment['CLOVER_PREVIEW_CJK_FONT'] ??
          '$systemFonts/Noto Sans SC (TrueType).otf';
      final extraCjkFaces = environment.containsKey('CLOVER_PREVIEW_CJK_FONT')
          ? <String>[]
          : [
              '$systemFonts/Noto Sans SC Medium (TrueType).otf',
              '$systemFonts/Noto Sans SC Bold (TrueType).otf'
            ];
      await _loadFont(
        _bodyFont,
        environment['CLOVER_PREVIEW_UI_FONT'] ?? '$systemFonts/segoeui.ttf',
        environment.containsKey('CLOVER_PREVIEW_UI_FONT')
            ? []
            : ['$systemFonts/seguisb.ttf', '$systemFonts/segoeuib.ttf'],
      );
      await _loadFont(_cjkFont, cjkPath, extraCjkFaces);
      // Section counts request this family explicitly.
      await _loadFont(
        'monospace',
        sessionReview ? '$systemFonts/consola.ttf' : cjkPath,
      );
      // The character caption requests a serif face.
      await _loadFont(
          'Georgia',
          environment['CLOVER_PREVIEW_SERIF_FONT'] ??
              '$systemFonts/georgiai.ttf');
      await _loadFont(
          'SimSun',
          environment['CLOVER_PREVIEW_CJK_SERIF_FONT'] ??
              '$systemFonts/simsun.ttc');
      if (albumLayoutReview) {
        await _loadFont(
            'serif', '$systemFonts/georgia.ttf', ['$systemFonts/simsun.ttc']);
      }
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      await output.create(recursive: true);
      await motionOutput?.create(recursive: true);
    });
    expect(tester.takeException(), isNull);

    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = Size(width * 2, 1688);
    if (albumLayoutReview) {
      tester.view.padding = const FakeViewPadding(top: 52, bottom: 18);
      addTearDown(tester.view.resetPadding);
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    MobileCopy.activeLocale = const Locale('zh', 'CN');
    FlutterSecureStorage.setMockInitialValues({});
    const iconChannel = MethodChannel('clovertap/app_icon');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(iconChannel, (call) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(iconChannel, null));
    const notices = MethodChannel('clovertap/notifications');
    messenger.setMockMethodCallHandler(
        notices,
        (call) async => {
              'enabled': true,
              'runningEnabled': true,
              'completedEnabled': true,
            });
    addTearDown(() => messenger.setMockMethodCallHandler(notices, null));
    final hosts = {
      a: _PreviewHost(
          '工作室电脑',
          characterReview
              ? _characterRoles.map(_characterTool).toList()
              : [_codex, _claude])
        ..turnFixture = _previewConversation(sessionReview: sessionReview),
      _portable: _PreviewHost('便携电脑', [_opencode]),
    };
    final book = DeviceBook(
      pairingBody: fixturePairingBody,
      buildApi: (pairing) => _PreviewApi(
        pairing,
        hosts[pairing.pin]!,
        sessionReview: sessionReview,
      ),
      cache: SessionCache(
        directory: () async => throw StateError('Preview uses in-memory data'),
      ),
    )..foreground(false);
    addTearDown(book.dispose);

    await book.restore();
    await book.setPortraitMotionSeconds(3);
    for (final (index, pin) in hosts.keys.indexed) {
      final device = await book.pair(invite(pin, '192.0.2.${index + 1}'));
      await device.sync();
      if (pin == _portable) {
        hosts[pin]!.offline = true;
        await device.sync();
        device.lastOnline = DateTime(2026, 12, 8, 11, 24);
      } else {
        device.foreground(true);
        await device.refreshSession(
            device.sessions.firstWhere((s) => s.id == 'earlier'));
      }
    }
    final follows = SessionFollows(book, const AndroidFollowNotices());
    addTearDown(follows.dispose);
    await follows.restore();

    await tester.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: ListenableBuilder(
          listenable: book,
          builder: (context, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: _previewTheme(book),
            builder: (context, child) =>
                SessionFollowsScope(follows: follows, child: child!),
            home: MonitorHome(book: book),
          ),
        ),
      ),
    );

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    Future<void> openMenu(String label) async {
      await tap(find.byKey(const ValueKey('home-more')));
      await tap(find.text(label));
    }

    final desktop = find.byKey(const ValueKey('device-banner-$a'));
    final card = find.byKey(const ValueKey('wallet-card-codex'));
    final stack = find.byKey(const ValueKey('wallet-stack-toggle'));
    final session = find.text(_sessionTitle);
    final choice = find.byKey(const ValueKey('appearance-dark'));
    final launcherRow = find.widgetWithText(ListTile, '应用图标');
    final reader = find.byKey(const ValueKey('session-reader-timeline'));
    final galleryArt = find.byKey(const ValueKey('gallery-hero-artwork-qwen'));
    final stage = find.byKey(const ValueKey('gallery-stage'));
    final call = find.byKey(const ValueKey('gallery-call'));
    final pose = find.byKey(const ValueKey('gallery-answer-pose'));
    final eyes = find.byKey(const ValueKey('gallery-eye-shut'));
    final halfEyes = find.byKey(const ValueKey('gallery-eye-half'));
    if (albumLayoutReview) {
      Finder entry(String key) => find.byKey(ValueKey(key));
      final oldPlatform = debugDefaultTargetPlatformOverride;
      final oldShadows = debugDisableShadows;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      debugDisableShadows = false;
      try {
        for (final appearance in CloverAppearance.values) {
          await book.setAppearance(appearance);
          await tester.pumpAndSettle();
          final mode = appearance.name;
          await tap(entry('home-more'));
          await _capture(
              tester, output, '$mode-home-menu', entry('home-card-album'));
          await tap(find.text('角色图鉴'));
          await _capture(tester, output, '$mode-gallery-close', galleryArt);
          await tester.tap(call);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 336));
          expect(tester.widget<FadeTransition>(eyes).opacity.value, 1);
          await _writeFrame(tester, output, '$mode-gallery-call');
          await tap(entry('gallery-lens-full'));
          await _capture(tester, output, '$mode-gallery-full', galleryArt);
          await back();
          await openMenu('收藏卡册');
          final gpt = entry('album-card-gpt');
          await _capture(tester, output, '$mode-album-wall', gpt);
          await tap(gpt);
          final card = entry('album-card-drag');
          await _capture(tester, output, '$mode-card-gpt', card);
          final drag = await tester.startGesture(tester.getCenter(card));
          await drag.moveBy(const Offset(64, 32));
          await tester.pump();
          await _writeFrame(tester, output, '$mode-card-gpt-drag');
          await drag.up();
          await tester.pumpAndSettle();
          await back();
          await tap(entry('album-card-claude'));
          await tap(entry('album-edition-special'));
          await _capture(tester, output, '$mode-card-claude-special', card);
          final cardRect = tester.getRect(card);
          await tap(entry('album-credits'));
          expect(tester.getRect(card), cardRect);
          await back();
          await back();
        }
      } finally {
        debugDefaultTargetPlatformOverride = oldPlatform;
        debugDisableShadows = oldShadows;
        for (final device in book.devices) {
          device.foreground(false);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
      return;
    }
    if (characterReview) {
      final measurements = <String, Object>{};
      final narrow = width <= 320;
      if (blinkReview) await book.setPortraitMotionSeconds(0);
      final lensFull = find.byKey(const ValueKey('gallery-lens-full'));
      final lensClose = find.byKey(const ValueKey('gallery-lens-close'));
      final galleryHero = find.byKey(const ValueKey('gallery-hero'));

      double opacity(Finder lid) =>
          tester.widget<FadeTransition>(lid).opacity.value;

      Future<void> blinkFrames({
        required String name,
        required Future<void> Function() trigger,
        required Finder half,
        required Finder shut,
        required List<int> times,
      }) async {
        await trigger();
        await tester.pump();
        const states = ['open', 'half', 'shut', 'reset'];
        var previous = 0;
        for (final (index, ms) in times.indexed) {
          await tester.pump(Duration(milliseconds: ms - previous));
          if (index == 1) {
            expect(opacity(half), greaterThan(.5), reason: name);
            expect(opacity(shut), lessThan(.5), reason: name);
          } else if (index == 2) {
            expect(opacity(shut), greaterThan(.5), reason: name);
          } else {
            expect(opacity(half), 0, reason: name);
            expect(opacity(shut), 0, reason: name);
          }
          final filename = '$name-${states[index]}';
          measurements[filename] = _elementGeometry(tester, {'eye': half});
          await _writeFrame(tester, output, filename);
          previous = ms;
        }
      }

      for (final appearance in CloverAppearance.values) {
        final mode = appearance.name;
        await tap(find.byKey(const ValueKey('nav-settings')));
        if (appearance == CloverAppearance.dark) await tap(choice);
        for (final tone in CloverAppearance.values) {
          final button = find.byKey(ValueKey('appearance-${tone.name}'));
          final portrait = tester.widget<Image>(
            find.descendant(of: button, matching: find.byType(Image)),
          );
          expect((portrait.image as AssetImage).assetName,
              'assets/character_art/xiaoye-${tone.name}.webp');
        }
        await _capture(tester, output, 'settings-$mode', choice);
        await tap(find.byKey(const ValueKey('nav-devices')));
        if (!narrow) await openMenu('角色图鉴');
        for (final id in narrow ? <String>[] : _characterRoles) {
          final key = id == 'terminal' ? 'unknown' : id;
          final tile = find.byKey(ValueKey('gallery-thumb-$key'));
          final image = find.byKey(ValueKey('gallery-hero-artwork-$key'));
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          await tap(tile);
          await _capture(tester, output, '$mode-close-$id', image);
          measurements['$mode-close-$id'] = _elementGeometry(tester, {
            'stage': stage,
            'artboard': galleryHero,
            'image': image,
          });
          if (blinkReview && appearance == CloverAppearance.light) {
            await blinkFrames(
              name: 'blink-near-$id',
              trigger: () => tester.tap(call),
              half: halfEyes,
              shut: eyes,
              times: [0, 280, 336, 900],
            );
          }
          await tap(lensFull);
          await _capture(tester, output, '$mode-full-$id', image);
          measurements['$mode-full-$id'] = _elementGeometry(tester, {
            'stage': stage,
            'artboard': galleryHero,
            'image': image,
          });
          if (blinkReview && appearance == CloverAppearance.light) {
            await blinkFrames(
              name: 'blink-full-$id',
              trigger: () => tester.tap(call),
              half: halfEyes,
              shut: eyes,
              times: [0, 280, 336, 900],
            );
          }
          await tap(lensClose);
          if (!blinkReview &&
              const ['gpt', 'claude', 'qwen'].contains(id) &&
              appearance == CloverAppearance.light) {
            await tester.tap(call);
            await tester.pump();
            var previous = 0;
            for (final ms in [0, 280, 336, 900]) {
              await tester.pump(Duration(milliseconds: ms - previous));
              await _writeFrame(tester, output, 'call-$id-$ms');
              previous = ms;
            }
          }
        }
        if (!narrow) await back();
        await tap(desktop);
        final viewport = find.byType(Scrollable).first;
        for (final id in _characterRoles) {
          final tool = _characterTool(id);
          final walletCard = find.byKey(ValueKey('wallet-card-${tool.id}'));
          final frame = find.descendant(
              of: walletCard, matching: find.byType(CloverStationPortrait));
          final image = find.byKey(ValueKey('wallet-character-$id'));
          await tester.scrollUntilVisible(walletCard, 200,
              scrollable: viewport);
          await tester.pumpAndSettle();
          await _capture(tester, output, '$mode-wallet-$id', image);
          measurements['$mode-wallet-$id'] = _elementGeometry(tester, {
            'card': walletCard,
            'viewport': frame,
            'image': image,
          });
          if (blinkReview && !narrow && appearance == CloverAppearance.light) {
            final half = find.descendant(
                of: frame,
                matching: find.byKey(const ValueKey('station-portrait-half')));
            final shut = find.descendant(
                of: frame,
                matching: find.byKey(const ValueKey('station-portrait-shut')));
            await Scrollable.ensureVisible(tester.element(frame),
                alignment: .1);
            await tester.pumpAndSettle();
            final bounds = tester.getRect(frame);
            await blinkFrames(
              name: 'blink-wallet-$id',
              trigger: () =>
                  tester.tapAt(Offset(bounds.center.dx, bounds.top + 74)),
              half: half,
              shut: shut,
              times: [0, 220, 300, 830],
            );
          }
        }
        await tester.scrollUntilVisible(stack, -260, scrollable: viewport);
        await tester.pumpAndSettle();
        final firstImage = find.byKey(const ValueKey('wallet-character-gpt'));
        final spreadCard = tester.getRect(card);
        final spreadImage =
            tester.getRect(firstImage).shift(-spreadCard.topLeft);
        await tester.tap(stack);
        await tester.pump();
        var previous = 0;
        for (final ms in [0, 80, 160, 260]) {
          await tester.pump(Duration(milliseconds: ms - previous));
          final stackingCard = tester.getRect(card);
          expect(stackingCard.size, spreadCard.size);
          final movingImage =
              tester.getRect(firstImage).shift(-stackingCard.topLeft);
          expect((movingImage.topLeft - spreadImage.topLeft).distance,
              lessThan(.001));
          expect((movingImage.bottomRight - spreadImage.bottomRight).distance,
              lessThan(.001));
          await _writeFrame(tester, output, '$mode-stack-$ms');
          previous = ms;
        }
        await tap(stack);
        expect(tester.getRect(card).size, spreadCard.size);
        if (blinkReview && !narrow && appearance == CloverAppearance.dark) {
          Finder closedEye(String id) => find.descendant(
              of: find.byKey(ValueKey('wallet-card-$id')),
              matching: find.byKey(const ValueKey('station-portrait-shut')));
          final codexEye = closedEye('codex');
          final claudeEye = closedEye('claude-code');
          await book.setPortraitMotionSeconds(3);
          await tester.pump();
          for (final (index, lid) in [codexEye, claudeEye].indexed) {
            await tester.pump(Duration(milliseconds: index == 0 ? 3000 : 2700));
            expect(opacity(lid), 0);
            await tester.pump(const Duration(milliseconds: 300));
            expect(opacity(lid), 1);
            await _writeFrame(tester, output,
                lid == codexEye ? 'auto-first-card' : 'auto-second-card');
          }
          tester.binding
              .handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await tester.pump(const Duration(milliseconds: 3300));
          expect(opacity(codexEye), 0);
          expect(opacity(claudeEye), 0);
          tester.binding
              .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await book.setPortraitMotionOnTap(false);
          await book.setPortraitMotionSeconds(0);
          await tester.pumpAndSettle();
          final firstPortrait = find.descendant(
              of: card, matching: find.byType(CloverStationPortrait));
          final firstFace = tester.getRect(firstPortrait).center;
          await tester.tapAt(firstFace);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(opacity(codexEye), 0);

          await book.setPortraitMotionOnTap(true);
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
          await tester.pumpAndSettle();
          expect(codexEye, findsNothing);
          await tester.tapAt(firstFace);
          await tester.pump(const Duration(milliseconds: 300));
          expect(codexEye, findsNothing);
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
          await tester.pumpAndSettle();
        }
        await back();
      }
      await tester.runAsync(() => File('${output.path}/geometry.json')
          .writeAsString(
              const JsonEncoder.withIndent('  ').convert(measurements)));
      for (final device in book.devices) {
        device.foreground(false);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      return;
    }
    final geometry = [
      for (final tool in [_codex, _claude])
        find.byKey(ValueKey('wallet-card-${tool.id}')),
      find.byKey(const ValueKey('wallet-portrait-codex')),
      find.byKey(const ValueKey('wallet-evidence-codex')),
    ];
    List<Size>? lightSizes;
    List<Color>? lightGallery;
    final sessionGeometry = <String, Object>{};
    for (final appearance in CloverAppearance.values) {
      final suffix = appearance == CloverAppearance.dark ? '-dark' : '';
      await tap(find.byKey(const ValueKey('nav-settings')));
      if (appearance == CloverAppearance.dark) await tap(choice);
      if (sessionReview) {
        final theme = appearance.name;
        await tap(find.byKey(const ValueKey('nav-devices')));
        await tap(desktop);
        await tap(find.descendant(
          of: card,
          matching: find.byKey(const ValueKey('wallet-open-tool')),
        ));
        await tester.scrollUntilVisible(session, 100);
        await tap(session);
        await _capture(tester, output, 'flutter-reader-$theme', reader);
        final running = find.descendant(
          of: reader,
          matching: find.text('运行中'),
        );
        final completed = find.descendant(
          of: reader,
          matching: find.text('已完成'),
        );
        expect(running.hitTestable(), findsOneWidget);
        expect(completed.hitTestable(), findsOneWidget);
        final firstTurn = find.text(MobileCopy.turnWithPreview.format([1, '']));
        final latestTurn =
            find.text(MobileCopy.turnWithPreview.format([2, '']));
        Finder inkFor(Finder finder) =>
            find.ancestor(of: finder, matching: find.byType(InkWell)).first;
        Finder badgeFor(Finder finder) => find
            .ancestor(
              of: finder,
              matching: find.byWidgetPredicate(
                (widget) => widget.runtimeType.toString() == '_TaskStatusTag',
              ),
            )
            .first;
        sessionGeometry['reader-$theme'] = _elementGeometry(tester, {
          'firstTurnHeader': inkFor(firstTurn),
          'latestTurnHeader': inkFor(latestTurn),
          'runningBadge': badgeFor(running),
          'completedBadge': badgeFor(completed),
          'runningIndicator': find.byKey(
            const ValueKey('running-status-indicator'),
          ),
        });

        final code = find.textContaining('final showLabel', findRichText: true);
        final table = find.descendant(of: reader, matching: find.byType(Table));
        final progress = find.text(MobileCopy.progressRecords.format([2]));
        Future<void> reveal(Finder finder, double alignment) async {
          expect(finder, findsOneWidget);
          await Scrollable.ensureVisible(
            tester.element(finder),
            alignment: alignment,
          );
          await tester.pumpAndSettle();
          expect(finder.hitTestable(), findsOneWidget);
        }

        final firstHeader = find.text('项目', findRichText: true);
        await reveal(firstHeader, .55);
        expect(code.hitTestable(), findsOneWidget);
        expect(progress.hitTestable(), findsOneWidget);
        await _capture(tester, output, 'flutter-markdown-$theme', reader);
        sessionGeometry['markdown-$theme'] = _elementGeometry(tester, {
          'heading': find.text('小屏核对', findRichText: true),
          'code': code,
          'table': table,
          'firstHeader': firstHeader,
          'secondHeader': find.text('结果', findRichText: true),
          'firstCell': find.text('卡片宽度', findRichText: true),
          'lastCell': find.text('立绘位置', findRichText: true),
          'progressDisclosure': progress,
        });
        await tap(progress);
        expect(find.text('已对比卡片展开和叠放时的宽高。'), findsOneWidget);

        await back();
        await _capture(tester, output, 'flutter-list-$theme', session);
        final runningLabel = find.text('运行中');
        expect(runningLabel.hitTestable(), findsOneWidget);
        sessionGeometry['list-$theme'] = _elementGeometry(tester, {
          'runningCard': inkFor(session),
          'runningTitle': session,
          'runningBadge': badgeFor(runningLabel),
          'runningIndicator': find.byKey(
            const ValueKey('running-status-indicator'),
          ),
        });

        tester.view.physicalSize = const Size(640, 1688);
        await tester.pumpAndSettle();
        await tap(find.text('调整角色图鉴头像栏'));
        await reveal(find.text('Flutter 入口', findRichText: true), .18);
        expect(find.text('GPT-6.2 Sol').hitTestable(), findsOneWidget);
        expect(find.text('真实设备筛选', findRichText: true).hitTestable(),
            findsOneWidget);
        expect(
            find
                .textContaining('device_groups.dart', findRichText: true)
                .hitTestable(),
            findsOneWidget);
        expect(tester.getSize(table).width, lessThanOrEqualTo(320));
        await _capture(tester, output, 'flutter-narrow-$theme', reader);
        sessionGeometry['narrow-$theme'] = _elementGeometry(tester, {
          'table': table,
          'rowName': find.text('真实设备筛选', findRichText: true),
          'linkedFile':
              find.textContaining('device_groups.dart', findRichText: true),
        });
        final narrowCode =
            find.textContaining('final source', findRichText: true);
        final horizontalCode = find.ancestor(
          of: narrowCode,
          matching: find.byWidgetPredicate((widget) =>
              widget is Scrollable &&
              axisDirectionToAxis(widget.axisDirection) == Axis.horizontal),
        );
        expect(horizontalCode, findsOneWidget);
        final codeScroll =
            tester.state<ScrollableState>(horizontalCode).position;
        expect(codeScroll.maxScrollExtent, greaterThan(0));
        await tester.drag(horizontalCode, const Offset(-520, 0));
        await tester.pumpAndSettle();
        expect(codeScroll.pixels, closeTo(codeScroll.maxScrollExtent, 1));
        await _capture(tester, output, 'flutter-narrow-scroll-$theme', reader);
        await back();
        tester.view.physicalSize = const Size(780, 1688);
        await tester.pumpAndSettle();
        await back();
        await back();
        continue;
      }
      expect(
          find.descendant(
              of: launcherRow, matching: find.byIcon(Icons.grid_view_outlined)),
          findsOneWidget);
      await _capture(tester, output, 'settings$suffix', choice);
      await tap(launcherRow);
      await _capture(
          tester, output, 'settings-app-icon$suffix', find.text('白底'));
      await back();
      await tap(find.byKey(const ValueKey('nav-devices')));
      await _capture(tester, output, 'device-home$suffix', desktop);

      await tap(find.byKey(const ValueKey('device-pair')));
      await _capture(
          tester, output, 'pair-device$suffix', find.byType(PairScreen));
      await tap(find.text(MobileCopy.pastePairingCode.current));
      await _capture(
          tester, output, 'pair-paste$suffix', find.byType(TextField));
      await back();

      await tap(find.text(MobileCopy.offline.current).hitTestable().first);
      expect(desktop, findsNothing);
      await _capture(tester, output, 'device-offline$suffix',
          find.byKey(const ValueKey('device-banner-$_portable')));
      await tap(find.text(MobileCopy.allDevices.current));

      await tap(desktop);
      await _capture(tester, output, 'device-wallet$suffix', card);
      expect(
          await _frameColors(tester, [
            for (final item in geometry.take(2))
              tester.getTopLeft(item) + const Offset(40, 8),
          ]),
          appearance == CloverAppearance.light
              ? const [Color(0xffe9e0f1), Color(0xfff3dfd1)]
              : const [Color(0xff554a62), Color(0xff5e4c3e)]);
      final sizes = geometry.map(tester.getSize).toList();
      final offsets = geometry
          .skip(2)
          .map(
            (finder) => tester.getTopLeft(finder) - tester.getTopLeft(card),
          )
          .toList();
      if (lightSizes == null) {
        lightSizes = sizes;
      } else {
        expect(sizes, lightSizes);
      }
      final second = geometry[1];
      final startY = tester.getTopLeft(second).dy;
      await tester.tap(stack);
      await tester.pump();
      final stackPositions = <double>[];
      for (var t = 0; t <= 260; t += 20) {
        if (t > 0) await tester.pump(const Duration(milliseconds: 20));
        stackPositions.add(tester.getTopLeft(second).dy);
        if (motionOutput != null && appearance == CloverAppearance.light) {
          await _writeFrame(tester, motionOutput, 'stack-$t');
        }
      }
      final endY = stackPositions.last;
      expect(startY - endY, greaterThan(45));
      const slide = Cubic(.2, .85, .28, 1.055);
      for (final (i, y) in stackPositions.indexed) {
        expect(y,
            closeTo(ui.lerpDouble(startY, endY, slide.transform(i / 13))!, 1));
      }
      await _capture(tester, output, 'device-stack$suffix', card);
      expect(geometry.map(tester.getSize), sizes);
      expect(
        geometry.skip(2).map(
            (finder) => tester.getTopLeft(finder) - tester.getTopLeft(card)),
        offsets,
      );
      await tap(stack);
      await tap(find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('wallet-open-tool')),
      ));
      await tester.scrollUntilVisible(session, 100,
          scrollable: find.descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable)));
      await tap(session);
      await _capture(tester, output, 'session-reader$suffix', reader);
      final firstTurn = find.text(MobileCopy.turnWithPreview.format([1, '']));
      final latestTurn = find.text(MobileCopy.turnWithPreview.format([2, '']));
      final approval = find.text(MobileCopy.codexCommandApproval.current);
      expect(approval.hitTestable(), findsOneWidget);
      expect(firstTurn.hitTestable(), findsOneWidget);
      expect(latestTurn.hitTestable(), findsOneWidget);
      expect(
          find
              .descendant(
                of: find.byType(MessageCard),
                matching: find.text('再看一下小屏。卡片叠起来时，立绘和文字会变小吗？'),
              )
              .hitTestable(),
          findsOneWidget);
      expect(tester.getTopLeft(firstTurn).dy,
          lessThan(tester.getTopLeft(latestTurn).dy));
      for (final button in tester.widgetList<FilledButton>(
        find.byKey(const ValueKey('send-followup')).hitTestable(),
      )) {
        expect(button.onPressed, isNull);
      }
      await tap(find.byTooltip(MobileCopy.turnIndex.current));
      await _capture(tester, output, 'session-directory$suffix',
          find.byType(TurnDirectory));
      await tap(find.byKey(const ValueKey('session-directory-back')));
      final heading = find.text('小屏核对', findRichText: true);
      expect(heading, findsOneWidget);
      expect(find.descendant(of: reader, matching: find.byType(Table)),
          findsOneWidget);
      for (var swipe = 0;
          swipe < 6 && heading.hitTestable().evaluate().isEmpty;
          swipe++) {
        await tester.drag(reader, const Offset(0, -160));
        await tester.pumpAndSettle();
      }
      expect(heading.hitTestable(), findsOneWidget);
      await _capture(tester, output, 'session-markdown$suffix', reader);
      await back();
      await _capture(tester, output, 'session-list$suffix', session);
      await tap(find.text(MobileCopy.filters.current));
      await _capture(
          tester, output, 'session-filters$suffix', find.byType(BottomSheet));
      await tap(find.byTooltip(MobileCopy.closeFilters.current));
      await back();
      await back();

      await openMenu('角色图鉴');
      await _capture(tester, output, 'character-gallery$suffix', galleryArt);
      final stageBounds = tester.getRect(stage);
      final tones = await _frameColors(tester, [
        const Offset(3, 22),
        stageBounds.topLeft + const Offset(3, 3),
        stageBounds.bottomLeft + const Offset(3, -3),
      ]);
      if (lightGallery == null) {
        lightGallery = tones;
      } else {
        expect(tones.first, isNot(lightGallery.first));
        expect(tones.skip(1), lightGallery.skip(1));
      }
      if (appearance == CloverAppearance.light) {
        double opacity(Finder finder) =>
            tester.widget<FadeTransition>(finder).opacity.value;
        final neutralPose =
            tester.widget<Transform>(pose).transform.storage.toList();
        expect(opacity(eyes), 0);
        await tester.tap(call);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 280));
        expect(opacity(halfEyes), 1);
        await _writeFrame(tester, output, 'character-call-half');
        await tester.pump(const Duration(milliseconds: 56));
        expect(opacity(eyes), 1);
        expect(tester.widget<Transform>(pose).transform.storage,
            isNot(neutralPose));
        await _writeFrame(tester, output, 'character-call-closed');
        await tester.pump(const Duration(milliseconds: 564));
        expect(opacity(eyes), 0);
        expect(opacity(halfEyes), 0);
        expect(tester.widget<Transform>(pose).transform.storage, neutralPose);
        await _writeFrame(tester, output, 'character-call-reset');
        if (motionOutput != null) {
          await tester.tap(call);
          await tester.pump();
          for (var t = 0; t <= 880; t += 40) {
            if (t > 0) await tester.pump(const Duration(milliseconds: 40));
            await _writeFrame(tester, motionOutput, 'call-$t');
          }
        }
        await tap(find.byKey(const ValueKey('gallery-lens-full')));
        await _capture(tester, output, 'character-gallery-full', galleryArt);
        await tap(find.byKey(const ValueKey('gallery-profile')));
        final original = find.byKey(const ValueKey('gallery-open-artwork'));
        await _capture(tester, output, 'character-profile', original);
        await tester.ensureVisible(original);
        await tap(original);
        await _capture(tester, output, 'character-original',
            find.byTooltip(MobileCopy.galleryFullscreen.current));
        await back();
        expect(galleryArt, findsOneWidget);
      }
      await back();
    }

    if (sessionReview) {
      await tester.runAsync(() => File('${output.path}/flutter-geometry.json')
          .writeAsString(
              '${const JsonEncoder.withIndent('  ').convert(sessionGeometry)}\n'));
    } else {
      await tester.runAsync(() => _writeOverview(output));
    }
    expect(tester.takeException(), isNull);
    for (final device in book.devices) {
      device.foreground(false);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Json _previewConversation({required bool sessionReview}) {
  Json message(String id, String role, String phase, String text) => {
        'id': id,
        'role': role,
        'phase': phase,
        'text': text,
        if (phase == 'final') 'actualModelId': _codex.model,
      };
  return {
    'epoch': 'preview',
    'revision': 1,
    'reset': true,
    'hasEarlier': false,
    'turns': [
      {
        'id': 'first',
        'order': 0,
        'status': 'completed',
        'updatedAt': _sampleTime(9, 32).toIso8601String(),
        'messages': [
          message('first-question', 'user', 'user', '首页只放设备，点进去再看工具卡。'),
          message('first-response', 'assistant', 'final', '已将设备首页和工具卡包分开。'),
        ],
      },
      {
        'id': 'latest',
        'order': 1,
        'status': 'running',
        'updatedAt': _sampleTime(9, 41).toIso8601String(),
        'messages': [
          message('last-question', 'user', 'user', '再看一下小屏。卡片叠起来时，立绘和文字会变小吗？'),
          if (!sessionReview)
            message('progress', 'assistant', 'progress', '已对比卡片展开和叠放时的宽高。'),
          message('response', 'assistant', 'final', '''
两张工具卡叠起时都保留原有尺寸。后面的卡露出工具名，前面的立绘和模型名留在原位。

现在在核对窄屏上的在线标记，确认它不会盖住角色的眼睛。

### 小屏核对

- **立绘**保留原尺寸。
- 状态文字和 `Windows` 标记放在同一行。

> 切换黑白主题时，设备名称要留在同一位置。

```dart
final showLabel = width >= 320 && online;
```

| 项目 | 结果 |
| --- | --- |
| 卡片宽度 | 一致 |
| 立绘位置 | 一致 |
'''),
          if (sessionReview)
            message('progress', 'assistant', 'progress', '已对比卡片展开和叠放时的宽高。'),
          message('last-progress', 'assistant', 'progress',
              '现在在核对窄屏上的在线标记，确认它不会盖住角色的眼睛。'),
        ],
      },
    ],
  };
}
