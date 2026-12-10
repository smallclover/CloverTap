import 'package:flutter/material.dart';

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';
import '../../monitor.dart';

Color _followupErrorColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xffffaaa3)
        : const Color(0xffa12622);

extension FollowupPresentation on FollowupMessageState {
  bool get showsRunning => this == FollowupMessageState.accepted;

  bool get _showsFailure =>
      this == FollowupMessageState.rejected ||
      this == FollowupMessageState.answerMissing;

  MobileCopy get _badgeCopy => switch (this) {
        FollowupMessageState.sending ||
        FollowupMessageState.answering =>
          MobileCopy.followupTurnSending,
        FollowupMessageState.queued ||
        FollowupMessageState.checkingQueue =>
          MobileCopy.followupTurnQueued,
        FollowupMessageState.rejected ||
        FollowupMessageState.answerMissing =>
          MobileCopy.followupTurnFailed,
        FollowupMessageState.accepted => MobileCopy.running,
        _ => MobileCopy.followupTurnUnconfirmed,
      };

  MobileCopy get _receiptCopy => switch (this) {
        FollowupMessageState.sending ||
        FollowupMessageState.answering =>
          MobileCopy.sending,
        FollowupMessageState.checking => MobileCopy.checkingDelivery,
        FollowupMessageState.checkingQueue => MobileCopy.checkingQueueStatus,
        FollowupMessageState.queued => MobileCopy.queuedForExecution,
        FollowupMessageState.uncertain => MobileCopy.deliveryUnconfirmed,
        FollowupMessageState.rejected =>
          MobileCopy.computerDidNotReceiveTheTask,
        FollowupMessageState.answerMissing =>
          MobileCopy.receivedButNoReplyGenerated,
        FollowupMessageState.accepted => MobileCopy.receivedByComputer,
      };
}

class FollowupStatusTag extends StatelessWidget {
  const FollowupStatusTag({
    super.key,
    required this.state,
    this.offline = false,
  });

  final FollowupMessageState state;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final active = state.showsRunning && !offline;
    final failed = state._showsFailure && !offline;
    final ink = active
        ? colors.accent
        : failed
            ? _followupErrorColor(context)
            : colors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: active ? colors.tint : colors.paper,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (failed)
            ExcludeSemantics(
              child: Icon(Icons.error_outline_rounded, size: 12, color: ink),
            )
          else
            Container(
              key: active ? const ValueKey('running-status-indicator') : null,
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? ink : null,
                border: active ? null : Border.all(color: ink),
              ),
            ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              (offline ? MobileCopy.offlineCache : state._badgeCopy)
                  .of(context),
              style: TextStyle(
                color: ink,
                fontSize: 11,
                height: 1.45,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FollowupInlineAction extends StatelessWidget {
  const FollowupInlineAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.prefix,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? prefix;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final style = TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: colors.accent,
      disabledForegroundColor: colors.muted,
      textStyle: Theme.of(context)
          .textTheme
          .labelLarge
          ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
    );
    final text = Text(label, textAlign: TextAlign.end);
    final mark = prefix;
    return mark == null
        ? TextButton(onPressed: onPressed, style: style, child: text)
        : TextButton(
            onPressed: onPressed,
            style: style,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(child: Text(mark)),
                const SizedBox(width: 3),
                Flexible(child: text),
              ],
            ),
          );
  }
}

class FollowupReceipt extends StatelessWidget {
  const FollowupReceipt({
    super.key,
    required this.message,
    this.showCheck = false,
    this.onCheck,
    this.onStopWaiting,
    this.onRestore,
  });

  final FollowupTimelineMessage message;
  final bool showCheck;
  final VoidCallback? onCheck;
  final VoidCallback? onStopWaiting;
  final VoidCallback? onRestore;

  Future<void> _showDetail(BuildContext context, String title, String detail) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          scrollable: true,
          content: SelectableText(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(MaterialLocalizations.of(context).closeButtonLabel),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final state = message.state;
    final ink =
        state._showsFailure ? _followupErrorColor(context) : colors.muted;
    final icon = switch (state) {
      FollowupMessageState.accepted => Icons.check_rounded,
      FollowupMessageState.rejected ||
      FollowupMessageState.answerMissing =>
        Icons.error_outline_rounded,
      _ => Icons.schedule_rounded,
    };
    final label = state._receiptCopy.of(context);
    final detail = message.detail;
    final hasAction = showCheck || onStopWaiting != null || onRestore != null;
    final receipt = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 13, color: ink)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            style: TextStyle(color: ink, fontSize: 12, height: 1.5),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: isCloverMoe(context) ? 0 : 36,
        top: 2,
        // The action's full touch target supplies the receipt row's spacing.
        bottom: hasAction ? 4 : 10,
      ),
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 7,
        children: [
          Semantics(
            liveRegion: true,
            child: detail == null
                ? receipt
                : Semantics(
                    button: true,
                    child: InkWell(
                      key: ValueKey(('followup-details', message.id)),
                      onTap: () => _showDetail(context, label, detail),
                      child: receipt,
                    ),
                  ),
          ),
          if (showCheck)
            FollowupInlineAction(
              key: ValueKey(('followup-check', message.id)),
              label: MobileCopy.checkStatus.of(context),
              onPressed: onCheck,
            ),
          if (onStopWaiting != null)
            FollowupInlineAction(
              key: ValueKey(('followup-stop-waiting', message.id)),
              label: MobileCopy.stopWaitingMessage.of(context),
              onPressed: onStopWaiting,
            ),
          if (onRestore != null)
            FollowupInlineAction(
              key: ValueKey(('followup-restore', message.id)),
              label: MobileCopy.restoreDraft.of(context),
              onPressed: onRestore,
            ),
        ],
      ),
    );
  }
}
