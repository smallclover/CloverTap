part of 'model_art.dart';

// Eye maps for the existing device banner art.
const _atlasFeatured = {
  'gpt': _AtlasFeatured(
    closeSize: Size(1860, 1470),
    closeEyes: Rect.fromLTWH(.353571, .414689, .314286, .253107),
  ),
  'claude': _AtlasFeatured(
    closeSize: Size(1940, 1760),
    closeEyes: Rect.fromLTWH(.362500, .225918, .262500, .157041),
  ),
  'qwen': _AtlasFeatured(
    closeSize: Size(1880, 1553),
    closeEyes: Rect.fromLTWH(.415000, .438761, .280000, .193660),
  ),
};

class _AtlasFeatured {
  const _AtlasFeatured({
    required this.closeSize,
    required this.closeEyes,
  });

  final Size closeSize;
  final Rect closeEyes;
}

class _GalleryHero extends StatelessWidget {
  const _GalleryHero({
    super.key,
    required this.work,
    required this.name,
    required this.full,
    required this.tall,
    required this.answer,
  });

  final _ModelWork? work;
  final String name;
  final bool full;
  final bool tall;
  final Animation<double> answer;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final pose = Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        for (final fullBody in [false, true])
          ExcludeSemantics(
            excluding: fullBody != full,
            child: reduceMotion
                ? fullBody == full
                    ? _view(context, fullBody)
                    : const SizedBox.shrink()
                : AnimatedOpacity(
                    opacity: fullBody == full ? 1 : 0,
                    duration: const Duration(milliseconds: 260),
                    curve: _atlasLensEase,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(
                          end: fullBody == full
                              ? 1
                              : fullBody
                                  ? .96
                                  : 1.025),
                      duration: const Duration(milliseconds: 300),
                      curve: _atlasLensEase,
                      child: _view(context, fullBody),
                      builder: (context, scale, child) => Transform.scale(
                        scale: scale,
                        alignment: fullBody
                            ? const Alignment(0, .0568)
                            : Alignment.center,
                        child: child,
                      ),
                    ),
                  ),
          ),
      ],
    );
    if (reduceMotion) return pose;
    return AnimatedBuilder(
      animation: answer,
      child: pose,
      builder: (context, child) => Transform(
        key: const ValueKey('gallery-answer-pose'),
        alignment: const Alignment(.04, .72),
        transform: _atlasAnswerTransform(answer.value),
        transformHitTests: false,
        child: child,
      ),
    );
  }

  Widget _view(BuildContext context, bool fullBody) {
    final id = work?.id ?? 'terminal';
    final art = _artFor(id);
    final selected = fullBody == full;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final useFullAsset = fullBody || tall;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          _CharacterPlane(
            id: id,
            art: art,
            full: useFullAsset,
            frame: art.galleryFrame(constraints.biggest,
                full: fullBody, tall: tall),
            eyes: reduceMotion ? null : art.eyesFor(id, full: useFullAsset),
            half: answer.drive(_atlasHalfBlink),
            shut: answer.drive(_atlasShutBlink),
            halfKey: ValueKey(
                selected ? 'gallery-eye-half' : 'gallery-inactive-eye-half'),
            shutKey: ValueKey(
                selected ? 'gallery-eye-shut' : 'gallery-inactive-eye-shut'),
            artKey: ValueKey(selected
                ? 'gallery-hero-artwork-${work?.id ?? 'unknown'}'
                : 'gallery-inactive-artwork-${work?.id ?? 'unknown'}'),
            label: MobileCopy.portraitLabel.of(context, [name]),
          ),
        ],
      ),
    );
  }
}

const _atlasLensEase = Cubic(.25, .1, .25, 1);
const _atlasAnswerEase = Cubic(.38, 0, .32, 1);

Matrix4 _atlasAnswerTransform(double progress) {
  final (start, end, fromY, toY, fromAngle, toAngle, fromScale, toScale) =
      switch (progress) {
    < .36 => (0.0, .36, 0.0, 3.0, 0.0, -.85, 1.0, 1.011),
    < .72 => (.36, .72, 3.0, -1.0, -.85, .16, 1.011, 1.003),
    _ => (.72, 1.0, -1.0, 0.0, .16, 0.0, 1.003, 1.0),
  };
  final t = _atlasAnswerEase.transform((progress - start) / (end - start));
  final y = ui.lerpDouble(fromY, toY, t)!;
  final angle = ui.lerpDouble(fromAngle, toAngle, t)! * math.pi / 180;
  final scale = ui.lerpDouble(fromScale, toScale, t)!;
  return Matrix4.identity()
    ..translateByDouble(0, y, 0, 1)
    ..rotateZ(angle)
    ..scaleByDouble(scale, scale, 1, 1);
}

