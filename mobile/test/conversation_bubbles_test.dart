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

import 'device_book_test.dart' show FakeApi, FakeHost, fixturePairingBody, a, invite;

const _request = 'Review the changes';
const _progress = 'Checked the changed files';
const _replyStart = 'These are the review findings.';
const _replyEnd = 'End of the findings.';
const _localReplyId = 'clover-local-a-123e4567-e89b-42d3-a456-426614174001';
final _reply = [
  '### $_replyStart',
  '**Important** [reference](https://example.invalid) and `code()`.',
  for (var i = 1; i <= 24; i++) 'Finding $i is recorded for review.',
  _replyEnd,
].join('\n\n');

class _ConversationHost extends FakeHost {
  _ConversationHost() : super('Review workstation');

  static const _tool = {'id': 'codex', 'name': 'Codex'};

  @override
  Json get device => {
        ...super.device,
        'tools': [_tool],
      };

  @override
  List<Json> get sessions => [
        {...super.sessions.single, 'source': 'codex-local', 'tool': _tool},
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
          'modelId': 'qwen-review',
          'modelFamily': 'qwen',
          'messages': [
            {
              'id': 'request',
              'role': 'user',
              'text': _request,
              'content': [
                {'type': 'text', 'text': _request},
                {'type': 'image', 'id': 'review-image', 'available': false},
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
              'text': _reply,
            },
          ],
        },
      ],
    };
  }
}

void main() {
  for (final (theme, locale) in [
    for (final theme in CloverTheme.values)
      for (final locale in cloverSupportedLocales) (theme, locale),
  ]) {
    testWidgets(
        'session bubbles keep avatars and reader actions on a narrow phone (${theme.name}, ${locale.languageCode})',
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
      final book = DeviceBook(pairingBody: fixturePairingBody,
        buildApi: (pair) => _ConversationApi(pair, host),
        cache: SessionCache(
          directory: () async => throw StateError('Fixture has no disk cache'),
        ),
      )..foreground(false);
      addTearDown(book.dispose);
      await book.restore();
      await book.setTheme(theme);
      final monitor = await book.pair(invite(a, '192.168.31.161'));
      await monitor.sync();
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        supportedLocales: cloverSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: cloverThemeData(theme),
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
      await tapVisible(find.text(MobileCopy.openTool.render(locale)));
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
      expect(within(reply, find.text(MobileCopy.toolCloverOnly.render(locale, ['Codex']))), findsOneWidget);
      expect(within(request, find.text(MobileCopy.youClovertapOnly.render(locale))), findsNothing);
      expect(within(reply, find.textContaining('Important reference and code().')),
          findsOneWidget);
      expect(within(reply, find.textContaining('###')), findsNothing);
      expect(within(reply, find.textContaining('https://example.invalid')),
          findsNothing);
      final moe = theme == CloverTheme.moe;
      final avatarKey = find.byKey(const ValueKey('conversation-user-avatar'));
      final userAvatar = within(request, avatarKey);
      expect(within(request, find.byType(CloverUserAvatar)), findsOneWidget);
      expect(tester.widget<Image>(userAvatar).image,
          const AssetImage('assets/branding/user_avatar.png'));
      expect(within(reply, avatarKey), findsNothing);
      final replyAvatar = within(
        reply,
        moe
            ? find.byType(CloverModelAvatar)
            : find.byIcon(Icons.terminal_rounded),
      );
      expect(tester.getCenter(userAvatar).dx, greaterThan(viewport.width / 2));
      expect(tester.getRect(userAvatar).left,
          greaterThan(tester.getRect(requestText).right));
      expect(tester.getCenter(replyAvatar).dx, lessThan(viewport.width / 2));
      expect(tester.getRect(replyAvatar).right,
          lessThan(tester.getRect(replyText).left));
      if (moe) {
        expect(tester.widget<CloverModelAvatar>(replyAvatar).family, 'qwen');
      } else {
        expect(find.byType(CloverModelAvatar), findsNothing);
      }

      final image = within(request, find.text(MobileCopy.originalImageUnavailable.render(locale)));
      expect(image, findsOneWidget);
      await tapVisible(image);
      expect(find.text(MobileCopy.imagePosition.render(locale, [1,1])), findsOneWidget);
      expect(find.text(MobileCopy.originalImageUnavailable.render(locale)), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(_progress), findsNothing);
      await tapVisible(find.text(MobileCopy.showProgressUpdates.render(locale, [1])));
      expect(find.text(_progress), findsOneWidget);
      await tapVisible(find.text(MobileCopy.hideProgressUpdates.render(locale)));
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
      await tapVisible(within(reply, find.byTooltip(MobileCopy.copyFullText.render(locale))));
      expect(copied, _reply);
      expect(find.text(MobileCopy.copied.render(locale)), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      final expand = within(reply, find.text(MobileCopy.expandOriginal.render(locale)));
      await tapVisible(expand);
      expect(within(reply, find.text(_replyEnd)), findsOneWidget);
      await tapVisible(within(reply, find.text(MobileCopy.collapseOriginal.render(locale))));
      expect(expand, findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  }
}
