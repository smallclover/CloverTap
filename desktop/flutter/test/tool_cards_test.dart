import 'package:clover_tap/bridge.dart';
import 'package:clover_tap/main.dart';
import 'package:clover_tap/tool_portrait.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_test.dart' show FixtureBridge;

class _CardBridge extends FixtureBridge {
  _CardBridge() {
    entries
      ..clear()
      ..addAll([
        {'id': 'qoder', 'enabled': true},
        {'id': 'workbuddy', 'enabled': true},
        {'id': 'antigravity', 'enabled': true},
      ]);
  }

  String model = 'auto';

  @override
  Future<dynamic> call(String op, [Json values = const {}]) async {
    if (op == 'discover') {
      return {
        'tools': [
          for (final entry in entries)
            {'id': entry['id'], 'kind': 'directory', 'status': 'found'},
        ],
      };
    }
    if (op != 'read') return super.call(op, values);
    return {
      'device': {
        'sourceStatus': {
          'qoder': 'ready',
          'workbuddy': 'empty',
          'antigravity': 'ready',
        },
        'toolModels': {
          'qoder': {
            'modelId': model,
            'actualModelId': 'google/gemini-3-pro',
            'source': 'active',
            'modelSource': 'selected',
          },
          'antigravity': {'modelId': 'unexpected-model', 'source': 'recent'},
        },
      },
    };
  }
}

void main() {
  void englishDesktop(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('en', 'US'),
    ];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguages') {
            return {
              'preference': 'system',
              'locales': ['en-US'],
            };
          }
          return false;
        });
  }

  const brands = {
    'qoder': 'Qoder',
    'workbuddy': 'WorkBuddy',
    'antigravity': 'Google Antigravity',
  };

  testWidgets(
    'desktop card identity stays with the tool and artwork follows model evidence',
    (tester) async {
      englishDesktop(tester);
      final bridge = _CardBridge();
      await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
      await tester.pumpAndSettle();

      final portrait = find.byType(DesktopToolPortrait);
      expect(portrait, findsNothing);
      expect(find.text('Qoder'), findsOneWidget);
      expect(find.text('WorkBuddy'), findsOneWidget);
      expect(find.text('Google Antigravity'), findsOneWidget);
      expect(
        find.text('Auto (google/gemini-3-pro) · Selected in active session'),
        findsOneWidget,
      );
      expect(
        find.text('unexpected-model · Recent session record'),
        findsOneWidget,
      );
      expect(find.text('Model not reported'), findsOneWidget);
      for (final id in brands.keys) {
        expect(find.byKey(ValueKey('tool-brand-$id')), findsOneWidget);
      }
      final qoderMark = find.byKey(const ValueKey('tool-brand-qoder'));
      final initial = tester.widget<Icon>(qoderMark).icon;
      Future<void> openPortrait(String title, String? modelId) async {
        final item = find.text(title);
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(tester.widget<DesktopToolPortrait>(portrait).modelId, modelId);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      await openPortrait('Qoder', 'google/gemini-3-pro');
      await openPortrait('WorkBuddy', null);
      await openPortrait('Google Antigravity', 'unexpected-model');
      bridge.model = 'claude-sonnet-4-6';
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tester.widget<Icon>(qoderMark).icon, initial);
      await openPortrait('Qoder', 'claude-sonnet-4-6');
    },
  );

  testWidgets('minimal desktop and discovery use all three brand marks', (
    tester,
  ) async {
    englishDesktop(tester);
    final bridge = _CardBridge()..minimal = true;
    bridge.entries.add({'id': 'codex', 'enabled': true});
    await tester.pumpWidget(DesktopApp(const [], serviceBridge: bridge));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopToolPortrait), findsNothing);
    for (final id in brands.keys) {
      expect(find.byKey(ValueKey('tool-brand-$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('tool-brand-codex')), findsNothing);
    expect(
      find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is DesktopToolMark && widget.toolId == 'codex',
        ),
        matching: find.byIcon(Icons.terminal),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Manage tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add tool'));
    await tester.pumpAndSettle();
    final dialog = find.byType(ToolSetup);
    for (final entry in brands.entries) {
      final tile = find.ancestor(
        of: find.descendant(of: dialog, matching: find.text(entry.value)),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(
          of: tile,
          matching: find.byKey(ValueKey('tool-brand-${entry.key}')),
        ),
        findsOneWidget,
      );
    }
  });
}
