import 'dart:convert';

import 'mobile_copy.dart';

/// The wire text has a readable fallback for older clients. Offsets identify
/// only generated hints, so the same words in the reply stay as written.
class DesktopPreviewText {
  const DesktopPreviewText(this.wireText, [this.offsets = const []]);

  factory DesktopPreviewText.from(String text, Object? offsets) {
    if (offsets is List && offsets.isNotEmpty) {
      var end = 0;
      final valid = <int>[];
      for (final offset in offsets) {
        if (offset is! int ||
            offset < end ||
            offset > text.length - _fallback.length ||
            !text.startsWith(_fallback, offset)) {
          return _readLegacy(text);
        }
        valid.add(offset);
        end = offset + _fallback.length;
      }
      return DesktopPreviewText(text, List.unmodifiable(valid));
    }
    return _readLegacy(text);
  }

  final String wireText;
  final List<int> offsets;
  static const _fallback = '请在电脑端查看此预览。';
  static const _marker = '\uE200visualize\uE202';
  static final _reference =
      RegExp('^$_marker([^\uE200-\uE202]+)\uE201([ \\t]*)' r'$');
  static final _path = RegExp(
      r'^(?:[a-z]:[\\/]|\\\\|/)[^\x00-\x1f\x7f]*\.html$',
      caseSensitive: false);
  static final _lineEnd = RegExp(r'\r\n|\r|\n');
  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static final _quote = RegExp(r'^ {0,3}>');
  static final _heading = RegExp(r'^ {0,3}#{1,6}(?:[ \t]|$)');
  static final _ticks = RegExp(r'(\\*)(`+)');

  String get display {
    if (offsets.isEmpty) return wireText;
    final hint = MobileCopy.desktopPreview.current;
    final result = StringBuffer();
    var cursor = 0;
    for (final offset in offsets) {
      result.write(wireText.substring(cursor, offset));
      result.write(hint);
      cursor = offset + _fallback.length;
    }
    return (result..write(wireText.substring(cursor))).toString();
  }

  static DesktopPreviewText _readLegacy(String text) {
    if (!text.contains(_marker)) return DesktopPreviewText(text);
    final lines = text.split(_lineEnd);
    final ends = _lineEnd.allMatches(text).toList();
    final previews = <int>{};
    var proseStart = 0;
    String? fence;
    var quoted = false;

    void findPreviews(int end) {
      final code = _inlineCodeLines(lines, proseStart, end);
      for (var i = proseStart; i < end; i++) {
        if (!code.contains(i) && _isReference(lines[i])) previews.add(i);
      }
    }

    // Match the desktop format on its own prose line, outside Markdown
    // fences, multiline code spans, and block quotes with lazy continuations.
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final match = _fence.firstMatch(line);
      final marker = match?[1];
      final rest = match?[2] ?? '';
      if (fence != null) {
        if (marker != null &&
            marker[0] == fence[0] &&
            marker.length >= fence.length &&
            rest.trim().isEmpty) {
          fence = null;
          proseStart = i + 1;
        }
        continue;
      }
      final opensFence =
          marker != null && (marker[0] == '~' || !rest.contains('`'));
      final quote = _quote.hasMatch(line);
      if (line.trim().isEmpty ||
          opensFence ||
          quote ||
          _heading.hasMatch(line)) {
        findPreviews(i);
        proseStart = i + 1;
        quoted = quote;
        if (opensFence) fence = marker;
      } else if (quoted) {
        proseStart = i + 1;
      }
    }
    if (fence == null) findPreviews(lines.length);
    if (previews.isEmpty) return DesktopPreviewText(text);

    final cleaned = StringBuffer();
    final offsets = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (previews.contains(i)) {
        offsets.add(cleaned.length);
        cleaned.write(_fallback);
        cleaned.write(_reference.firstMatch(lines[i])![2]);
      } else {
        cleaned.write(lines[i]);
      }
      if (i < ends.length) cleaned.write(ends[i][0]);
    }
    return DesktopPreviewText(cleaned.toString(), List.unmodifiable(offsets));
  }

  static bool _isReference(String line) {
    final json = _reference.firstMatch(line)?[1];
    if (json == null) return false;
    try {
      final data = jsonDecode(json);
      return data is Map<String, dynamic> &&
          data['path'] is String &&
          _path.hasMatch(data['path'] as String) &&
          data.keys.every(const {'path', 'mode', 'title'}.contains) &&
          (!data.containsKey('mode') || data['mode'] == 'wide') &&
          (!data.containsKey('title') || data['title'] is String);
    } on FormatException {
      return false;
    }
  }

  static Set<int> _inlineCodeLines(List<String> lines, int start, int end) {
    final runs = <({int line, int length, int openingLength})>[
      for (var i = start; i < end; i++)
        for (final run in _ticks.allMatches(lines[i]))
          (
            line: i,
            length: run[2]!.length,
            openingLength: run[2]!.length - run[1]!.length % 2,
          ),
    ];
    final next = <int, int>{};
    final closing = <int, int>{};
    for (var i = runs.length - 1; i >= 0; i--) {
      final run = runs[i];
      if (next[run.openingLength] case final close?) closing[i] = close;
      next[run.length] = i;
    }
    final code = <int>{};
    for (var i = 0; i < runs.length; i++) {
      if (closing[i] case final close?) {
        for (var line = runs[i].line + 1; line < runs[close].line; line++) {
          code.add(line);
        }
        i = close;
      }
    }
    return code;
  }
}
