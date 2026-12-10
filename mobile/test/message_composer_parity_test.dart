import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/follows.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/model_art/model_art.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/notifications.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show
        FakeApi,
        FakeHost,
        a,
        fixtureAccessPolicy,
        fixtureDeviceId,
        fixturePairingBody,
        invite;

const _title = '调整角色图鉴头像栏';
const _otherTitle = '检查手机首页布局';
const _prompt = '能把近景和全身的验收重点各列一条吗？';
const _offlineDraft = '$_prompt\n先核对小屏，再看全身。';
const _answer = '可以。近景和全身分别看这一点。\n\n'
    '近景看切角或呼叫时，眼睛与脸部是否对齐。\n\n'
    '切到全身后，确认立绘从头到脚都在舞台内。';
const _project = 'character-atlas';
const _thread = 'atlas-reader';
const _turn = 'atlas-followup';
const _nativeQueue = 'atlas-native-queue';
const _frame = ValueKey('message-preview-frame');
const _sessionPath = '/v2/sessions/codex/$_project/$_thread';
const _bodyFont = 'MessagePreviewUI';
const _cjkFont = 'MessagePreviewCjk';

final _field = find.byType(TextField);
final _send = find.byKey(const ValueKey('send-followup'));
final _latest = find.byKey(const ValueKey('followup-latest'));
final _resumeDraft = find.byKey(const ValueKey('expand-followup'));
final _timeline = find.byKey(const ValueKey('session-reader-timeline'));
final _promptBubble = find.descendant(
  of: find.byType(MessageCard),
  matching: find.text(_prompt, findRichText: true),
);
Finder _receipt(String id) => find.byKey(ValueKey(('followup-receipt', id)));
Finder _check(String id) => find.byKey(ValueKey(('followup-check', id)));
Finder _restore(String id) => find.byKey(ValueKey(('followup-restore', id)));
Finder _outgoing(String id) => find.byKey(ValueKey('followup/$id'));
Finder _header(String id) => find.byKey(ValueKey(('turn-header', id)));

typedef _Call = ({String id, String text, bool check});

class _MessageHost extends FakeHost {
  _MessageHost([String deviceName = '工作室电脑']) : super(deviceName);

  String get primaryTitle => _title;
  String get primaryPath => _sessionPath;

  var permission = 'readWrite';
  var followup = true;
  var olderTurns = 0;
  var revision = 1;
  ({_Call call, bool completed, bool repeat})? echo;
  final calls = <_Call>[];
  final results = <Completer<Json>>[];

  Json get tool => {
        'id': 'codex',
        'name': 'Codex',
        'status': 'ready',
        'capabilities': {
          'history': true,
          'followup': followup,
          'activity': true
        },
      };

  @override
  Json get device => {
        ...super.device,
        'accessPolicy': fixtureAccessPolicy(permission: permission),
        'platform': 'win32',
        'tools': [tool],
        'projects': [
          {'id': _project, 'name': _project},
          {'id': 'agent-monitor', 'name': 'agent-monitor'},
        ],
      };

  @override
  List<Json> get sessions => [
        _session(_thread, _project, _title, running: echo?.completed == false),
        _session('other', 'agent-monitor', _otherTitle),
      ];

  Json _session(String id, String project, String title,
          {bool running = false}) =>
      {
        'id': id,
        'source': 'codex-local',
        'project': project,
        'projectId': project,
        'tool': tool,
        'title': title,
        'status': running ? 'running' : 'completed',
        'modelId': 'GPT-5.1',
        'modelFamily': 'gpt',
        'modelSource': 'reported',
        'updatedAt': _time(18, 24, daysAgo: 1),
      };

  String _time(int hour, int minute, {int daysAgo = 0}) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - daysAgo, hour, minute)
        .toIso8601String();
  }

  Json _message(String id, String role, String text, {String? phase}) => {
        'id': id,
        'role': role,
        'text': text,
        if (phase != null) 'phase': phase,
      };

  Json _historyTurn(String id, int position, String time, List<Json> messages,
          {bool running = false}) =>
      {
        'id': id,
        'order': position,
        'status': running ? 'running' : 'completed',
        'createdAt': time,
        'updatedAt': time,
        'modelId': 'GPT-5.1',
        'modelFamily': 'gpt',
        'modelSource': 'reported',
        'messages': messages,
      };

  Json detail({required bool main}) {
    final turn = echo;
    return {
      'epoch': main ? _thread : 'other',
      'revision': main ? revision : 1,
      'reset': true,
      'hasEarlier': false,
      'turns': [
        if (!main)
          _historyTurn('other-turn', 0, _time(17, 41), [
            _message('other-answer', 'assistant', '这是另一条会话记录', phase: 'final'),
          ]),
        if (main) ...[
          for (var index = 0; index < olderTurns; index++)
            _historyTurn('older-$index', index, _time(17, 0), [
              _message('older-answer-$index', 'assistant', '早期的验收记录 $index',
                  phase: 'final'),
            ]),
          _historyTurn('placement', olderTurns, _time(17, 52, daysAgo: 1), [
            _message('placement-question', 'user', '角色图鉴加上近景和全身切换后，头像栏放在哪？'),
            _message(
                'placement-answer', 'assistant', '把头像栏放在舞台左侧，让切换角色和切换镜头保持独立。',
                phase: 'final'),
          ]),
          _historyTurn('coverage', olderTurns + 1, _time(18, 24, daysAgo: 1), [
            _message('coverage-question', 'user', '头像栏在小屏上会挡住眼睛吗？'),
            _message('coverage-close', 'assistant', '已核对三个角色的近景。',
                phase: 'progress'),
            _message('coverage-full', 'assistant', '已核对全身模式下的选中位置。',
                phase: 'progress'),
            _message(
                'coverage-answer',
                'assistant',
                '头像沿舞台左侧排列，近景和全身两种视图都给面部留出了空间。\n\n'
                    '选中头像用一圈细描边标记；切换角色时，舞台和头像栏的位置保持一致。',
                phase: 'final'),
          ]),
          if (turn != null)
            _historyTurn(
                _turn,
                olderTurns + 2,
                DateTime.now().toIso8601String(),
                [
                  for (final id in [
                    'atlas-question',
                    if (turn.repeat) 'repeated-echo'
                  ])
                    {
                      ..._message(id, 'user', turn.call.text),
                      'clientUserMessageId': _clientId(turn.call.id),
                    },
                  if (turn.completed)
                    _message('atlas-answer', 'assistant', _answer,
                        phase: 'final'),
                ],
                running: !turn.completed),
        ],
      ],
    };
  }

  Json read(String path, Map<String, String>? query) => detail(main: true);

  void setEcho(_Call call, {required bool completed, bool repeat = false}) {
    echo = (call: call, completed: completed, repeat: repeat);
    revision++;
  }
}

