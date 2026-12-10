import 'package:flutter/material.dart';

import 'clover_design.dart';

/// A bordered surface using the current Clover appearance.
class CloverPanel extends StatelessWidget {
  const CloverPanel({
    super.key,
    required this.child,
    this.background,
    this.padding = const EdgeInsets.all(CloverSpacing.panel),
  });

  final Widget child;
  final Gradient? background;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        gradient: background,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}
