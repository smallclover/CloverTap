import 'package:agent_monitor/mobile_copy.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:clovertap_about/clover_locale.dart';
import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/model_art/model_art.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/session_cache.dart';
import 'package:agent_monitor/user_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_book_test.dart'
    show FakeApi, FakeHost, fixturePairingBody, a, invite;

const _request = 'Review the changes';
const _progress = 'Checked the changed files';
const _replyStart = 'These are the review findings.';
const _replyEnd = 'End of the findings.';
const _localReplyId = 'clover-local-a-123e4567-e89b-42d3-a456-426614174001';
final _reply = [
  '### $_replyStart',
  '**Important** [reference](https://example.invalid) and `code()`.',
  '> A quoted note.',
  '- First item\n  - Nested item',
  '| State | Count |\n| --- | ---: |\n| Passed | 2 |',
  '```dart\n  final code = "two spaces";\n```',
  for (var i = 1; i <= 24; i++) 'Finding $i is recorded for review.',
  _replyEnd,
].join('\n\n');

class _ConversationHost extends FakeHost {
  _ConversationHost({this.sessionModel = const {}})
      : super('Review workstation');

  static const _tool = {'id': 'codex', 'name': 'Codex'};
  final Json sessionModel;

  @override
  Json get device => {
        ...super.device,
        'tools': [_tool],
      };

  @override
  List<Json> get sessions => [
        {
          ...super.sessions.single,
          'source': 'codex-local',
          'tool': _tool,
          'modelId': null,
          'modelFamily': null,
          ...sessionModel,
        },
      ];
}

class _ConversationApi extends FakeApi {
  _ConversationApi(super.pairing, super.host);

  @override
  Future<Json> fetch(
    String path, {
    Map<String, String>? query,
    Json? body,
    bool authorized = true,
  }) async {
    if (!path.endsWith('/same-thread')) {
      return super
          .fetch(path, query: query, body: body, authorized: authorized);
    }
    return {
      'epoch': host.name,
      'revision': 1,
      'reset': true,
      'hasEarlier': false,
      'turns': [
        {
          'id': 'review-turn',
          'order': 0,
          'status': 'completed',
          'updatedAt': '2026-11-25T09:42:00Z',
          'modelId': 'gpt-6.2-sol',
          'modelSource': 'selected',
          'messages': [
            {
              'id': 'request',
              'role': 'user',
              'text': _request,
              'content': [
                {'type': 'text', 'text': _request},
                {'type': 'image', 'id': 'review-image', 'available': false},
                {'type': 'text', 'text': 'After the attachment'},
              ],
            },
            {
              'id': 'progress',
              'role': 'assistant',
              'phase': 'progress',
              'text': _progress,
            },
            {
              'id': _localReplyId,
              'role': 'assistant',
              'phase': 'final',
              'modelId': 'qwen-review',
              'modelFamily': 'qwen',
              'modelSource': 'reported',
              'text': _reply,
            },
          ],
        },
      ],
    };
  }
}

