import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

List<md.Node> parseConversationMarkdown(String source) {
  final document = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  return document.parseLines(const LineSplitter().convert(source));
}

String conversationMarkdownText(String source, {String emptyImage = ''}) {
  String textOf(md.Node node) {
    if (node is! md.Element) return node.textContent;
    if (node.tag == 'img') {
      final alt = node.attributes['alt'];
      return alt == null || alt.isEmpty ? emptyImage : alt;
    }
    if (node.tag == 'br') return '\n';
    if (node.tag == 'li') {
      final text = StringBuffer();
      var previousBlock = false;
      for (final child in node.children ?? const <md.Node>[]) {
        final block = child is md.Element &&
            const {'p', 'ul', 'ol', 'blockquote', 'pre', 'table'}
                .contains(child.tag);
        if (text.isNotEmpty && (block || previousBlock)) text.writeln();
        text.write(textOf(child));
        previousBlock = block;
      }
      return text.toString();
    }
    final separator = switch (node.tag) {
      'ul' || 'ol' || 'blockquote' || 'table' || 'thead' || 'tbody' => '\n',
      'tr' => '  ',
      _ => '',
    };
    return node.children?.map(textOf).join(separator) ?? '';
  }

  return parseConversationMarkdown(source).map(textOf).join('\n\n').trimRight();
}
