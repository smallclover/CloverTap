import 'package:flutter/material.dart';

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';

enum _ReaderMenuAction { follow, info }

class SessionReaderMenu extends StatefulWidget {
  const SessionReaderMenu({super.key, this.onFollow, this.onInfo});

  final VoidCallback? onFollow;
  final VoidCallback? onInfo;

  @override
  State<SessionReaderMenu> createState() => _SessionReaderMenuState();
}

class _SessionReaderMenuState extends State<SessionReaderMenu> {
  final _anchor = LayerLink();
  bool _open = false;

  Future<void> _showMenu() async {
    if (_open) return;
    final colors = cloverPaletteOf(context);
    final maxWidth =
        MediaQuery.sizeOf(context).width - 2 * cloverPageInset(context);
    final end =
        AlignmentDirectional.bottomEnd.resolve(Directionality.of(context));
    final label = MaterialLocalizations.of(context).modalBarrierDismissLabel;
    setState(() => _open = true);
    final action = await showGeneralDialog<_ReaderMenuAction>(
      context: context,
      useRootNavigator: false,
      requestFocus: false,
      barrierDismissible: true,
      barrierLabel: label,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (menuContext, _, __) => Align(
        alignment: Alignment.topLeft,
        child: CompositedTransformFollower(
          link: _anchor,
          showWhenUnlinked: false,
          targetAnchor: end,
          followerAnchor: Alignment(end.x, -1),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: 138, maxWidth: maxWidth),
            child: DecoratedBox(
              key: const ValueKey('session-reader-menu'),
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.all(Radius.circular(14)),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x24131516),
                    offset: Offset(0, 8),
                    blurRadius: 18,
                  ),
                ],
              ),
              child: Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.line),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: IntrinsicWidth(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _item(menuContext, MobileCopy.followingAndNotifications,
                            _ReaderMenuAction.follow, widget.onFollow != null),
                        _item(menuContext, MobileCopy.sessionInformation,
                            _ReaderMenuAction.info, widget.onInfo != null),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    switch (action) {
      case _ReaderMenuAction.follow:
        widget.onFollow?.call();
      case _ReaderMenuAction.info:
        widget.onInfo?.call();
      case null:
        break;
    }
  }

  Widget _item(BuildContext context, MobileCopy copy, _ReaderMenuAction action,
      bool enabled) {
    final colors = cloverPaletteOf(context);
    return TextButton(
      onPressed: enabled ? () => Navigator.pop(context, action) : null,
      style: TextButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: colors.accent,
        disabledForegroundColor: colors.muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
            ),
      ),
      child: Text(copy.of(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    return Center(
      child: CompositedTransformTarget(
        link: _anchor,
        child: SizedBox.square(
          dimension: 44,
          child: Semantics(
            expanded: _open,
            child: IconButton(
              tooltip: MobileCopy.sessionActions.of(context),
              icon: const Icon(Icons.more_horiz, size: 19),
              style: _open
                  ? IconButton.styleFrom(side: BorderSide(color: colors.accent))
                  : null,
              onPressed: _showMenu,
            ),
          ),
        ),
      ),
    );
  }
}
