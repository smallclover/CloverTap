part of '../main.dart';

enum _DevicePattern { orbit, arcs, grid, stars, terminal }

class _DevicePalette {
  const _DevicePalette(this.tint, this.end, this.engraving, this.pattern);

  final int tint, end, engraving;
  final _DevicePattern pattern;

  static const terminal = _DevicePalette(
    0xfff5f5f7,
    0xffe3e3e9,
    0xff9a97a5,
    _DevicePattern.terminal,
  );

  static _DevicePalette forModel(String? family, _ToolModelEffect effect) =>
      switch (effect) {
        _ToolModelEffect.sol => _gpt,
        _ToolModelEffect.astra => const _DevicePalette(
            0xfffaf6fc,
            0xffe7d9ed,
            0xff9772a4,
            _DevicePattern.stars,
          ),
        _ToolModelEffect.flash => _deepseek,
        _ToolModelEffect.vision => const _DevicePalette(
            0xfff3f2fc,
            0xffdbdef0,
            0xff7b7cac,
            _DevicePattern.grid,
          ),
        _ToolModelEffect.neutral => switch (family) {
            'gpt' => _gpt,
            'claude' => const _DevicePalette(
                0xfffdf5ed,
                0xffeed5c6,
                0xffa56e44,
                _DevicePattern.arcs,
              ),
            'glm' => const _DevicePalette(
                0xfff0f5f3,
                0xffd8e5e0,
                0xff6d9384,
                _DevicePattern.grid,
              ),
            'gemini' => const _DevicePalette(
                0xfff6f3fa,
                0xffe6dcee,
                0xff927ba8,
                _DevicePattern.stars,
              ),
            'deepseek' => _deepseek,
            'qwen' => const _DevicePalette(
                0xfff5f1fc,
                0xffe1d7f3,
                0xff8466ac,
                _DevicePattern.grid,
              ),
            'grok' => const _DevicePalette(
                0xfff2f4f7,
                0xffdce2eb,
                0xff768497,
                _DevicePattern.stars,
              ),
            'kimi' => const _DevicePalette(
                0xfff2f6fb,
                0xffd9e5f4,
                0xff6186a9,
                _DevicePattern.orbit,
              ),
            'minimax' => const _DevicePalette(
                0xfffbf2f8,
                0xffedd8e6,
                0xffa16b8f,
                _DevicePattern.stars,
              ),
            'mistral' => const _DevicePalette(
                0xfffdf5ec,
                0xffefddca,
                0xffa67c55,
                _DevicePattern.grid,
              ),
            'llama' => const _DevicePalette(
                0xffeef6f9,
                0xffd3e6ee,
                0xff6694a8,
                _DevicePattern.orbit,
              ),
            'hunyuan' => const _DevicePalette(
                0xffeff7f6,
                0xffd1e8e4,
                0xff65958f,
                _DevicePattern.arcs,
              ),
            'mimo' => const _DevicePalette(
                0xfffcf3f2,
                0xffefd9d8,
                0xffa97070,
                _DevicePattern.orbit,
              ),
            'seed' => const _DevicePalette(
                0xfff4f7f0,
                0xffe0e9d6,
                0xff829a6c,
                _DevicePattern.grid,
              ),
            'doubao' => const _DevicePalette(
                0xfff5f4fc,
                0xffe1e0f3,
                0xff8380a7,
                _DevicePattern.stars,
              ),
            _ => terminal,
          },
      };

  static const _gpt = _DevicePalette(
    0xfff9f7fc,
    0xffded4eb,
    0xff866ba8,
    _DevicePattern.orbit,
  );
  static const _deepseek = _DevicePalette(
    0xfff0f6fb,
    0xffcddfe9,
    0xff5486a4,
    _DevicePattern.arcs,
  );
}

