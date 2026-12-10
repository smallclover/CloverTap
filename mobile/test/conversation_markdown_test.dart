import 'package:agent_monitor/features/sessions/conversation_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GFM summaries use readable text and preserve block order and code', () {
    final summary = conversationMarkdownText(
      '## Heading\n\n'
      'Paragraph with **emphasis**, `inline()` and [a link](https://example.invalid).\n\n'
      '- **Item** with `inline code`\n'
      '  - Nested item\n\n'
      '> Quoted text\n\n'
      '| State | Count |\n'
      '| --- | ---: |\n'
      '| Passed | 2 |\n\n'
      '```dart\n'
      '  run();\n'
      '```\n\n'
      'Before ![Diagram](https://example.invalid/chart.png) after.\n\n'
      '![](https://example.invalid/image.png)',
      emptyImage: 'Image',
    );
    expect(summary,
        contains('Heading\n\nParagraph with emphasis, inline() and a link.'));
    expect(
        summary, contains('Item with inline code\nNested item\n\nQuoted text'));
    expect(summary, contains('State  Count\nPassed  2\n\n  run();'));
    expect(summary, contains('Before Diagram after.\n\nImage'));
    expect(summary, isNot(contains('https://')));
  });
}