void main() {
  const selectedGpt = {
    'modelId': 'gpt-6.2-sol',
    'modelSource': 'selected',
  };
  const latestReport = {
    'modelId': 'openai/codex-mini-latest',
    'modelSource': 'reported',
  };
  Json reply(String id, [Json data = const {}]) => {
        'id': id,
        'role': 'assistant',
        'text': 'Reply $id',
        ...data,
      };
  Json turn(int order, List<Json> messages, [Json data = const {}]) => {
        'id': 'turn-$order',
        'order': order,
        'status': 'completed',
        'messages': messages,
        ...data,
      };

  for (final width in [320.0, 390.0]) {
    for (final appearance in CloverAppearance.values) {
      testWidgets(
          'rich reply tables and code at $width dp (${appearance.name})',
          (tester) async {
        const original = '**保留用户原文**';
        const linkText =
            'CloverTapComprehensiveSessionReviewScreenshotFinal.png';
        const linkTarget = 'https://example.invalid/report.png';
        const detail = '在两个主题下核对长文件名和会话详情的排版，并查看完整的结果。';
        const codeLine = '  final value =   "Spacing within a long code line '
            'stays exactly the same when the reader scrolls sideways";  ';
        final source = [
          '### 阅读排版',
          '保留 **重点** 和 `inline()`。',
          '| 页面 | 截图及说明 |\n| --- | --- |\n'
              '| 设备首页 | [$linkText]($linkTarget) $detail |\n'
              '| 筛选 |\n'
              '| ！ | []($linkTarget) |',
          '| 第一列详细状态 | 第二列详细状态 | 第三列详细状态 | '
              '第四列详细状态 | |\n'
              '| --- | --- | --- | --- | --- |\n'
              '| 可阅读的宽表格 | Another wide cell | 长内容仍可阅读 | '
              'Fourth column details | 末尾一列完整展示 |',
          '```dart\n$codeLine\n\n  run(value);\n```',
          'Before ![Diagram](https://example.invalid/image.png) after.',
          '> Quoted text',
          '1. First item\n   - Nested item',
          for (var i = 1; i <= 24; i++)
            'Finding $i ${'is recorded for review ' * 3}.',
        ].join('\n\n');
        await _openAvatarReader(
          tester,
          _ConversationHost(),
          [
            turn(0, [
              {'id': 'original', 'role': 'user', 'text': original},
              reply('rich', {'text': source}),
            ]),
          ],
          viewport: Size(width, 844),
          appearance: appearance,
        );

        Finder within(Finder parent, Finder child) =>
            find.descendant(of: parent, matching: child);
        Finder rich(Finder child) => _inReply(0, 'rich', child);
        Finder horizontalView(Finder child) => find.ancestor(
              of: child,
              matching: find.byWidgetPredicate((widget) =>
                  widget is SingleChildScrollView &&
                  widget.scrollDirection == Axis.horizontal),
            );
        ScrollPosition position(Finder view) => tester
            .state<ScrollableState>(within(
              view,
              find.byWidgetPredicate((widget) =>
                  widget is Scrollable &&
                  axisDirectionToAxis(widget.axisDirection) == Axis.horizontal),
            ))
            .position;

        expect(_inReply(0, 'original', find.text(original)), findsOneWidget);
        expect(rich(find.text('Expand original')), findsOneWidget);
        final tables = rich(find.byType(Table));
        expect(tables, findsNWidgets(2));
        final fitting = tables.first;
        final fittingView = horizontalView(fitting);
        expect(position(fittingView).maxScrollExtent, 0);
        expect(tester.getSize(fitting).width,
            closeTo(tester.getSize(fittingView).width, .1));
        final rows = tester.widget<Table>(fitting).children;
        final short = find.byWidget(rows[1].children[0]);
        final long = find.byWidget(rows[1].children[1]);
        expect(
            tester.getSize(short).width, lessThan(tester.getSize(long).width));
        expect(tester.getSize(long).width, greaterThan(160));
        expect(rows[2].children, hasLength(2));
        expect(rows[3].children, hasLength(2));
        expect(
          tester.getTopLeft(within(fitting, find.text('页面'))).dx,
          closeTo(tester.getTopLeft(within(fitting, find.text('设备首页'))).dx, .1),
        );

        final link = within(fitting, find.textContaining(linkText));
        await tester.ensureVisible(link);
        await tester.pumpAndSettle();
        final messenger = tester.binding.defaultBinaryMessenger;
        String? copied;
        messenger.setMockMethodCallHandler(SystemChannels.platform,
            (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String;
          }
          return null;
        });
        addTearDown(() =>
            messenger.setMockMethodCallHandler(SystemChannels.platform, null));
        await tester.tapAt(tester.getTopLeft(link) + const Offset(8, 10));
        await tester.pump(const Duration(seconds: 1));
        expect(copied, linkTarget);

        final wideView = horizontalView(tables.last);
        await tester.ensureVisible(wideView);
        await tester.pumpAndSettle();
        expect(position(wideView).maxScrollExtent, greaterThan(0));
        await tester.drag(wideView, const Offset(-170, 0));
        await tester.pumpAndSettle();
        expect(position(wideView).pixels, greaterThan(0));

        final code = rich(find.text('$codeLine\n\n  run(value);'));
        final codeView = horizontalView(code);
        await tester.ensureVisible(codeView);
        await tester.pumpAndSettle();
        expect(position(codeView).maxScrollExtent, greaterThan(0));
        await tester.drag(codeView, const Offset(-170, 0));
        await tester.pumpAndSettle();
        expect(position(codeView).pixels, greaterThan(0));
        expect(tester.getTopLeft(tables.last).dy,
            lessThan(tester.getTopLeft(code).dy));
        expect(tester.getTopLeft(code).dy,
            lessThan(tester.getTopLeft(rich(find.text('Diagram'))).dy));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('reply portrait uses the concrete model scoped to its turn',
      (tester) async {
    final host = _ConversationHost(sessionModel: latestReport);
    await _openAvatarReader(tester, host, [
      turn(0, [reply('past')]),
      turn(
          1,
          [
            reply('actual', {
              'modelId': 'qwen-review',
              'modelSource': 'reported',
            }),
            reply('unattributed'),
          ],
          selectedGpt),
      turn(
          2,
          [
            reply('progress', {'phase': 'progress'}),
            reply('latest'),
          ],
          selectedGpt),
    ]);

    await _expectReplyPortrait(tester, 2, 'latest', 'gpt.jpg');
    expect(
      _inReply(
          2, 'latest', find.byTooltip('Selected for this turn · GPT-6.2 Sol')),
      findsOneWidget,
    );
    await _tapReaderControl(tester, 'Progress · 1');
    expect(
        _inReply(2, 'progress', find.text('Reply progress')), findsOneWidget);
    expect(
        _inReply(2, 'progress', find.byType(CloverModelAvatar)), findsNothing);
    expect(tester.getTopLeft(find.text('Reply progress')).dy,
        greaterThan(tester.getTopLeft(find.text('Progress · 1')).dy));

    await _tapReaderControl(tester, 'Turn 2');
    await _expectReplyPortrait(tester, 1, 'actual', 'qwen.jpg');
    expect(
      _inReply(1, 'actual', find.byTooltip('Actual reply model · qwen-review')),
      findsOneWidget,
    );
    await _expectReplyPortrait(tester, 1, 'unattributed', 'gpt.jpg');
    expect(
      _inReply(1, 'unattributed',
          find.byTooltip('Selected for this turn · GPT-6.2 Sol')),
      findsOneWidget,
    );
    await _tapReaderControl(tester, 'Turn 1');
    expect(
      _inReply(0, 'past', find.byIcon(Icons.help_outline_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('turn actual model resolves Auto for the reply portrait',
      (tester) async {
    await _openAvatarReader(tester, _ConversationHost(), [
      turn(0, [
        reply('unknown-auto')
      ], {
        'modelId': 'Auto',
        'modelSource': 'selected',
      }),
      turn(1, [
        reply('resolved-auto')
      ], {
        'modelId': 'Auto',
        'modelSource': 'selected',
        'actualModelId': 'google/gemini-3-pro',
      }),
    ]);

    await _expectReplyPortrait(tester, 1, 'resolved-auto', 'gemini.jpg');
    expect(
      _inReply(1, 'resolved-auto',
          find.byTooltip('Turn model · google/gemini-3-pro')),
      findsOneWidget,
    );
    await _tapReaderControl(tester, 'Turn 1');
    expect(
      _inReply(0, 'unknown-auto', find.byIcon(Icons.help_outline_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('a running turn keeps its latest progress inside the disclosure',
      (tester) async {
    await _openAvatarReader(tester, _ConversationHost(), [
      turn(0, [
        reply('live-step', {'phase': 'progress'}),
      ], {
        'status': 'running'
      }),
    ]);

    final count = find.text('Progress · 1');
    expect(count, findsOneWidget);
    expect(find.text('Reply live-step'), findsNothing);
    await _tapReaderControl(tester, 'Progress · 1');
    expect(find.text('Reply live-step'), findsOneWidget);
    expect(
        _inReply(0, 'live-step', find.byType(CloverModelAvatar)), findsNothing);
    await _tapReaderControl(tester, 'Progress · 1');
    expect(find.text('Reply live-step'), findsNothing);
  });

  for (final (theme, locale, appearance) in [
    for (final theme in CloverTheme.values)
      for (final locale in cloverSupportedLocales)
        for (final appearance in CloverAppearance.values)
          (theme, locale, appearance),
  ]) {
    testWidgets(
        'narrow session reader (${theme.name}, ${locale.languageCode}, ${appearance.name})',
        (
      tester,
    ) async {
      MobileCopy.activeLocale = locale;
      const viewport = Size(320, 900);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      FlutterSecureStorage.setMockInitialValues({});
      final host = _ConversationHost();
      final book = DeviceBook(
        pairingBody: fixturePairingBody,
        buildApi: (pair) => _ConversationApi(pair, host),
        cache: SessionCache(
          directory: () async => throw StateError('Fixture has no disk cache'),
        ),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      await book.setTheme(theme);
      await book.setAppearance(appearance);
      final monitor = await book.pair(invite(a, '192.168.240.17'));
      await monitor.sync();
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        supportedLocales: cloverSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: cloverThemeData(theme, appearance: appearance),
        home: MonitorHome(book: book),
      ));
      await tester.pumpAndSettle();

      Future<void> tapVisible(Finder finder) async {
        await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tapVisible(find.byKey(const ValueKey('device-banner-$a')));
      await tapVisible(find.byKey(const ValueKey('wallet-open-tool')));
      expect(
        find.text(MobileCopy.sessionProgressUnavailable.render(locale)),
        findsOneWidget,
      );
      await tapVisible(find.text('Saved conversation'));
      await monitor.sync();
      await tester.pumpAndSettle();

      expect(find.byType(SessionDetail), findsOneWidget);
      final request = find.byKey(const ValueKey('review-turn/request'));
      final reply = find.byKey(const ValueKey('review-turn/$_localReplyId'));
      Finder within(Finder card, Finder child) =>
          find.descendant(of: card, matching: child);
      final requestText = within(request, find.text(_request));
      final replyText = within(reply, find.textContaining(_replyStart));
      expect(replyText, findsOneWidget);
      expect(
          within(reply,
              find.text(MobileCopy.toolCloverOnly.render(locale, ['Codex']))),
          findsOneWidget);
      expect(
          within(
              request, find.text(MobileCopy.youClovertapOnly.render(locale))),
          findsNothing);
      expect(
          within(reply, find.textContaining('Important reference and code().')),
          findsOneWidget);
      expect(within(reply, find.textContaining('###')), findsNothing);
      expect(within(reply, find.textContaining('https://example.invalid')),
          findsNothing);
      final moe = theme == CloverTheme.moe;
      final provenance =
          '${MobileCopy.actualReplyModel.render(locale)} · qwen-review';
      expect(
          within(
              reply, moe ? find.byTooltip(provenance) : find.text(provenance)),
          findsOneWidget);
      final avatarKey = find.byKey(const ValueKey('conversation-user-avatar'));
      final userAvatar = within(request, avatarKey);
      expect(within(request, find.byType(CloverUserAvatar)),
          moe ? findsNothing : findsOneWidget);
      expect(within(reply, avatarKey), findsNothing);
      final replyAvatar = within(
        reply,
        moe
            ? find.byType(CloverModelAvatar)
            : find.byIcon(Icons.terminal_rounded),
      );
      expect(tester.getCenter(replyAvatar).dx, lessThan(viewport.width / 2));
      if (moe) {
        expect(tester.widget<CloverModelAvatar>(replyAvatar).family, 'qwen');
        expect(tester.getRect(replyAvatar).bottom,
            lessThan(tester.getRect(replyText).top));
        expect(tester.getRect(requestText).left,
            greaterThan(tester.getRect(replyText).left));
      } else {
        expect(find.byType(CloverModelAvatar), findsNothing);
        expect(
          tester.widget<Image>(userAvatar).image,
          appearance == CloverAppearance.dark
              ? const AssetImage('assets/branding/user_avatar_dark.png')
              : const AssetImage('assets/branding/user_avatar.png'),
        );
        expect(
            tester.getCenter(userAvatar).dx, greaterThan(viewport.width / 2));
        expect(tester.getRect(userAvatar).left,
            greaterThan(tester.getRect(requestText).right));
        expect(tester.getRect(replyAvatar).right,
            lessThan(tester.getRect(replyText).left));
      }

      final image = within(request,
          find.text(MobileCopy.originalImageUnavailable.render(locale)));
      expect(image, findsOneWidget);
      final afterImage = within(request, find.text('After the attachment'));
      expect(tester.getTopLeft(image).dy,
          greaterThan(tester.getTopLeft(requestText).dy));
      expect(tester.getTopLeft(afterImage).dy,
          greaterThan(tester.getTopLeft(image).dy));
      await tapVisible(image);
      expect(find.text(MobileCopy.imagePosition.render(locale, [1, 1])),
          findsOneWidget);
      expect(find.text(MobileCopy.originalImageUnavailable.render(locale)),
          findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(_progress), findsNothing);
      await tapVisible(find.text(
          (moe ? MobileCopy.progressRecords : MobileCopy.showProgressUpdates)
              .render(locale, [1])));
      expect(find.text(_progress), findsOneWidget);
      await tapVisible(find.text(moe
          ? MobileCopy.progressRecords.render(locale, [1])
          : MobileCopy.hideProgressUpdates.render(locale)));
      expect(find.text(_progress), findsNothing);

      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String;
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      if (moe) {
        final label =
            within(reply, find.byKey(const ValueKey('message-copy-label')));
        await tester.ensureVisible(label);
        await tester.longPress(label);
        await tester.pumpAndSettle();
      } else {
        await tapVisible(within(
            reply, find.byTooltip(MobileCopy.copyFullText.render(locale))));
      }
      expect(copied, _reply);
      expect(find.text(MobileCopy.copied.render(locale)), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      final expand =
          within(reply, find.text(MobileCopy.expandOriginal.render(locale)));
      await tapVisible(expand);
      expect(within(reply, find.text(_replyEnd)), findsOneWidget);
      final table = within(reply, find.byType(Table));
      final code = within(
          reply,
          find.textContaining('  final code = "two spaces";',
              findRichText: true));
      expect(table, findsOneWidget);
      expect(code, findsOneWidget);
      expect(tester.getTopLeft(table).dy, lessThan(tester.getTopLeft(code).dy));
      await tapVisible(
          within(reply, find.text(MobileCopy.collapseOriginal.render(locale))));
      expect(expand, findsOneWidget);
      await tapVisible(
          find.text(MobileCopy.turnWithPreview.render(locale, [1, ''])));
      expect(request, findsNothing);
      await tapVisible(find.text(MobileCopy.turnWithPreview
          .render(locale, [1, moe ? '' : ' · $_request'])));
      expect(request, findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining(_replyStart), findsOneWidget);
      expect(find.textContaining('###'), findsNothing);

      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _openAvatarReader(
  WidgetTester tester,
  _ConversationHost host,
  List<Json> turns, {
  Size viewport = const Size(390, 844),
  CloverAppearance appearance = CloverAppearance.light,
}) async {
  const locale = Locale('en');
  MobileCopy.activeLocale = locale;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  FlutterSecureStorage.setMockInitialValues({});
  host.turnFixture = {
    'epoch': host.name,
    'revision': 1,
    'reset': true,
    'hasEarlier': false,
    'turns': turns,
  };
  final book = DeviceBook(
    pairingBody: fixturePairingBody,
    buildApi: (pair) => FakeApi(pair, host),
    cache: SessionCache(
      directory: () async => throw StateError('Fixture has no disk cache'),
    ),
  )..foreground(false);
  addTearDown(book.dispose);
  await book.restore();
  await book.setTheme(CloverTheme.moe);
  await book.setAppearance(appearance);
  final monitor = await book.pair(invite(a, '192.168.240.17'));
  await monitor.sync();
  await tester.pumpWidget(DefaultAssetBundle(
    bundle: _PortraitTestBundle(),
    child: MaterialApp(
      locale: locale,
      supportedLocales: cloverSupportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: cloverThemeData(CloverTheme.moe, appearance: appearance),
      home: MonitorHome(book: book),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('device-banner-$a')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('wallet-open-tool')));
  await tester.pumpAndSettle();
  await _tapReaderControl(tester, 'Saved conversation');
  await monitor.sync();
  await tester.pumpAndSettle();
}

// The artwork collection caches its load future per bundle. A fresh bundle
// keeps that future in the current widget test's clock.
class _PortraitTestBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

Future<void> _tapReaderControl(WidgetTester tester, String label) async {
  final control = find.text(label);
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Finder _inReply(int turn, String reply, Finder child) => find.descendant(
      of: find.byKey(ValueKey('turn-$turn/$reply')),
      matching: child,
    );

Future<void> _expectReplyPortrait(
  WidgetTester tester,
  int turn,
  String reply,
  String asset,
) async {
  final decoded = _inReply(
    turn,
    reply,
    find.byWidgetPredicate(
        (widget) => widget is RawImage && widget.image != null),
  );
  // Asset decoding completes outside the widget test's fake clock.
  await tester.runAsync(() async {
    final timer = Stopwatch()..start();
    while (decoded.evaluate().isEmpty &&
        timer.elapsed < const Duration(seconds: 3)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  expect(decoded, findsOneWidget);
  final image = tester.widget<Image>(_inReply(turn, reply, find.byType(Image)));
  expect(
    (image.image as ResizeImage).imageProvider,
    AssetImage('assets/models/$asset'),
  );
}
