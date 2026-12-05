import 'package:flutter/material.dart';

/// The default avatar for the person using CloverTap.
class CloverUserAvatar extends StatelessWidget {
  const CloverUserAvatar({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final chinese = Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
    return Semantics(
      image: true,
      label: chinese ? '你' : 'You',
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _UserAvatarPainter(dark: dark)),
      ),
    );
  }
}

class _UserAvatarPainter extends CustomPainter {
  const _UserAvatarPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);

    final paint = Paint()
      ..color = dark ? const Color(0xFFE6B997) : const Color(0xFFF5D5B9);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 28, 28),
        const Radius.circular(8),
      ),
      paint,
    );

    paint.color = const Color(0xFF623A2A);
    canvas.drawCircle(const Offset(14, 9.3), 4.15, paint);
    final shoulders = Path()
      ..moveTo(7.1, 22.5)
      ..quadraticBezierTo(6.2, 22.5, 6.2, 21.6)
      ..cubicTo(6.2, 17.5, 9.5, 14.7, 14, 14.7)
      ..cubicTo(18.5, 14.7, 21.8, 17.5, 21.8, 21.6)
      ..quadraticBezierTo(21.8, 22.5, 20.9, 22.5)
      ..close();
    canvas.drawPath(shoulders, paint);

    paint.color = const Color(0xFFAAD18D);
    final leaf = Path()
      ..moveTo(14.6, 20.9)
      ..cubicTo(14.8, 18.5, 16.5, 17.1, 19.1, 17.3)
      ..cubicTo(18.8, 19.6, 17.2, 21.1, 14.6, 20.9)
      ..close();
    canvas.drawPath(leaf, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _UserAvatarPainter oldDelegate) =>
      dark != oldDelegate.dark;
}
