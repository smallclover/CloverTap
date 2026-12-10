import 'package:flutter/material.dart';

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';

const readerAppearDuration = Duration(milliseconds: 140);

Widget readerPanelTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) =>
    MediaQuery.disableAnimationsOf(context)
        ? child
        : FadeTransition(
            opacity: animation
                .drive(CurveTween(curve: Curves.easeOut))
                .drive(Tween(begin: .45, end: 1.0)),
            child: child,
          );

class ReaderHeaderAppearance extends StatelessWidget {
  const ReaderHeaderAppearance({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: .45, end: 1),
          curve: Curves.easeOut,
          duration: readerAppearDuration,
          child: child,
          builder: (_, opacity, child) =>
              Opacity(opacity: opacity, child: child),
        );
}

class ReaderPanelHeader extends StatelessWidget {
  const ReaderPanelHeader({super.key, required this.title, this.back = false});

  final MobileCopy title;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final close = IconButton(
      key: ValueKey(back ? 'session-directory-back' : 'session-info-close'),
      tooltip: (back ? MobileCopy.returnToConversation : MobileCopy.close)
          .of(context),
      onPressed: () => Navigator.pop(context),
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: colors.ink,
      ),
      icon: Icon(back ? Icons.arrow_back : Icons.close, size: 20),
    );
    return Row(
      children: [
        if (back) ...[close, const SizedBox(width: 8)],
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title.of(context),
              style: TextStyle(
                color: colors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 20,
                height: 1.35,
              ),
            ),
          ),
        ),
        if (!back) ...[const SizedBox(width: 8), close],
      ],
    );
  }
}

class SessionInfoPanel extends StatelessWidget {
  const SessionInfoPanel({
    super.key,
    required this.title,
    required this.byline,
    required this.tool,
    required this.facts,
  });

  final String title, byline;
  final Widget tool;
  final List<(MobileCopy, String)> facts;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final inset = cloverPageInset(context);
    return SafeArea(
      bottom: false,
      minimum: const EdgeInsets.only(top: 12),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          key: const ValueKey('session-info-panel'),
          color: colors.paper,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              inset,
              12,
              inset,
              MediaQuery.paddingOf(context).bottom.clamp(16, double.infinity),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ReaderPanelHeader(title: MobileCopy.sessionInformation),
                const SizedBox(height: 6),
                Flexible(
                  child: SingleChildScrollView(
                    key: const ValueKey('session-info-body'),
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            tool,
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(
                                    title,
                                    style: TextStyle(
                                      color: colors.ink,
                                      fontSize: 17,
                                      height: 1.45,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    byline,
                                    style: TextStyle(
                                      color: colors.muted,
                                      fontSize: 13,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Table(
                              defaultVerticalAlignment:
                                  TableCellVerticalAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              columnWidths: const {
                                0: IntrinsicColumnWidth(),
                                1: FlexColumnWidth(),
                              },
                              border: TableBorder(
                                horizontalInside:
                                    BorderSide(color: colors.line),
                              ),
                              children: [
                                for (final (label, value) in facts)
                                  TableRow(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsetsDirectional
                                            .fromSTEB(0, 11, 16, 11),
                                        child: Text(
                                          label.of(context),
                                          style: cloverBody.copyWith(
                                            color: colors.muted,
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 11,
                                        ),
                                        child: Text(
                                          value,
                                          textAlign: TextAlign.end,
                                          style: cloverBody.copyWith(
                                            color: colors.ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
