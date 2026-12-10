import 'dart:convert';

import 'package:agent_monitor/devices.dart';
import 'package:agent_monitor/main.dart';
import 'package:agent_monitor/mobile_copy.dart';
import 'package:agent_monitor/monitor.dart';
import 'package:agent_monitor/notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'language choices follow the ordered system list, persist, and update open routes',
      (tester) async {
    final platform = tester.binding.platformDispatcher;
    platform.localesTestValue = const [
      Locale('fr'),
      Locale('ja'),
      Locale('en')
    ];
    addTearDown(platform.clearLocalesTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 860);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    FlutterSecureStorage.setMockInitialValues({
      DeviceBook.storageKey: jsonEncode({'theme': 'minimal', 'devices': []}),
    });

    Future<void> openSettings() async {
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
    }

    Future<void> pick(String title, String choice) async {
      await tester.tap(find.widgetWithText(ListTile, title));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(SimpleDialog), matching: find.text(choice)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    expect(find.text('マイデバイス'), findsOneWidget);
    await openSettings();
    expect(find.text('システムに合わせる'), findsOneWidget);
    platform.localesTestValue = const [
      Locale.fromSubtags(
          languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW')
    ];
    await tester.pumpAndSettle();
    expect(find.text('跟随系统'), findsOneWidget);
    await pick('应用语言', 'English');
    expect(find.text('System notifications'), findsOneWidget);
    platform.localesTestValue = const [Locale('ja')];
    await tester.pumpAndSettle();
    expect(find.text('App language'), findsOneWidget);
    final stored = jsonDecode(
        (await const FlutterSecureStorage().read(key: DeviceBook.storageKey))!);
    expect(stored, {
      'theme': 'minimal',
      'appearance': 'light',
      'devices': [],
      'language': 'en',
    });

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const CloverTapApp());
    await tester.pumpAndSettle();
    expect(find.text('My devices'), findsOneWidget);
    await openSettings();
    await pick('App language', '日本語');
    expect(find.text('アプリの言語'), findsOneWidget);
    await pick('アプリの言語', '简体中文');
    expect(find.text('应用语言'), findsOneWidget);
    await pick('应用语言', '跟随系统');
    expect(find.text('システムに合わせる'), findsOneWidget);
    platform.localesTestValue = const [Locale('de'), Locale('fr')];
    await tester.pumpAndSettle();
    expect(find.text('Follow system'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste pairing code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'invalid');
    await tester.pump();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid pairing code. Copy it again from the computer.'),
        findsOneWidget);
    platform.localesTestValue = const [Locale('ja')];
    await tester.pumpAndSettle();
    expect(find.text('QR コードをスキャン'), findsOneWidget);
    expect(find.text('ペア設定コードが正しくありません。パソコンからコピーし直してください。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notification language preserves exact route IDs',
      (tester) async {
    const channel = MethodChannel('clovertap/notifications');
    final sent = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      return <String, Object?>{};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const target = NoticeTarget('设备{0}', 'tool', '项目', 'session', 'ターン');
    for (final (language, title) in [
      ('zh', '未命名会话'),
      ('en', 'Untitled session'),
      ('ja', '無題のセッション'),
    ]) {
      MobileCopy.activeLocale = Locale(language);
      await const AndroidFollowNotices().showCompleted(
        CompletionNotice(target.address, {target.turn!: null}),
      );
      expect(sent.last.method, 'showCompleted');
      expect(sent.last.arguments, containsPair('title', title));
      for (final entry
          in NoticeTarget.forSession(target.address, null).toJson().entries) {
        expect(sent.last.arguments, containsPair(entry.key, entry.value));
      }
      expect(
          sent.last.arguments['turns'], [containsPair('turnId', target.turn)]);
      await const AndroidFollowNotices().showCompleted(
        CompletionNotice(
          target.address,
          {
            target.turn!:
                TurnActivity(target.turn!, 53, TaskStatus.completed, null),
          },
          title: 'Bilingual 会话',
          source: 'Codex · Desktop',
        ),
      );
      expect(sent.last.arguments, containsPair('title', 'Bilingual 会话'));
      expect(sent.last.arguments['turns'], [containsPair('turnOrder', 53)]);
      expect(sent.last.arguments, containsPair('source', 'Codex · Desktop'));
    }
  });

  test('only marked placeholders and the reserved project ID are localized',
      () {
    MobileCopy.activeLocale = const Locale('en');
    Map<String, dynamic> row({String? kind, String? project}) => {
          'id': 's',
          'source': 'codex-local',
          'projectId': project ?? 'user-project',
          'project': '未分组',
          'title': '未命名会话',
          if (kind != null) 'titleKind': kind,
        };
    expect(Session.from(row()).displayTitle, '未命名会话');
    expect(Session.from(row()).displayProject, '未分组');
    final marked = Session.from(
        row(kind: 'untitled', project: 'd5a000000000000000000001'));
    expect(Session.from(marked.toJson()).displayTitle, 'Untitled session');
    expect(marked.displayProject, 'Ungrouped');
    expect(marked.toJson()['title'], '未命名会话');
    MobileCopy.activeLocale = const Locale('ja');
    expect(marked.displayTitle, '無題のセッション');
    expect(MobileCopy.workingDirectory.format(['folder/{0}/{1}']),
        '作業ディレクトリ：folder/{0}/{1}');
  });
}