final _atlasHalfBlink =
    _atlasBlink(fadeIn: 25, open: 31, close: 48, fadeOut: 54);
final _atlasShutBlink =
    _atlasBlink(fadeIn: 30, open: 35, close: 42, fadeOut: 49);

TweenSequence<double> _atlasBlink({
  required double fadeIn,
  required double open,
  required double close,
  required double fadeOut,
}) =>
    TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(0.0), weight: fadeIn),
      TweenSequenceItem(
          tween: Tween(begin: 0.0, end: 1.0), weight: open - fadeIn),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: close - open),
      TweenSequenceItem(
          tween: Tween(begin: 1.0, end: 0.0), weight: fadeOut - close),
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 100 - fadeOut),
    ]);

class _AtlasBackdrop extends CustomPainter {
  const _AtlasBackdrop({required this.full, required this.glow});

  final bool full;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.save();
    // The farthest corner is at the top-left of the ellipse's 70%/53% center.
    canvas.translate(size.width * .70, size.height * .53);
    canvas.scale(size.width * .70 * math.sqrt2, size.height * .53 * math.sqrt2);
    const stage = Rect.fromLTWH(0, 0, 1, 1);
    canvas.drawRect(
      const Rect.fromLTRB(-1, -1, 1, 1),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          .65,
          [glow, glow.withValues(alpha: 0)],
        ),
    );
    canvas.restore();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x6bd4b9aa);
    final orbit = size.width * .49;
    final center = Offset(size.width * .65, orbit + size.height * .02);
    canvas.drawCircle(center, orbit, line);
    line.color = const Color(0x36e1c8a7);
    final inner = size.width * .465;
    final innerOrbit = Rect.fromCircle(
      center: Offset(center.dx, inner + size.height * .045),
      radius: inner,
    );
    final dashes = math.max(1, (2 * math.pi * inner / 6).round());
    final dashAngle = 2 * math.pi / dashes;
    for (var index = 0; index < dashes; index++) {
      canvas.drawArc(
        innerOrbit,
        index * dashAngle,
        dashAngle / 2,
        false,
        line,
      );
    }
    final star = Paint();
    for (final (first, tile, color) in const [
      (Offset(17.86, 14.79), Size(94, 87), Color(0xb3faeac4)),
      (Offset(45.99, 68.32), Size(73, 112), Color(0xb3e1ceef)),
    ]) {
      star.color = color;
      for (var y = first.dy; y < size.height; y += tile.height) {
        for (var x = first.dx; x < size.width; x += tile.width) {
          canvas.drawCircle(Offset(x, y), 1, star);
        }
      }
    }
    for (final (point, radius) in [
      (Offset(size.width * .19 + 3.5, size.height * .12 + 3.5), 4.95),
      (Offset(size.width * .88 - 2.5, size.height * .27 + 2.5), 3.54),
      (Offset(size.width * .11 + 2, size.height * .78 - 2), 2.83),
    ]) {
      star.color = _atlasGold.withValues(alpha: .9);
      final diamond = Path()
        ..moveTo(point.dx, point.dy - radius)
        ..lineTo(point.dx + radius, point.dy)
        ..lineTo(point.dx, point.dy + radius)
        ..lineTo(point.dx - radius, point.dy)
        ..close();
      canvas.drawPath(diamond, star);
    }
    if (full) {
      final floor = Rect.fromCenter(
        center: Offset(size.width * .58, size.height * .935),
        width: size.width * .72,
        height: size.height * .07,
      );
      canvas.save();
      canvas.translate(floor.left, floor.top);
      canvas.scale(floor.width, floor.height);
      canvas.drawOval(
        stage,
        Paint()
          ..shader = const RadialGradient(
            radius: .34,
            colors: [Color(0x44ba88bb), Color(0x00ba88bb)],
          ).createShader(stage),
      );
      canvas.restore();
      line.color = const Color(0x78d7bea2);
      canvas.drawOval(floor, line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AtlasBackdrop oldDelegate) =>
      oldDelegate.full != full || oldDelegate.glow != glow;
}
