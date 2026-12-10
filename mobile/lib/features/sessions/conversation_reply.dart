import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';
import 'conversation_markdown.dart';

class ConversationReply extends StatefulWidget {
  const ConversationReply({
    super.key,
    required this.source,
    required this.style,
    required this.onLink,
  });

  final String source;
  final TextStyle style;
  final ValueChanged<String> onLink;

  @override
  State<ConversationReply> createState() => _ConversationReplyState();
}

class _ConversationReplyState extends State<ConversationReply>
    implements MarkdownBuilderDelegate {
  final _links = <TapGestureRecognizer>[];
  late List<md.Node> _nodes;
  late List<Widget> _blocks;

  @override
  void initState() {
    super.initState();
    _nodes = _replyNodes(parseConversationMarkdown(widget.source));
  }

  @override
  void didUpdateWidget(ConversationReply oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _nodes = _replyNodes(parseConversationMarkdown(widget.source));
    }
    if (oldWidget.source != widget.source || oldWidget.style != widget.style) {
      _rebuild();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rebuild();
  }

  void _disposeLinks() {
    for (final link in _links) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  @override
  GestureRecognizer createLink(String text, String? href, String title) {
    final link = TapGestureRecognizer()
      ..onTap = href == null ? null : () => widget.onLink(href);
    _links.add(link);
    return link;
  }

  @override
  TextSpan formatText(MarkdownStyleSheet styleSheet, String code) {
    final monospace = styleSheet.code!;
    final body = widget.style;
    // The preview's <pre> keeps the surrounding paragraph's line box.
    final lineHeight = math.max(monospace.fontSize! * monospace.height!,
        body.fontSize! * body.height!);
    return TextSpan(
      style: monospace.copyWith(
        backgroundColor: Colors.transparent,
        height: lineHeight / monospace.fontSize!,
      ),
      text: code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
    );
  }

  void _rebuild() {
    _disposeLinks();
    final colors = cloverPaletteOf(context);
    final style = widget.style;
    final tableText = style.copyWith(fontSize: 13, height: 1.7);
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: style,
      textScaler: MediaQuery.textScalerOf(context),
      blockSpacing: 0,
      h3: style.copyWith(
        fontSize: style.fontSize! * 1.17,
        fontWeight: FontWeight.w700,
      ),
      h4: style.copyWith(fontWeight: FontWeight.w700),
      a: TextStyle(color: colors.accent, decoration: TextDecoration.underline),
      listIndent: 22,
      listBulletPadding: EdgeInsets.zero,
      blockquote: style.copyWith(color: colors.muted),
      blockquotePadding: const EdgeInsetsDirectional.only(start: 10)
          .resolve(Directionality.of(context)),
      blockquoteDecoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: colors.accent, width: 3),
        ),
      ),
      code: TextStyle(
        fontFamily: 'monospace',
        color: colors.ink,
        backgroundColor: colors.paper,
        fontSize: 13,
        height: 1.6,
      ),
      codeblockDecoration: BoxDecoration(
        color: colors.paper,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(8),
      ),
      codeblockPadding: const EdgeInsets.all(9),
      tableHead: tableText.copyWith(fontWeight: FontWeight.w700),
      tableBody: tableText,
      tableBorder: TableBorder.all(color: colors.line),
    );
    _blocks = _buildMarkdown(_nodes, sheet, {
      _paragraphGap: _ReplyGapBuilder(8),
      _blockGap: _ReplyGapBuilder(10),
      _ReplyTableNode.name: _ReplyTableBuilder(
        (table) => _buildTable(table, sheet, headColor: colors.paper),
      ),
    });
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _blocks,
        ),
      );

  List<Widget> _buildMarkdown(
    List<md.Node> nodes,
    MarkdownStyleSheet sheet, [
    Map<String, MarkdownElementBuilder> builders = const {},
  ]) {
    final builder = MarkdownBuilder(
      delegate: this,
      selectable: false,
      styleSheet: sheet,
      imageDirectory: null,
      imageBuilder: (_, title, alt) => Text(
        alt ?? title ?? MobileCopy.originalImageUnavailable.of(context),
        style: TextStyle(color: cloverPaletteOf(context).muted),
      ),
      checkboxBuilder: null,
      bulletBuilder: null,
      builders: builders,
      paddingBuilders: const {},
      listItemCrossAxisAlignment: MarkdownListItemCrossAxisAlignment.start,
    );
    return builder.build(nodes);
  }

  Widget _buildTable(
    _ReplyTableNode table,
    MarkdownStyleSheet sheet, {
    required Color headColor,
  }) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    // TableBorder paints over the rows, so allow half the shared rule per edge.
    const padding = EdgeInsets.symmetric(horizontal: 7, vertical: 4.5);
    return _ReplyTableViewport(
      child: Table(
        defaultColumnWidth: _ReplyColumnWidth(
          sheet.textScaler!.scale(sheet.tableBody!.fontSize!) * 8 +
              padding.horizontal,
        ),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: sheet.tableBorder,
        children: [
          for (final (index, row) in table.rows.indexed)
            TableRow(
              decoration: index == 0 ? BoxDecoration(color: headColor) : null,
              children: [
                for (final cell in row.children!.whereType<md.Element>())
                  Padding(
                    padding: padding,
                    child: _buildMarkdown(
                          [md.Element('p', cell.children)],
                          sheet.copyWith(
                            p: cell.tag == 'th'
                                ? sheet.tableHead
                                : sheet.tableBody,
                            textAlign: switch (cell.attributes['align']) {
                              'center' => WrapAlignment.center,
                              'left' when !ltr => WrapAlignment.end,
                              'right' when ltr => WrapAlignment.end,
                              _ => WrapAlignment.start,
                            },
                          ),
                        ).firstOrNull ??
                        const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

const _paragraphGap = 'reply-paragraph-gap';
const _blockGap = 'reply-block-gap';

// Give prose and structural blocks their own margins. List items share the
// normal text rhythm, including items that contain another list.
List<md.Node> _replyNodes(List<md.Node> nodes, {bool spaceBlocks = true}) {
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    if (node is! md.Element) continue;
    if (spaceBlocks && i > 0 && _replyBlockTags.contains(node.tag)) {
      nodes.insert(
          i++, md.Element.empty(node.tag == 'p' ? _paragraphGap : _blockGap));
    }
    if (node.tag == 'table') {
      nodes[i] = _ReplyTableNode(node);
    } else if (node.children case final children?) {
      _replyNodes(children, spaceBlocks: node.tag == 'blockquote');
    }
  }
  return nodes;
}

const _replyBlockTags = {
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'ul',
  'ol',
  'blockquote',
  'pre',
  'table',
  'hr',
};

class _ReplyGapBuilder extends MarkdownElementBuilder {
  _ReplyGapBuilder(this.height);

  final double height;

  @override
  bool isBlockElement() => true;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) =>
      SizedBox(height: height);
}

// Leave the parsed inline cells available for MarkdownBuilder while routing
// the table block itself through the width-aware viewport.
class _ReplyTableNode extends md.Element {
  _ReplyTableNode(md.Element table)
      : rows = [
          for (final section in table.children!.whereType<md.Element>())
            ...section.children!.whereType<md.Element>(),
        ],
        super.empty(name);

  static const name = 'reply-table';
  final List<md.Element> rows;
}

class _ReplyTableBuilder extends MarkdownElementBuilder {
  _ReplyTableBuilder(this.buildTable);

  final Widget Function(_ReplyTableNode) buildTable;

  @override
  bool isBlockElement() => true;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) =>
      buildTable(element as _ReplyTableNode);
}

class _ReplyColumnWidth extends IntrinsicColumnWidth {
  const _ReplyColumnWidth(this.readableWidth);

  final double readableWidth;

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      math.min(maxIntrinsicWidth(cells, containerWidth), readableWidth);

  @override
  double flex(Iterable<RenderBox> cells) =>
      math.max(1, maxIntrinsicWidth(cells, double.infinity));
}

class _ReplyTableViewport extends StatefulWidget {
  const _ReplyTableViewport({required this.child});

  final Table child;

  @override
  State<_ReplyTableViewport> createState() => _ReplyTableViewportState();
}

class _ReplyTableViewportState extends State<_ReplyTableViewport> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, limits) => Scrollbar(
          controller: _scroll,
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: _FitReplyTable(
              viewportWidth: limits.maxWidth,
              child: widget.child,
            ),
          ),
        ),
      );
}

class _FitReplyTable extends SingleChildRenderObjectWidget {
  const _FitReplyTable({required this.viewportWidth, required super.child});

  final double viewportWidth;

  @override
  _RenderFitReplyTable createRenderObject(BuildContext context) =>
      _RenderFitReplyTable(viewportWidth);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFitReplyTable renderObject,
  ) =>
      renderObject.viewportWidth = viewportWidth;
}

class _RenderFitReplyTable extends RenderProxyBox {
  _RenderFitReplyTable(this._viewportWidth);

  double _viewportWidth;

  set viewportWidth(double value) {
    if (value == _viewportWidth) return;
    _viewportWidth = value;
    markNeedsLayout();
  }

  BoxConstraints _tableConstraints(BoxConstraints constraints) {
    // Let Table distribute the available width by content. If its column
    // minimums require more room, the enclosing viewport scrolls just the table.
    final minimum = child!.getMinIntrinsicWidth(double.infinity);
    return constraints.tighten(width: math.max(_viewportWidth, minimum));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child!.getDryLayout(_tableConstraints(constraints));

  @override
  void performLayout() {
    child!.layout(_tableConstraints(constraints), parentUsesSize: true);
    size = child!.size;
  }
}