Color _modelCardTint(BuildContext context, int swatch, {bool muted = false}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final strength = dark ? .20 : .42;
  return Color.lerp(
    _colors(context).surface,
    Color(swatch),
    muted ? strength * .45 : strength,
  )!;
}

class _ModelPrint extends StatelessWidget {
  const _ModelPrint(this.palette);

  final _DevicePalette palette;

  @override
  Widget build(BuildContext context) {
    final surface = _colors(context).surface;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.bottomRight,
          colors: [
            surface,
            _modelCardTint(context, palette.tint),
            _modelCardTint(context, palette.end),
          ],
          stops: const [0, .36, 1],
        ),
      ),
      child: CustomPaint(
        painter: _DeviceTexture(
          palette.pattern,
          _modelCardTint(context, palette.engraving),
        ),
      ),
    );
  }
}

class _DeviceTexture extends CustomPainter {
  const _DeviceTexture(this.pattern, this.shine);

  final _DevicePattern pattern;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = shine.withValues(alpha: .20)
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = shine.withValues(alpha: .05);
    canvas.save();
    canvas.clipRect(Offset(w * .39, 0) & Size(w * .61, h));
    canvas.drawPath(
      Path()
        ..moveTo(w * .52, 0)
        ..lineTo(w * .70, 0)
        ..lineTo(w * .62, h)
        ..lineTo(w * .44, h)
        ..close(),
      fill,
    );
    switch (pattern) {
      case _DevicePattern.orbit:
        for (final offset in [0.0, 8.0, 20.0, 42.0]) {
          canvas.drawCircle(
            Offset(w * .75, h * 1.09),
            h * .93 + offset,
            stroke,
          );
        }
        _stars(canvas, size, 38, 29);
      case _DevicePattern.arcs:
        for (var x = w * .42; x < w + h; x += 16) {
          canvas.drawLine(Offset(x, 0), Offset(x - h * .62, h), stroke);
        }
        for (var radius = h * .55; radius < w * .72; radius += 11) {
          canvas.drawCircle(Offset(w * 1.05, h * 1.36), radius, stroke);
        }
      case _DevicePattern.grid:
        for (var x = w * .39; x < w + h; x += 20) {
          canvas.drawLine(Offset(x, 0), Offset(x - h * .48, h), stroke);
        }
        for (var y = 12.0; y < h; y += 20) {
          canvas.drawLine(Offset(w * .39, y), Offset(w, y), stroke);
        }
        canvas.drawPath(
          Path()
            ..moveTo(w * .72, h * .72)
            ..lineTo(w * .80, h * .18)
            ..lineTo(w * .96, h * .18),
          stroke..strokeWidth = 2,
        );
      case _DevicePattern.stars:
        _stars(canvas, size, 25, 23);
        final x = w - 24;
        const y = 24.0;
        canvas.drawPath(
          Path()
            ..moveTo(x, y - 12)
            ..quadraticBezierTo(x + 2, y - 2, x + 12, y)
            ..quadraticBezierTo(x + 2, y + 2, x, y + 12)
            ..quadraticBezierTo(x - 2, y + 2, x - 12, y)
            ..quadraticBezierTo(x - 2, y - 2, x, y - 12),
          fill..color = shine.withValues(alpha: .24),
        );
      case _DevicePattern.terminal:
        for (var y = 8.0; y < h; y += 7) {
          canvas.drawLine(Offset(w * .43, y), Offset(w, y), fill);
        }
    }
    canvas.restore();
  }

  void _stars(Canvas canvas, Size size, double dx, double dy) {
    final dots = Paint()..color = shine.withValues(alpha: .28);
    for (var x = size.width * .49; x < size.width; x += dx) {
      for (var y = 11.0 + (x % 13); y < size.height; y += dy) {
        canvas.drawCircle(Offset(x, y), .85, dots);
      }
    }
  }

  @override
  bool shouldRepaint(_DeviceTexture oldDelegate) =>
      pattern != oldDelegate.pattern || shine != oldDelegate.shine;
}