String _clientId(String id) {
  final bytes = sha256
      .convert(utf8.encode(jsonEncode([
        fixtureDeviceId,
        _project,
        _thread,
        id,
      ])))
      .bytes
      .take(16)
      .toList();
  bytes[6] = (bytes[6] & 0x0f) | 0x80;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

class _MessageApi extends FakeApi {
  _MessageApi(Pairing pairing, this.fixture) : super(pairing, fixture);

  final _MessageHost fixture;
  Object _route = Object();
  AccessPath? _previous;

  @override
  AccessPath get access =>
      fixture.offline ? AccessPath.offline : AccessPath.lan;

  @override
  Object get followupRoute {
    if (access != _previous) {
      _previous = access;
      _route = Object();
    }
    return _route;
  }

  @override
  Object followupRouteFor(Json metadata) => followupRoute;

  @override
  Future<Json> fetch(String path,
      {Map<String, String>? query, Json? body, bool authorized = true}) async {
    if (!fixture.offline) {
      if (path == fixture.primaryPath ||
          path == '${fixture.primaryPath}/directory') {
        if (fixture is _NavigationHost && path.endsWith('/directory')) {
          final host = fixture as _NavigationHost;
          await host.firstDirectory?.future;
        }
        return fixture.read(path, query);
      }
      if (path.endsWith('/other')) return fixture.detail(main: false);
    }
    return super.fetch(path, query: query, body: body, authorized: authorized);
  }

  @override
  Future<Json> sendFollowup(String path, String requestId, String text,
      {bool checkQueue = false,
      bool safeMode = false,
      bool taskMode = false,
      String? interactionMode}) {
    expect(path, _sessionPath);
    fixture.calls.add((id: requestId, text: text, check: checkQueue));
    final reply = Completer<Json>();
    fixture.results.add(reply);
    return reply.future;
  }
}

class _NavigationHost extends _MessageHost {
  _NavigationHost({
    this.previewData,
    this.pageSize = 12,
    this.sessionCount = 49,
    String device = '工作室电脑',
  }) : super(device);

  final Json? previewData;
  final int pageSize;
  final int sessionCount;
  Completer<void>? firstDirectory;
  final requestedHeadings = <int?>[];
  final requestedBodies = <String>[];

  static const project = 'agent-monitor';
  static const thread = 'mobile-reader-rework';
  static const model = 'GPT-6.2 Sol';
  static const longTitle = '重构手机端会话与阅读体验并核对窄屏历史与返回定位';
  static const longDevice =
      '工作室电脑 CloverTapSessionNavigationTestingDeviceIdentifier';

  @override
  String get primaryTitle =>
      (previewData?['sessions'] as List?)?.first['title'] as String? ??
      longTitle;

  @override
  String get primaryPath => '/v2/sessions/codex/$project/$thread';

  @override
  Json get device => {
        ...super.device,
        'projects': [
          for (final project in sessions.map((item) => item['project']).toSet())
            {'id': project, 'name': project},
        ],
      };

  late final List<Json> _samples =
      (previewData?['sessions'] as List?)?.cast<Json>() ??
          [
            for (var index = 0; index < sessionCount; index++)
              {
                'id': index == 0 ? thread : 'session-$index',
                'title': index == 0 ? longTitle : '导航会话 $index',
                'project': index % 4 == 1 ? 'character-atlas' : project,
                'model': index % 4 == 2 ? 'GPT-5.1' : model,
                'status': index == 0 ? '运行中' : '已完成',
              },
          ];

  @override
  List<Json> get sessions => [
        for (final (index, sample) in _samples.indexed)
          {
            ..._session(sample['id'] as String, sample['project'] as String,
                sample['title'] as String,
                running: sample['status'] == '运行中'),
            'modelId': sample['model'],
            'updatedAt': _sampleTime(sample, index).toIso8601String(),
          },
      ];

  DateTime _sampleTime(Json sample, int index) {
    final clock =
        (sample['time'] as String?)?.split(':').map(int.parse).toList();
    final now = DateTime.now();
    return clock == null
        ? now.subtract(Duration(minutes: index + 1))
        : DateTime(
            now.year,
            now.month,
            now.day - (sample['daysAgo'] as int? ?? 0),
            clock.first,
            clock.last);
  }

  late final List<Json> rounds =
      (previewData?['rounds'] as List?)?.cast<Json>() ??
          [
            for (var number = 1; number <= 36; number++)
              {
                'topic': '第 ${number.toString().padLeft(2, '0')} 轮验收话题',
                'question': '检查第 $number 轮的阅读位置。',
                'reply': List.generate(
                  number == 8 || number == 21 || number == 36 ? 12 : 2,
                  (line) => '第 $number 轮正文第 $line 段。'
                      '${number == 5 ? '旧正文专属短语。' : ''}',
                ).join('\n\n'),
                'progress': ['第 $number 轮的过程更新'],
              },
          ];

  @override
  Json read(String path, Map<String, String>? query) {
    final before = query?['before'];
    if (path.endsWith('/directory')) {
      final end = int.tryParse(before ?? '') ?? rounds.length;
      requestedHeadings.add(before == null ? null : end);
      final start = (end - 8).clamp(0, rounds.length);
      return {
        'turns': [
          for (var index = end - 1; index >= start; index--)
            {
              'id': 'round-${index + 1}',
              'order': index,
              'first': rounds[index]['topic'],
            },
        ],
        'next': start > 0 ? start : null,
      };
    }
    int roundNumber(String id) => int.parse(id.substring('round-'.length));
    final around = query?['around'];
    final end = before != null
        ? roundNumber(before) - 1
        : around != null
            ? (roundNumber(around) + 3).clamp(0, rounds.length)
            : rounds.length;
    if (before != null) requestedBodies.add(before);
    final start = (end - pageSize).clamp(0, rounds.length);
    return {
      'epoch': thread,
      'revision': revision,
      'reset': true,
      'hasEarlier': start > 0,
      'turns': [
        for (var index = start; index < end; index++)
          _historyTurn(
            'round-${index + 1}',
            index,
            _sampleTime(rounds[index], index).toIso8601String(),
            [
              _message('question-$index', 'user',
                  '${rounds[index]['topic']}\n${rounds[index]['question']}'),
              for (final (note, text)
                  in (rounds[index]['progress'] as List).indexed)
                _message('note-$index-$note', 'assistant', text as String,
                    phase: 'progress'),
              _message(
                  'reply-$index', 'assistant', rounds[index]['reply'] as String,
                  phase: 'final'),
            ],
            running: index == rounds.length - 1,
          )..['modelId'] = model,
      ],
    };
  }
}

Json _accepted(_Call call) => {
      'requestId': call.id,
      'status': 'accepted',
      'turnId': _turn,
      'clientUserMessageId': _clientId(call.id),
    };

Json _queued(_Call call) => {
      'requestId': call.id,
      'status': 'queued',
      'queuedSubmissionId': _nativeQueue,
    };

String _draft(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller!.text;

bool _disabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed == null;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool? _selectedFilter(WidgetTester tester, Finder button) {
  final semantics = find.ancestor(
    of: button,
    matching: find.byWidgetPredicate((widget) =>
        widget is Semantics &&
        widget.properties.inMutuallyExclusiveGroup == true),
  );
  return tester.widget<Semantics>(semantics).properties.selected;
}

Future<void> _open(WidgetTester tester, [String title = _title]) async {
  await _tap(tester, find.text(title));
  expect(_timeline, findsOneWidget);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(_timeline, findsNothing);
  expect(find.text(_title), findsOneWidget);
}

Future<Monitor> _start(WidgetTester tester, _MessageHost host,
    {required int width,
    required CloverAppearance appearance,
    required bool preview,
    int height = 844,
    double textScale = 1,
    bool open = true}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = Size(width * 2, height * 2);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  FlutterSecureStorage.setMockInitialValues({});
  const notices = MethodChannel('clovertap/notifications');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      notices,
      (call) async => {
            'enabled': true,
            'runningEnabled': true,
            'completedEnabled': true,
          });
  addTearDown(() => messenger.setMockMethodCallHandler(notices, null));
  final book = DeviceBook(
    pairingBody: fixturePairingBody,
    buildApi: (pairing) => _MessageApi(pairing, host),
    cache: SessionCache(
        directory: () async =>
            throw StateError('Fixture uses in-memory history')),
  )..foreground(false);
  addTearDown(book.dispose);
  await book.restore();
  await book.setPortraitMotionSeconds(0);
  await book.setAppearance(appearance);
  final monitor = await book.pair(invite(a, '192.0.2.1'));
  await monitor.sync();
  final follows = SessionFollows(book, const AndroidFollowNotices());
  addTearDown(follows.dispose);
  await follows.restore();
  var theme = cloverThemeData(book.theme, appearance: appearance);
  if (preview) {
    TextTheme fonts(TextTheme text) =>
        text.apply(fontFamily: _bodyFont, fontFamilyFallback: [_cjkFont]);
    theme = theme.copyWith(
      platform: TargetPlatform.android,
      textTheme: fonts(theme.textTheme),
      primaryTextTheme: fonts(theme.primaryTextTheme),
      appBarTheme: theme.appBarTheme.copyWith(
        titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: _bodyFont,
          fontFamilyFallback: [_cjkFont],
        ),
      ),
    );
  }
  await tester.pumpWidget(RepaintBoundary(
    key: _frame,
    child: DefaultAssetBundle(
      // Each widget test has a separate fake clock. Scope the portrait
      // catalog's cached asset futures to the test that created them.
      bundle: PlatformAssetBundle(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme,
        builder: (context, child) => SessionFollowsScope(
          follows: follows,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
        home: MonitorHome(book: book),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await _tap(tester, find.byKey(const ValueKey('device-banner-$a')));
  await _tap(tester, find.byKey(const ValueKey('wallet-open-tool')));
  if (open) await _open(tester, host.primaryTitle);
  return monitor;
}

Future<void> _loadPreviewFonts() async {
  final system = '${Platform.environment['SystemRoot'] ?? 'C:/Windows'}/Fonts';
  Future<void> load(String family, List<String> faces) async {
    final font = FontLoader(family);
    for (final face in faces) {
      font.addFont(
          File('$system/$face').readAsBytes().then(ByteData.sublistView));
    }
    await font.load();
  }

  await load(_bodyFont, ['segoeui.ttf', 'seguisb.ttf', 'segoeuib.ttf']);
  await load(_cjkFont, [
    'Noto Sans SC (TrueType).otf',
    'Noto Sans SC Medium (TrueType).otf',
    'Noto Sans SC Bold (TrueType).otf'
  ]);
  await load('monospace', ['consola.ttf']);
  await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
      .load();
}

class _Screens {
  _Screens(this.output, {this.historyDock = false});
  final Directory? output;
  final bool historyDock;
  final geometry = <String, Object>{};

  Future<void> capture(
      WidgetTester tester, String name, CloverAppearance appearance, int width,
      {String? id, bool extended = false}) async {
    final directory = output;
    if (directory == null || extended && width == 320) return;
    final key = '$name-${appearance.name}-$width';
    final avatars = find.byType(CloverModelAvatar);
    final avatarImages =
        find.descendant(of: avatars, matching: find.byType(Image));
    var idleFrames = 0;
    for (var frame = 0; frame < 60; frame++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 25));
      final idle =
          avatarImages.evaluate().length == avatars.evaluate().length &&
              PaintingBinding.instance.imageCache.pendingImageCount == 0;
      idleFrames = idle ? idleFrames + 1 : 0;
      if (idleFrames >= 3) break;
    }
    expect(idleFrames, 3, reason: 'Assets still loading for $key');
    expect(tester.takeException(), isNull);
    Map<String, double>? rect(Finder finder) {
      if (finder.evaluate().length != 1) return null;
      final box = tester.getRect(finder);
      return {
        'x': box.left,
        'y': box.top,
        'width': box.width,
        'height': box.height
      };
    }

    geometry[key] = {
      'elements': {
        'dock': rect(find.byKey(const ValueKey('followup-dock'))),
        'composer': rect(find.byKey(const ValueKey('followup-composer'))),
        'editor': rect(_field),
        'send': rect(_send),
        'timeline': rect(_timeline),
        'turn': id == null
            ? null
            : rect(_header(
                name == 'waiting' || name == 'done' ? _turn : 'followup/$id')),
        'turnFrame': id == null ? null : rect(_outgoing(id)),
        'receipt': id == null ? null : rect(_receipt(id)),
        'check': id == null ? null : rect(_check(id)),
        'restore': id == null ? null : rect(_restore(id)),
        if (historyDock) ...{
          'history': rect(find.byKey(const ValueKey('followup-history'))),
          'expand': rect(_resumeDraft),
          'latest': rect(_latest),
        },
      },
      'draft': _field.evaluate().length == 1 ? _draft(tester) : '',
      'disabled': _send.evaluate().isEmpty || _disabled(tester, _send),
      'readOnly': _field.evaluate().isEmpty ||
          tester.widget<TextField>(_field).readOnly,
    };
    final frame =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
    await tester.runAsync(() async {
      final image = await frame.toImage(pixelRatio: 2);
      try {
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File('${directory.path}/flutter-$key.png').writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    });
    expect(tester.takeException(), isNull);
  }
}

void main() {
  final output = Platform.environment['CLOVER_MESSAGE_PREVIEW_OUTPUT'];
  final historyOutput = Platform.environment['CLOVER_HISTORY_DOCK_OUTPUT'];
  final screens = _Screens(output == null ? null : Directory(output));
  final historyScreens = _Screens(
      historyOutput == null ? null : Directory(historyOutput),
      historyDock: true);
  final exports =
      [screens, historyScreens].where((item) => item.output != null).toList();
  if (exports.isNotEmpty) {
    setUpAll(() async {
      for (final item in exports) {
        await item.output!.create(recursive: true);
      }
      await _loadPreviewFonts();
    });
    tearDownAll(() async {
      for (final item in exports) {
        await File('${item.output!.path}/flutter-geometry.json').writeAsString(
            '${const JsonEncoder.withIndent('  ').convert(item.geometry)}\n');
      }
    });
  }

  for (final width in [390, 320]) {
    for (final appearance in CloverAppearance.values) {
      group('message composer $width dp ${appearance.name}', () {
        final preview = screens.output != null;
        Future<void> capture(WidgetTester tester, String phase,
                {String? id, bool extended = false}) =>
            screens.capture(tester, phase, appearance, width,
                id: id, extended: extended);
        Future<Monitor> start(WidgetTester tester, _MessageHost host) =>
            _start(tester, host,
                width: width, appearance: appearance, preview: preview);

        testWidgets(
            'normal send, acceptance, waiting and a single synchronized reply',
            (tester) async {
          final host = _MessageHost();
          final monitor = await start(tester, host);
          await tester.enterText(_field, _prompt);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(_disabled(tester, _send), isFalse);
          await capture(tester, 'ready');
          await _tap(tester, _send);
          final call = host.calls.single;
          expect(call.text, _prompt);
          expect(call.check, isFalse);
          expect(_draft(tester), isEmpty);
          expect(find.text('正在发送'), findsOneWidget);
          expect(_disabled(tester, _send), isTrue);
          await capture(tester, 'sending', id: call.id, extended: true);

          host.results.single.complete(_accepted(call));
          await tester.pumpAndSettle();
          expect(find.text('电脑已接收'), findsOneWidget);
          expect(find.textContaining('等待 Codex 回复'), findsNothing);
          await capture(tester, 'accepted', id: call.id, extended: true);
          host.setEcho(call, completed: false);
          await monitor.sync(immediate: true);
          await tester.pumpAndSettle();
          expect(find.text('电脑已接收'), findsOneWidget);
          expect(find.textContaining('等待 Codex 回复'), findsOneWidget);
          await capture(tester, 'waiting', id: call.id, extended: true);

          host.setEcho(call, completed: true, repeat: true);
          await monitor.sync(immediate: true);
          await tester.pumpAndSettle();
          expect(find.text('电脑已接收'), findsOneWidget);
          expect(find.textContaining('近景和全身分别看这一点', findRichText: true),
              findsOneWidget);
          expect(_promptBubble, findsOneWidget);
          expect(host.calls, [call]);
          await capture(tester, 'done', id: call.id, extended: true);
        });

        testWidgets('queued message can only query the same request',
            (tester) async {
          final host = _MessageHost();
          await start(tester, host);
          await tester.enterText(_field, _prompt);
          await tester.pumpAndSettle();
          await _tap(tester, _send);
          final call = host.calls.single;
          host.results.single.complete(_queued(call));
          await tester.pumpAndSettle();
          expect(find.text('已排队，等待执行'), findsOneWidget);
          expect(_disabled(tester, _send), isTrue);
          expect(tester.widget<TextField>(_field).readOnly, isTrue);
          await capture(tester, 'queued', id: call.id);
          await _tap(tester, _check(call.id));
          expect(
              host.calls, [call, (id: call.id, text: call.text, check: true)]);
          expect(find.text('正在查询排队状态'), findsOneWidget);
          await capture(tester, 'queue-check', id: call.id, extended: true);
          host.results.last.complete(_queued(call));
          await tester.pumpAndSettle();
          expect(find.text('已排队，等待执行'), findsOneWidget);
          await _tap(tester, _check(call.id));
          host.results.last.complete(_accepted(call));
          await tester.pumpAndSettle();
          expect(find.text('电脑已接收'), findsOneWidget);
          expect(host.calls.where((call) => !call.check), hasLength(1));
        });

        testWidgets('unknown delivery queries without a second send',
            (tester) async {
          final host = _MessageHost();
          await start(tester, host);
          await tester.enterText(_field, _prompt);
          await tester.pumpAndSettle();
          await _tap(tester, _send);
          final call = host.calls.single;
          host.results.single
              .completeError(const SocketException('Lost response'));
          await tester.pumpAndSettle();
          expect(find.text('送达待确认'), findsOneWidget);
          expect(_restore(call.id), findsNothing);
          expect(_disabled(tester, _send), isTrue);
          await capture(tester, 'uncertain', id: call.id);
          await _tap(tester, _check(call.id));
          expect(
              host.calls, [call, (id: call.id, text: call.text, check: true)]);
          expect(find.text('正在查询送达状态'), findsOneWidget);
          await capture(tester, 'status-check', id: call.id, extended: true);
          host.results.last
              .completeError(const ApiError(404, 'followup_not_found'));
          await tester.pumpAndSettle();
          expect(find.text('送达待确认'), findsOneWidget);
          expect(_restore(call.id), findsNothing);
          await _tap(tester, _check(call.id));
          host.results.last.complete(_accepted(call));
          await tester.pumpAndSettle();
          expect(find.text('电脑已接收'), findsOneWidget);
          expect(host.calls.where((call) => !call.check), hasLength(1));
        });

        testWidgets(
            'explicit failure returns the original draft and permits a new send',
            (tester) async {
          final host = _MessageHost();
          final monitor = await start(tester, host);
          await tester.enterText(_field, _prompt);
          await tester.pumpAndSettle();
          await _tap(tester, _send);
          final failed = host.calls.single;
          host.results.single.completeError(
              ApiError(409, 'thread_busy', requestId: failed.id));
          await tester.pumpAndSettle();
          expect(find.text('电脑未收到任务'), findsOneWidget);
          expect(_draft(tester), isEmpty);
          await capture(tester, 'failed', id: failed.id);

          await _tap(tester, _restore(failed.id));
          expect(_draft(tester), _prompt);
          expect(_disabled(tester, _send), isFalse);
          await capture(tester, 'restored', id: failed.id, extended: true);
          await _back(tester);
          expect(find.text('发送失败'), findsOneWidget);
          expect(find.text(_prompt), findsOneWidget);
          await _open(tester);
          expect(_draft(tester), _prompt);
          await _tap(tester, _send);
          final second = host.calls.last;
          expect(second.id, isNot(failed.id));
          expect(second.text, failed.text);
          expect(second.check, isFalse);
          expect(_outgoing(failed.id), findsNothing);
          await _back(tester);
          expect(find.text('发送中'), findsOneWidget);
          expect(find.text(_prompt), findsOneWidget);
          await _open(tester);
          expect(find.text('正在发送'), findsOneWidget);
          host.results.last.complete(_accepted(second));
          host.setEcho(second, completed: true);
          await monitor.sync(immediate: true);
          await tester.pumpAndSettle();
          expect(find.text('电脑已接收'), findsOneWidget);
          expect(_promptBubble, findsOneWidget);
          expect(host.calls, [failed, second]);
        });

        testWidgets(
            'offline editing survives reconnect and other conversations',
            (tester) async {
          final host = _MessageHost();
          final monitor = await start(tester, host);
          await tester.enterText(_field, _prompt);
          await tester.pumpAndSettle();
          host.offline = true;
          await monitor.sync(immediate: true);
          await tester.pumpAndSettle();
          expect(_disabled(tester, _send), isTrue);
          expect(tester.widget<TextField>(_field).readOnly, isFalse);
          await tester.enterText(_field, _offlineDraft);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(_draft(tester), _offlineDraft);
          expect(find.textContaining('草稿已保留'), findsOneWidget);
          expect(host.calls, isEmpty);
          await capture(tester, 'offline');
          host.offline = false;
          await monitor.sync(immediate: true);
          await tester.pumpAndSettle();
          expect(_disabled(tester, _send), isFalse);
          expect(_draft(tester), _offlineDraft);
          await capture(tester, 'reconnected', extended: true);
          await _back(tester);
          await _open(tester, _otherTitle);
          expect(_draft(tester), isEmpty);
          await tester.enterText(_field, '只属于另一个会话的草稿');
          await tester.pumpAndSettle();
          await _back(tester);
          await _open(tester);
          expect(_draft(tester), _offlineDraft);
          expect(host.calls, isEmpty);
        });

        testWidgets(
            'read-only access keeps the transcript and directory available',
            (tester) async {
          final host = _MessageHost()..permission = 'read';
          await start(tester, host);
          expect(find.text('只读'), findsOneWidget);
          expect(_field, findsNothing);
          expect(_send, findsNothing);
          await capture(tester, 'readonly');
          await _tap(tester, find.text('目录'));
          expect(find.text('第 1 轮'), findsWidgets);
          expect(host.calls, isEmpty);
        });
      });
    }
  }

  testWidgets(
      'history dock preserves its label and position during a new reply',
      (tester) async {
    final host = _MessageHost()..olderTurns = 20;
    final monitor = await _start(tester, host,
        width: 320, appearance: CloverAppearance.dark, preview: false);
    await tester.enterText(_field, _prompt);
    await tester.pumpAndSettle();
    await _tap(tester, _send);
    final call = host.calls.single;
    await tester.drag(_timeline, const Offset(0, 640));
    await tester.pumpAndSettle();
    expect(_latest, findsOneWidget);
    expect(find.text('返回最新'), findsOneWidget);
    final latestRight = tester.getRect(_latest).right;
    expect(_field, findsNothing);
    final visibleHistory = _header('older-12');
    await tester.scrollUntilVisible(visibleHistory, 120,
        scrollable: find
            .descendant(of: _timeline, matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(visibleHistory).dy;

    host.results.single.complete(_accepted(call));
    host.setEcho(call, completed: true);
    await monitor.sync(immediate: true);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(visibleHistory).dy, closeTo(before, 1));
    expect(_latest, findsOneWidget);
    expect(find.text('返回最新'), findsOneWidget);
    expect(tester.getRect(_latest).right, closeTo(latestRight, .5));
    expect(_field, findsNothing);
    await _tap(tester, _latest);
    expect(_promptBubble, findsOneWidget);
    expect(find.text('电脑已接收'), findsOneWidget);
    expect(host.calls, [call]);
    await tester.enterText(_field, '等下再发的草稿');
    await tester.pumpAndSettle();
    await tester.drag(_timeline, const Offset(0, 640));
    await tester.pumpAndSettle();
    expect(_field, findsNothing);
    await _tap(tester, _resumeDraft);
    expect(_draft(tester), '等下再发的草稿');
  });

  for (final (width, appearance) in [
    (390, CloverAppearance.light),
    (320, CloverAppearance.dark),
  ]) {
    testWidgets('history dock preserves both edge actions at $width dp',
        (tester) async {
      final host = _MessageHost()..olderTurns = 20;
      await _start(tester, host,
          width: width,
          appearance: appearance,
          preview: historyScreens.output != null);
      final inset = width == 320 ? 14.0 : 20.0;
      Future<void> capture(String name) =>
          historyScreens.capture(tester, name, appearance, width);
      Future<void> scrollAway() async {
        await tester.drag(_timeline, const Offset(0, 540));
        await tester.pumpAndSettle();
      }

      expect(_field, findsOneWidget);
      expect(_latest, findsNothing);
      await scrollAway();
      expect(_field, findsNothing);
      expect(_send, findsNothing);
      expect(find.text('追问'), findsOneWidget);
      expect(find.text('返回最新'), findsOneWidget);
      final left = tester.getRect(_resumeDraft.hitTestable());
      final right = tester.getRect(_latest.hitTestable());
      expect(left.left, closeTo(inset, .5));
      expect(right.right, closeTo(width - inset, .5));
      expect(right.center.dy, closeTo(left.center.dy, .5));
      expect(left.height, greaterThanOrEqualTo(44));
      expect(right.height, greaterThanOrEqualTo(44));
      await capture('collapsed');

      final viewport = tester.getRect(_timeline);
      final anchor = List.generate(20, (index) => _header('older-$index'))
          .where((header) => header.evaluate().isNotEmpty)
          .firstWhere((header) {
        final center = tester.getCenter(header);
        return center.dy > viewport.top + 90 && center.dy < viewport.top + 280;
      });
      final anchorTop = tester.getTopLeft(anchor).dy;
      await _tap(tester, _resumeDraft);
      expect(_resumeDraft, findsNothing);
      expect(_field, findsOneWidget);
      expect(_disabled(tester, _send), isTrue);
      expect(tester.getRect(_latest.hitTestable()).right,
          closeTo(right.right, .5));
      expect(tester.getTopLeft(anchor).dy, closeTo(anchorTop, 2));
      await capture('expanded');
      await tester.enterText(_field, _prompt);
      await tester.pumpAndSettle();
      await _tap(tester, _latest);
      expect(_resumeDraft, findsNothing);
      expect(_latest, findsNothing);
      expect(_draft(tester), _prompt);
      expect(tester.widget<ListView>(_timeline).controller!.offset,
          closeTo(0, .5));
      expect(find.textContaining('舞台和头像栏的位置保持一致', findRichText: true),
          findsOneWidget);
      await capture('latest');

      await scrollAway();
      expect(find.text('继续草稿'), findsOneWidget);
      await capture('draft');
      await _tap(tester, _resumeDraft);
      expect(_draft(tester), _prompt);
      expect(tester.getRect(_latest.hitTestable()).right,
          closeTo(right.right, .5));
      expect(host.calls, isEmpty);
    });
  }

  testWidgets(
      'history dock collapses after the keyboard is dismissed without losing focus',
      (tester) async {
    final host = _MessageHost()..olderTurns = 22;
    await _start(tester, host,
        width: 320, appearance: CloverAppearance.dark, preview: false);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(_field, _offlineDraft);
    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    await tester.pumpAndSettle();
    final focus = tester.widget<TextField>(_field).focusNode!;
    expect(focus.hasFocus, isTrue);
    tester.testTextInput.hide();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(focus.hasFocus, isTrue);

    await tester.drag(_timeline, const Offset(0, 540));
    await tester.pumpAndSettle();
    expect(_field, findsNothing);
    expect(_send, findsNothing);
    expect(focus.hasFocus, isFalse);
    expect(find.text('继续草稿'), findsOneWidget);
    expect(find.text('返回最新'), findsOneWidget);
    await _tap(tester, _resumeDraft);
    expect(_draft(tester), _offlineDraft);
    expect(host.calls, isEmpty);
  });

  testWidgets('history dock stays at the latest turn in a short conversation',
      (tester) async {
    final host = _MessageHost();
    await _start(tester, host,
        width: 390, appearance: CloverAppearance.light, preview: false);
    await tester.drag(_timeline, const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(_latest, findsNothing);
    expect(_resumeDraft, findsNothing);
    expect(_field, findsOneWidget);
    expect(_disabled(tester, _send), isTrue);
    expect(host.calls, isEmpty);
  });

  for (final readOnly in [true, false]) {
    testWidgets(
        'history dock exposes only return for ${readOnly ? 'read-only' : 'unsupported'} sending',
        (tester) async {
      final host = _MessageHost()
        ..olderTurns = 20
        ..permission = readOnly ? 'read' : 'readWrite'
        ..followup = readOnly;
      await _start(tester, host,
          width: 320, appearance: CloverAppearance.dark, preview: false);
      expect(_field, findsNothing);
      expect(_send, findsNothing);
      await tester.drag(_timeline, const Offset(0, 520));
      await tester.pumpAndSettle();
      expect(_field, findsNothing);
      expect(_send, findsNothing);
      expect(_resumeDraft, findsNothing);
      expect(find.text('返回最新'), findsOneWidget);
      expect(tester.getRect(_latest.hitTestable()).right, closeTo(306, .5));
      await _tap(tester, _latest);
      expect(_latest, findsNothing);
      expect(_send, findsNothing);
      expect(_field, findsNothing);
      expect(host.calls, isEmpty);
    });
  }

  _navigationTests();
}

void _navigationTests() {
  final directory = find.byKey(const ValueKey('session-reader-directory'));
  final search = find.descendant(
    of: find.byKey(const ValueKey('session-directory-search')),
    matching: _field,
  );
  final listSearch = find.descendant(
    of: find.byKey(const ValueKey('tool-session-search')),
    matching: _field,
  );
  final closeDirectory = find.byKey(const ValueKey('session-directory-back'));
  final closeInfo = find.byKey(const ValueKey('session-info-close'));
  final more = find.byKey(const ValueKey('session-reader-more'));
  final menu = find.byKey(const ValueKey('session-reader-menu'));
  final menuRows = find.descendant(of: menu, matching: find.byType(TextButton));
  Finder menuItem(String label) =>
      find.descendant(of: menu, matching: find.text(label));
  final contextLine = find.byKey(const ValueKey('session-reading-context'));
  final directoryRows = find.byKey(const ValueKey('session-directory-results'));
  final infoBody = find.byKey(const ValueKey('session-info-body'));
  Finder round(int number) =>
      find.byKey(ValueKey(('turn-directory', 'round-$number')));
  Finder head(int number) => _header('round-$number');

  Future<void> openInfo(WidgetTester tester) async {
    await _tap(tester, more);
    await _tap(tester, menuItem('会话信息'));
  }

  void expectReaderMenu(WidgetTester tester, double right, Color accent) {
    expect(
        tester
            .widgetList<Text>(find.descendant(
              of: menu,
              matching: find.byType(Text),
            ))
            .map((item) => item.data),
        ['关注与通知', '会话信息']);
    expect(menuRows.hitTestable(), findsNWidgets(2));
    final trigger =
        find.descendant(of: more, matching: find.byType(IconButton));
    final box = tester.getRect(menu);
    expect(box.right, right);
    expect(box.top, tester.getRect(trigger).bottom);
    expect(box.size, const Size(138, 96));
    for (final row in tester.widgetList<TextButton>(menuRows)) {
      expect(row.style!.foregroundColor!.resolve({}), accent);
      final bounds = tester.getRect(find.byWidget(row));
      expect(bounds.height, 44);
      expect(bounds.right, box.right - 4);
      expect(bounds.left, box.left + 4);
    }
    expect(
        ModalRoute.of(tester.element(menu))!.transitionDuration, Duration.zero);
  }

  String currentRound(WidgetTester tester) => tester
      .widget<Text>(
          find.descendant(of: contextLine, matching: find.byType(Text)))
      .data!;

  double offset(WidgetTester tester) =>
      tester.widget<ScrollView>(_timeline).controller!.offset;

  Future<void> chooseRound(WidgetTester tester, int number) async {
    await _tap(tester, directory);
    await tester.enterText(search, '第 $number 轮');
    await tester.pumpAndSettle();
    await _tap(tester, round(number));
  }

  testWidgets(
      'session navigation continues the newest number query after the first page',
      (tester) async {
    final host = _NavigationHost()..firstDirectory = Completer<void>();
    await _start(tester, host,
        width: 390, appearance: CloverAppearance.light, preview: false);
    expect(find.byKey(const ValueKey('session-reader-expanded-title')),
        findsOneWidget);
    await tester.tap(directory);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.enterText(search, '第 ５ 轮');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.enterText(search, '第 ８ 轮');
    await tester.pump(const Duration(milliseconds: 250));
    expect(round(8), findsNothing);
    host.firstDirectory!.complete();
    await tester.pumpAndSettle();
    expect(host.requestedHeadings, [null, 28, 20, 12]);
    expect(round(5), findsNothing);
    expect(round(8).hitTestable(), findsOneWidget);
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 620);
    await tester.pumpAndSettle();
    await _tap(tester, round(8));
    for (final bottom in [410.0, 180.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: bottom);
      await tester.pumpAndSettle();
    }
    expect(head(8).hitTestable(), findsOneWidget);
    expect(currentRound(tester), startsWith('第 8 / 36 轮'));
    expect(tester.getTopLeft(head(8)).dy,
        closeTo(tester.getTopLeft(_timeline).dy + 2, 1));
    expect(
        find.textContaining('第 8 轮正文第 0 段', findRichText: true).hitTestable(),
        findsOneWidget);
    expect(host.calls, isEmpty);
  });

  testWidgets(
      'session navigation searches unread body pages without moving the reader',
      (tester) async {
    final host = _NavigationHost();
    await _start(tester, host,
        width: 390, appearance: CloverAppearance.light, preview: false);
    await tester.drag(_timeline, const Offset(0, 550));
    await tester.pumpAndSettle();
    final before = (round: currentRound(tester), offset: offset(tester));
    await _tap(tester, directory);
    await tester.enterText(search, '旧正文专属短语');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(host.requestedBodies, ['round-25', 'round-13']);
    expect(round(5).hitTestable(), findsOneWidget);
    await _tap(tester, closeDirectory);
    expect(currentRound(tester), before.round);
    expect(offset(tester), closeTo(before.offset, .1));
    await _tap(tester, directory);
    await tester.enterText(search, '验收话题');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('找到 36 轮'), findsOneWidget);
    await tester.enterText(search, '旧正文专属短语');
    await tester.pumpAndSettle();
    await _tap(tester, round(5));
    expect(head(5).hitTestable(), findsOneWidget);
    expect(find.textContaining('旧正文专属短语', findRichText: true).hitTestable(),
        findsWidgets);
    expect(host.calls, isEmpty);
  });

  testWidgets(
      'session navigation closes menu and panels at the same open turn and offset',
      (tester) async {
    final host = _NavigationHost(pageSize: 36);
    final monitor = await _start(tester, host,
        width: 390, appearance: CloverAppearance.light, preview: false);
    await chooseRound(tester, 21);
    expect(currentRound(tester), startsWith('第 21 / 36 轮'));
    await tester.drag(_timeline, const Offset(0, -90));
    await tester.pumpAndSettle();
    await _tap(tester, _resumeDraft);
    await tester.enterText(_field, _offlineDraft);
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    final before = (
      round: currentRound(tester),
      offset: offset(tester),
      top: tester.getTopLeft(head(21)).dy,
    );
    void expectRestored() {
      expect(currentRound(tester), before.round);
      expect(offset(tester), closeTo(before.offset, .1));
      expect(tester.getTopLeft(head(21)).dy, closeTo(before.top, .1));
      expect(_draft(tester), _offlineDraft);
    }

    await _tap(tester, directory);
    expect(tester.getRect(round(21)).intersect(tester.getRect(directoryRows)),
        tester.getRect(round(21)));
    expect(find.text('在读'), findsOneWidget);
    final searchTop = tester.getTopLeft(search);
    await tester.drag(directoryRows, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(search), searchTop);
    await _tap(tester, closeDirectory);
    expectRestored();

    await _tap(tester, directory);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expectRestored();

    for (final dismiss in ['trigger', 'outside', 'back']) {
      await _tap(tester, more);
      expectReaderMenu(tester, 370, const Color(0xff086b52));
      switch (dismiss) {
        case 'trigger':
          await tester.tapAt(tester.getCenter(more));
        case 'outside':
          await tester.tapAt(tester.getCenter(_timeline));
        case 'back':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expectRestored();
    }

    await _tap(tester, more);
    await _tap(tester, menuItem('关注与通知'));
    expect(menu, findsNothing);
    expect(find.text('关注与通知'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('关注与通知'), findsNothing);
    expectRestored();

    for (final dismiss in ['close', 'barrier', 'back']) {
      await openInfo(tester);
      expect(find.text(host.primaryTitle), findsWidgets);
      switch (dismiss) {
        case 'close':
          await _tap(tester, closeInfo);
        case 'barrier':
          await tester.tapAt(const Offset(6, 25));
          await tester.pumpAndSettle();
        case 'back':
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
      }
      expectRestored();
    }
    host.revision++;
    await monitor.sync();
    await tester.pumpAndSettle();
    expectRestored();
    expect(find.byKey(const ValueKey('session-reader-follow')), findsNothing);
    expect(host.calls, isEmpty);
  });

  testWidgets(
      'session navigation combines list search and filters and restores its scroll position',
      (tester) async {
    final host = _NavigationHost(sessionCount: 56);
    await _start(tester, host,
        width: 390,
        appearance: CloverAppearance.light,
        preview: false,
        open: false);
    final filter = find.byKey(const ValueKey('tool-session-filter'));
    final list = find.byType(CustomScrollView);
    final position = tester.widget<CustomScrollView>(list).controller!;
    final project = find.widgetWithText(TextButton, _NavigationHost.project);
    final model = find.widgetWithText(TextButton, _NavigationHost.model);
    Finder apply(int count) =>
        find.widgetWithText(FilledButton, '查看 $count 个会话');
    Future<void> setDraft() async {
      await _tap(tester, filter);
      await _tap(tester, project);
      await _tap(tester, model);
    }

    await tester.enterText(listSearch, '导 航 会 话');
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -2100));
    await tester.pumpAndSettle();
    final middle = position.offset;
    expect(middle, greaterThan(1000));
    expect(filter.hitTestable(), findsOneWidget);
    final beforeTitle = tester
        .widget<Text>(find.textContaining('导航会话 ').hitTestable().first)
        .data!;
    final beforeCard = tester.getRect(find.text(beforeTitle));
    void expectOriginalList() {
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('55 个会话'), findsOneWidget);
      expect(position.offset, middle);
      expect(tester.getRect(find.text(beforeTitle)), beforeCard);
    }

    await setDraft();
    expect(apply(27), findsOneWidget);
    await _tap(tester, find.byTooltip('关闭筛选'));
    expectOriginalList();
    await setDraft();
    await tester.tapAt(const Offset(25, 40));
    await tester.pumpAndSettle();
    expectOriginalList();
    await setDraft();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expectOriginalList();
    await _tap(tester, filter);
    expect(_selectedFilter(tester, project), false);
    expect(_selectedFilter(tester, model), false);
    await _tap(tester, apply(55));
    expectOriginalList();
    await setDraft();
    expect(_selectedFilter(tester, project), true);
    expect(_selectedFilter(tester, model), true);
    await _tap(tester, apply(27));
    expect(position.offset, 0);
    expect(find.text('27 个会话'), findsOneWidget);
    expect(find.text('导航会话 1'), findsNothing);
    expect(find.text('导航会话 2'), findsNothing);
    expect(find.text('导航会话 3'), findsOneWidget);
    await tester.drag(list, const Offset(0, -610));
    await tester.pumpAndSettle();
    final before = position.offset;
    expect(before, greaterThan(100));
    final visible = find.textContaining('导航会话 ').hitTestable().first;
    final title = tester.widget<Text>(visible).data!;
    final top = tester.getTopLeft(find.text(title));
    await _tap(tester, find.text(title));
    expect(find.byType(SessionDetail), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(position.offset, closeTo(before, .1));
    expect(tester.getTopLeft(find.text(title)), top);
    expect(tester.widget<TextField>(listSearch).controller!.text, '导 航 会 话');
    expect(find.text('筛选 · 2'), findsOneWidget);
    await _tap(tester, filter);
    expect(_selectedFilter(tester, project), true);
    expect(_selectedFilter(tester, model), true);
    await _tap(tester, find.text('重置'));
    expect(apply(55), findsOneWidget);
    await _tap(tester, apply(55));
    expect(position.offset, 0);
    expect(find.text('筛选 · 2'), findsNothing);
  });

  final filterVisual = Platform.environment['CLOVER_FILTER_PREVIEW_OUTPUT'];
  testWidgets(
      'session filter stays usable with many long options and a keyboard',
      (tester) async {
    const longModel = 'ZZZModelWithAnUninterruptedLongIdentifierForReview';
    final host = _NavigationHost(previewData: {
      'sessions': [
        for (var index = 0; index < 20; index++)
          {
            'id': 'filter-session-$index',
            'title': '会话 $index',
            'project': '项目 $index · 移动端离线阅读和多设备缓存同步验收',
            'model': '$longModel-$index',
          }
      ]
    });
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _start(tester, host,
        width: 320,
        appearance: CloverAppearance.dark,
        textScale: 1.9,
        preview: filterVisual != null,
        open: false);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.viewPadding = const FakeViewPadding(top: 32, bottom: 48);
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 48);
    await tester.pumpAndSettle();
    await tester.enterText(listSearch, '会话');
    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tool-session-filter')));
    await tester.pump();
    await tester.pump();
    final sheet = find.byType(BottomSheet);
    final route = ModalRoute.of(tester.element(sheet))!;
    expect(route.transitionDuration, Duration.zero);
    expect(tester.testTextInput.isVisible, false);
    final apply = find.widgetWithText(FilledButton, '查看 20 个会话');
    expect(apply.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(apply).dy, lessThanOrEqualTo(568 - 210));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final footerTop = tester.getTopLeft(apply).dy;
    expect(tester.getBottomLeft(apply).dy, lessThan(568 - 24));

    final options = find.byKey(const ValueKey('tool-session-filter-options'));
    final scrollable =
        find.descendant(of: options, matching: find.byType(Scrollable));
    final lastModel = find.widgetWithText(TextButton, '$longModel-9');
    await tester.scrollUntilVisible(lastModel, 180, scrollable: scrollable);
    await tester.ensureVisible(lastModel);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(apply).dy, footerTop);
    expect(tester.getSize(lastModel).height, greaterThan(48));
    await _tap(tester, lastModel);
    expect(_selectedFilter(tester, lastModel), true);
    final label =
        tester.renderObject<RenderParagraph>(find.text('$longModel-9'));
    final lines = label.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: '$longModel-9'.length));
    expect(lines.map((box) => box.top).toSet().length, greaterThan(1));
    expect(lines.every((box) => box.bottom <= label.size.height), true);
    if (filterVisual != null) {
      await tester.ensureVisible(lastModel);
      await tester.pumpAndSettle();
      await _Screens(Directory(filterVisual)..createSync(recursive: true))
          .capture(tester, 'large', CloverAppearance.dark, 320);
    }
    await _tap(tester, find.widgetWithText(FilledButton, '查看 1 个会话'));
    expect(find.text('会话 9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'session navigation keeps the header pinned on a short narrow info panel',
      (tester) async {
    final host = _NavigationHost(device: _NavigationHost.longDevice);
    await _start(tester, host,
        width: 320,
        height: 568,
        appearance: CloverAppearance.dark,
        preview: false);
    await chooseRound(tester, 21);
    await _tap(tester, more);
    expectReaderMenu(tester, 306, const Color(0xff83d9b7));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(640, 620);
    await tester.pumpAndSettle();
    await openInfo(tester);
    final button = tester.getRect(closeInfo);
    expect(button.height, greaterThanOrEqualTo(44));
    expect(find.text('状态').hitTestable(), findsNothing);
    await tester.drag(infoBody, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('状态').hitTestable(), findsOneWidget);
    expect(tester.getRect(closeInfo), button);
    expect(find.text('会话信息').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, closeInfo);
    expect(currentRound(tester), startsWith('第 21 / 36 轮'));
  });

  testWidgets(
      'session navigation fades in for 140 ms and respects reduced motion',
      (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    await _start(tester, _NavigationHost(),
        width: 390, appearance: CloverAppearance.light, preview: false);
    FadeTransition readFade() => tester.widget<FadeTransition>(
          find
              .ancestor(
                of: closeDirectory,
                matching: find.byType(FadeTransition),
              )
              .first,
        );
    await tester.tap(directory);
    await tester.pump();
    await tester.pump();
    expect(readFade().opacity.value, closeTo(.45, .01));
    await tester.pump(const Duration(milliseconds: 70));
    expect(readFade().opacity.value, closeTo(.827, .01));
    await tester.pump(const Duration(milliseconds: 70));
    expect(readFade().opacity.value, closeTo(1, .01));
    await _tap(tester, closeDirectory);
    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpAndSettle();
    await tester.tap(directory);
    await tester.pump();
    await tester.pump();
    expect(
      (ModalRoute.of(tester.element(closeDirectory)) as PageRoute)
          .transitionDuration,
      Duration.zero,
    );
    expect(closeDirectory.hitTestable(), findsOneWidget);
    await _tap(tester, closeDirectory);
  });

  if (filterVisual != null) {
    setUpAll(_loadPreviewFonts);
    final output = Directory(filterVisual)..createSync(recursive: true);
    final data = jsonDecode(
            File('${output.parent.path}/html/sample.json').readAsStringSync())
        as Json;
    for (final appearance in [CloverAppearance.light, CloverAppearance.dark]) {
      testWidgets('session filter capture ${appearance.name}', (tester) async {
        final host = _NavigationHost(previewData: data, device: 'WJ-HOME');
        await _start(tester, host,
            width: 390, appearance: appearance, preview: true, open: false);
        final list = find.byType(CustomScrollView);
        final middle = find.text('按月预算选择 AI 模型');
        await tester.scrollUntilVisible(middle, 360,
            scrollable:
                find.descendant(of: list, matching: find.byType(Scrollable)));
        await tester.pumpAndSettle();
        final scroll = tester.widget<CustomScrollView>(list).controller!;
        scroll.jumpTo(scroll.offset +
            tester.getTopLeft(middle).dy -
            tester.getTopLeft(list).dy -
            12);
        await tester.pumpAndSettle();
        final screens = _Screens(output);
        await screens.capture(tester, 'middle', appearance, 390);

        await tester.tap(find.byKey(const ValueKey('tool-session-filter')));
        await tester.pump();
        final bottomSheet = find.byType(BottomSheet);
        final launch = tester.getTopLeft(bottomSheet).dy;
        await tester.pump(const Duration(milliseconds: 90));
        final midpoint = tester.getTopLeft(bottomSheet).dy;
        await tester.pump(const Duration(milliseconds: 90));
        final end = tester.getTopLeft(bottomSheet).dy;
        expect(launch, greaterThan(midpoint));
        expect(midpoint, greaterThan(end));
        expect(tester.getBottomLeft(bottomSheet).dy, 844);
        await _tap(tester, find.widgetWithText(TextButton, '三叶窗'));
        await _tap(tester, find.widgetWithText(TextButton, 'GPT-6.2 Sol'));
        expect(find.widgetWithText(FilledButton, '查看 6 个会话'), findsOneWidget);
        await screens.capture(tester, 'draft', appearance, 390);
      });
    }
  }

  final menuVisual = Platform.environment['CLOVER_READER_MENU_PREVIEW_OUTPUT'];
  final visual =
      menuVisual ?? Platform.environment['CLOVER_NAVIGATION_PREVIEW_OUTPUT'];
  if (visual != null) {
    setUpAll(_loadPreviewFonts);
    final output = Directory(visual);
    final data =
        jsonDecode(File('${output.path}/sample.json').readAsStringSync())
            as Json;
    for (final (width, height, appearance) in [
      (390, 844, CloverAppearance.light),
      (390, 844, CloverAppearance.dark),
      (320, 568, CloverAppearance.light),
      (320, 568, CloverAppearance.dark),
    ]) {
      testWidgets(
          'session navigation capture ${appearance.name} ${width}x$height',
          (tester) async {
        final host = _NavigationHost(previewData: data, pageSize: 36);
        final monitor = await _start(tester, host,
            width: width,
            height: height,
            appearance: appearance,
            preview: true,
            open: false);
        Future<void> capture(String state, {int? captureHeight}) async {
          final frame =
              tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
          await tester.runAsync(() async {
            final image = await frame.toImage(pixelRatio: 2);
            try {
              final bytes =
                  (await image.toByteData(format: ui.ImageByteFormat.png))!;
              await File(
                      '${output.path}/flutter-$state-${appearance.name}-${width}x${captureHeight ?? height}.png')
                  .writeAsBytes(bytes.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }

        if (menuVisual != null) {
          await _open(tester, host.primaryTitle);
          await chooseRound(tester, 21);
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 250)));
          await tester.pumpAndSettle();
          expect(currentRound(tester), startsWith('第 21 / 36 轮'));
          final shadowsWereDisabled = debugDisableShadows;
          debugDisableShadows = false;
          try {
            await _tap(tester, more);
            expectReaderMenu(
                tester,
                width == 390 ? 370 : 306,
                appearance == CloverAppearance.light
                    ? const Color(0xff086b52)
                    : const Color(0xff83d9b7));
            await capture('menu');
          } finally {
            debugDisableShadows = shadowsWereDisabled;
          }
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          return;
        }

        for (final (index, session) in monitor.sessions.indexed) {
          monitor.history(session).apply({
            'epoch': 'summary-${session.id}',
            'revision': 1,
            'turns': [
              host._historyTurn(
                  'summary', 0, session.updatedAt!.toIso8601String(), [
                host._message('summary', 'assistant',
                    host._samples[index]['summary'] as String,
                    phase: 'final')
              ]),
            ],
          }, historyPage: false);
        }
        await monitor.sync();
        await tester.pumpAndSettle();
        await capture('list');
        await _open(tester, host.primaryTitle);
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pumpAndSettle();
        await capture('latest');
        await chooseRound(tester, 21);
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pumpAndSettle();
        expect(currentRound(tester), startsWith('第 21 / 36 轮'));
        await capture('history');
        await tester.tap(directory);
        await tester.pump();
        await tester.pump();
        if (width == 390) {
          await capture('directory-0ms');
          await tester.pump(const Duration(milliseconds: 70));
          await capture('directory-70ms');
          await tester.pump(const Duration(milliseconds: 70));
        }
        await tester.pumpAndSettle();
        await capture('directory');
        await _tap(tester, closeDirectory);
        await _tap(tester, more);
        await tester.tap(menuItem('会话信息'));
        await tester.pump();
        await tester.pump();
        if (width == 390 && closeInfo.evaluate().isNotEmpty) {
          await capture('info-0ms');
          await tester.pump(const Duration(milliseconds: 70));
          await capture('info-70ms');
        }
        await tester.pumpAndSettle();
        await capture('info');
        await _tap(tester, closeInfo);
        if (width == 390) {
          final dispatcher = tester.binding.platformDispatcher;
          dispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
          await tester.pumpAndSettle();
          await tester.tap(directory);
          await tester.pump();
          await tester.pump();
          await capture('directory-reduced');
          await _tap(tester, closeDirectory);
        }
        if (width == 320) {
          tester.view.physicalSize = const Size(640, 620);
          await tester.pumpAndSettle();
          await openInfo(tester);
          await capture('info', captureHeight: 310);
          await tester.drag(infoBody, const Offset(0, -400));
          await tester.pumpAndSettle();
          await capture('info-scrolled', captureHeight: 310);
        }
      });
    }
  }
}
