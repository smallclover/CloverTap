import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';

class DeviceStatusMetric extends StatelessWidget {
  const DeviceStatusMetric({
    super.key,
    required this.online,
    required this.count,
    this.checking = 0,
    required this.selected,
    required this.onTap,
  });

  final bool online;
  final int count;
  final int checking;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final status = online ? 'online' : 'offline';
    final unit = MobileCopy.deviceMetricUnit.of(context);
    final label = (online ? MobileCopy.online : MobileCopy.offline).of(context);
    final semanticLabel =
        (online ? MobileCopy.onlineDevices : MobileCopy.offlineDevices)
            .of(context);
    final outer = Radius.circular(26);
    final inner = Radius.circular(8);
    return Semantics(
      button: true,
      selected: selected,
      label: checking == 0
          ? MobileCopy.deviceGroupCount.of(context, [semanticLabel, count])
          : MobileCopy.onlineCheckingCount.of(context, [count, checking]),
      onTap: onTap,
      excludeSemantics: true,
      child: TextButton(
        key: ValueKey('device-filter-$status'),
        onPressed: onTap,
        clipBehavior: Clip.antiAlias,
        style: TextButton.styleFrom(
          backgroundColor: online ? colors.metric : colors.group,
          foregroundColor: colors.ink,
          minimumSize: const Size.fromHeight(107),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: online
                ? BorderRadius.only(
                    topLeft: outer,
                    bottomLeft: outer,
                    topRight: inner,
                    bottomRight: inner)
                : BorderRadius.only(
                    topLeft: inner,
                    bottomLeft: inner,
                    topRight: outer,
                    bottomRight: outer),
          ),
          splashFactory: NoSplash.splashFactory,
        ).copyWith(
          side: WidgetStateProperty.resolveWith((states) {
            if (selected || states.contains(WidgetState.focused)) {
              return BorderSide(
                  color: selected || online ? colors.ink : colors.accent,
                  width: 2);
            }
            return BorderSide.none;
          }),
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return Colors.black.withValues(alpha: .04);
            }
            if (states.contains(WidgetState.focused) ||
                states.contains(WidgetState.hovered)) {
              return colors.ink.withValues(alpha: .06);
            }
            return null;
          }),
        ),
        child: Stack(
          children: [
            if (online)
              Positioned.fill(
                child: CustomPaint(painter: _DeviceMetricRings(colors.marker)),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 107),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 16),
                      child: Row(
                        children: [
                          if (online)
                            Icon(Icons.sensors, size: 15, color: colors.accent)
                          else
                            CustomPaint(
                                size: const Size.square(15),
                                painter: _OfflineMetricIcon(colors.ink)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(label,
                                style: TextStyle(
                                  color: online ? colors.accent : colors.ink,
                                  fontSize: 13,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                )),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      textBaseline: TextBaseline.alphabetic,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      children: [
                        Flexible(
                          child: Text(
                            checking > 0 && count == 0 ? '—' : '$count',
                            key: ValueKey('device-count-$status'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.ink,
                              fontSize: 44,
                              height: .95,
                              letterSpacing: -2.8,
                              fontWeight: FontWeight.w500,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                        if (unit.isNotEmpty &&
                            (checking == 0 || count > 0)) ...[
                          const SizedBox(width: 5),
                          Text(unit,
                              style: TextStyle(
                                  color: colors.ink, fontSize: 12, height: 1)),
                        ],
                        if (checking > 0) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                                '${MobileCopy.checking.of(context)} $checking',
                                style: TextStyle(
                                    fontSize: 12, color: colors.muted)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (selected)
              PositionedDirectional(
                top: 13,
                end: 14,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  curve: Curves.easeOut,
                  builder: (context, value, child) => Opacity(
                    opacity: .25 + .75 * value,
                    child:
                        Transform.scale(scale: .86 + .14 * value, child: child),
                  ),
                  child: DecoratedBox(
                    key: ValueKey('device-filter-check-$status'),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: colors.ink),
                    child: SizedBox.square(
                      dimension: 19,
                      child: Icon(Icons.check, color: colors.paper, size: 13),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DeviceMetricRings extends CustomPainter {
  const _DeviceMetricRings(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width - 41.5, size.height - 8.5);
    final paint = Paint()..style = PaintingStyle.stroke;
    for (final (radius, width, alpha) in const [
      (66.0, 1.0, .32),
      (71.0, 9.0, .188),
      (80.0, 9.0, .107),
      (89.0, 9.0, .04),
    ]) {
      paint
        ..strokeWidth = width
        ..color = color.withValues(alpha: alpha);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_DeviceMetricRings oldDelegate) =>
      color != oldDelegate.color;
}

class _OfflineMetricIcon extends CustomPainter {
  const _OfflineMetricIcon(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Rect.fromLTWH(1.5, 1.5, 12, 12);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.2;
    for (var index = 0; index < 8; index++) {
      canvas.drawArc(ring, index * math.pi / 4, .43, false, paint);
    }
  }

  @override
  bool shouldRepaint(_OfflineMetricIcon oldDelegate) =>
      color != oldDelegate.color;
}
