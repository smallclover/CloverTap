import 'dart:ui' as ui;

import 'package:agent_monitor/model_art/model_art.dart';
import 'package:clovertap_about/model_families.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _toolIds = <String, String>{
  'codex': 'gpt',
  'claude-code': 'claude',
  'deepseek-harness': 'deepseek',
  'opencode': 'opencode',
};

Finder _image(String asset) => find.byWidgetPredicate((widget) =>
    widget is Image &&
    widget.image is AssetImage &&
    (widget.image as AssetImage).assetName == asset);

void main() {
  test('tool aliases map to model families', () {
    expect(cloverToolModelFamily('codex'), 'gpt');
    expect(cloverToolModelFamily('claude-code'), 'claude');
    expect(cloverToolModelFamily('deepseek-harness'), 'deepseek');
    expect(isOpenCodeTool('opencode'), isTrue);
    expect(cloverToolModelFamily('unlisted'), isNull);
  });

  for (final entry in _toolIds.entries) {
    testWidgets('${entry.key} uses its bundled illustration offline',
        (tester) async {
      final asset = 'assets/models/terminal-${entry.value}.png';
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 110,
              child: CloverToolArtwork(toolId: entry.key),
            ),
          ),
        ));
        final deadline = Stopwatch()..start();
        while (_image(asset).evaluate().isEmpty &&
            deadline.elapsed.inSeconds < 3) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(_image(asset), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('${entry.key} tool mark is bundled and decodes', () async {
      final data = await rootBundle.load('assets/tools/${entry.key}.png');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final frame = await codec.getNextFrame();
      expect((frame.image.width, frame.image.height), (64, 64));
      frame.image.dispose();
      codec.dispose();
    });
  }

  testWidgets('unknown tools use a terminal without a model image',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CloverToolArtwork(toolId: 'unlisted')),
    ));
    expect(find.byIcon(Icons.terminal_rounded), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('the generic backdrop loads only when requested', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CloverToolBackdrop(toolId: 'unlisted')),
    ));
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
          body: CloverToolBackdrop(
        toolId: 'unlisted',
        fallbackToTerminal: true,
      )),
    ));
    expect(_image('assets/models/terminal-default.png'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
