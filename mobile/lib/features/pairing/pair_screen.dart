import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../design/clover_design.dart';
import '../../devices.dart';
import '../../mobile_copy.dart';
import '../../monitor.dart';

Future<void> openPairing(
  BuildContext context,
  DeviceBook book,
  ValueChanged<String> openDevice, {
  MobileCopy backLabel = MobileCopy.myDevices,
}) async {
  final host = await Navigator.of(
    context,
  ).push<String>(MaterialPageRoute(
    builder: (_) => PairScreen(book: book, backLabel: backLabel),
  ));
  if (host != null && context.mounted) openDevice(host);
}

class PairScreen extends StatefulWidget {
  const PairScreen({
    super.key,
    required this.book,
    this.backLabel = MobileCopy.myDevices,
  });
  final DeviceBook book;
  final MobileCopy backLabel;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

enum _PairMethod { scan, paste }

class _PairScreenState extends State<PairScreen> {
  final _text = TextEditingController();
  _PairMethod _method = _PairMethod.scan;
  bool _cameraOpen = false;
  bool _busy = false;
  String? _lastScan;
  MobileCopy? _error;

  Future<void> _pair(String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final device = await widget.book.pair(code);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(device.hostId);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          PairingIdentityUnavailable() ||
          RemotePairingError(cause: PairingIdentityUnavailable()) =>
            MobileCopy.pairingKeyUnavailable,
          ApiError(status: 404 || 405) => MobileCopy.pairingEndpointUnavailable,
          MissingRemoteIdentity() => MobileCopy.pairingIdentityMissing,
          RemotePairingError(cause: ApiError(status: 403 || 410)) =>
            MobileCopy.generateNewPairingCode,
          RemotePairingError(cause: ApiError(status: 404 || 405)) =>
            MobileCopy.pairingEndpointUnavailable,
          RemotePairingError(cause: PinnedIdentityMismatch()) =>
            MobileCopy.pairingCertificateMismatch,
          RemotePairingError() => MobileCopy.pairingRetrySameCode,
          FormatException() || TypeError() => MobileCopy.pasteNewPairingCode,
          ApiError(status: 403) => MobileCopy.expiredPairingCode,
          PinnedIdentityMismatch() => MobileCopy.pairingCertificateMismatch,
          _ => MobileCopy.computerUnreachable,
        };
      });
    }
  }

  void _onScan(String code) {
    if (_busy || !_cameraOpen) return;
    setState(() {
      _cameraOpen = false;
      _lastScan = code;
    });
    unawaited(_pair(code));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final label = Theme.of(context).textTheme.labelLarge;
    final inset = MediaQuery.sizeOf(context).width <= 370 ? 14.0 : 20.0;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(inset, 12, inset, 20),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(
                  foregroundColor: colors.muted,
                  minimumSize: const Size(0, 48),
                  padding: EdgeInsets.zero,
                  textStyle: label?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    const Icon(Icons.chevron_left, size: 13),
                    Flexible(child: Text(widget.backLabel.of(context))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              MobileCopy.pairComputer.of(context),
              style: cloverHeading(32).copyWith(
                color: colors.ink,
                fontWeight: FontWeight.w700,
                letterSpacing: -1.6,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              MobileCopy.pairOnDesktopHelp.of(context),
              style: cloverCaption.copyWith(color: colors.muted),
            ),
            const SizedBox(height: 22),
            _PairMethods(
              selected: _method,
              onSelected: _busy
                  ? null
                  : (method) {
                      if (_method == method) return;
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _method = method;
                        _cameraOpen = false;
                        _error = null;
                      });
                    },
            ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_method == _PairMethod.scan)
                      ..._scanOptions(colors)
                    else ...[
                      Text(
                        MobileCopy.desktopPairingCode.of(context),
                        style: cloverBody.copyWith(color: colors.ink),
                      ),
                      const SizedBox(height: 7),
                      TextField(
                        controller: _text,
                        enabled: !_busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        minLines: 3,
                        maxLines: 5,
                        style: TextStyle(
                            color: colors.ink, fontSize: 16, height: 1.45),
                        decoration: InputDecoration(
                          hintText: MobileCopy.pairingCodeHint.of(context),
                          hintStyle: TextStyle(color: colors.muted),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          filled: true,
                          fillColor: colors.surface,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: colors.line),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ValueListenableBuilder(
                        valueListenable: _text,
                        builder: (context, value, _) => FilledButton(
                          onPressed: _busy || value.text.trim().isEmpty
                              ? null
                              : () {
                                  FocusScope.of(context).unfocus();
                                  unawaited(_pair(value.text));
                                },
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            disabledBackgroundColor: colors.paper,
                            disabledForegroundColor: colors.muted,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                            textStyle: label?.copyWith(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          child: Text(MobileCopy.connect.of(context)),
                        ),
                      ),
                    ],
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error.of(context),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 14),
                        child: LinearProgressIndicator(),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _scanOptions(CloverPalette colors) => [
        Material(
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          color: const Color(0xff1d1e20),
          child: SizedBox(
            height: 194,
            width: double.infinity,
            child: _cameraOpen
                ? _PairCamera(onScan: _onScan)
                : Ink(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, .5),
                        radius: 1.06066,
                        stops: [0, .55, 1],
                        transform: _ScannerGradientTransform(),
                        colors: [
                          Color(0xff404244),
                          Color(0xff252628),
                          Color(0xff1d1e20)
                        ],
                      ),
                    ),
                    child: Semantics(
                      label: MobileCopy.openPairingCamera.of(context),
                      button: true,
                      child: InkWell(
                        key: const ValueKey('pair-open-camera'),
                        onTap: _busy
                            ? null
                            : () => setState(() {
                                  _cameraOpen = true;
                                  _error = null;
                                }),
                        child: const _ScanReticle(showIcon: true),
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          (_cameraOpen || _busy
                  ? MobileCopy.aimAtPairingQr
                  : MobileCopy.tapToScanPairingQr)
              .of(context),
          style: TextStyle(color: colors.ink, fontSize: 13, height: 1.5),
        ),
        if (_lastScan case final scanned? when !_cameraOpen) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _busy ? null : () => _pair(scanned),
            child: Text(MobileCopy.tryAgain.of(context)),
          ),
        ],
      ];
}

class _PairMethods extends StatelessWidget {
  const _PairMethods({required this.selected, required this.onSelected});

  final _PairMethod selected;
  final ValueChanged<_PairMethod>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: MobileCopy.pairingMethod.of(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(colors.paper, colors.line, .55),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            spacing: 3,
            children: [
              for (final (method, label) in const [
                (_PairMethod.scan, MobileCopy.scanQrCode),
                (_PairMethod.paste, MobileCopy.pastePairingCode),
              ])
                Expanded(
                  child: Semantics(
                    selected: selected == method,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: selected == method
                            ? const [
                                BoxShadow(
                                    color: Color(0x1a0c2c1d),
                                    offset: Offset(0, 1),
                                    blurRadius: 4),
                              ]
                            : null,
                      ),
                      child: TextButton(
                        key: ValueKey('pair-method-${method.name}'),
                        onPressed: onSelected == null
                            ? null
                            : () => onSelected!(method),
                        style: TextButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22)),
                          foregroundColor:
                              selected == method ? colors.accent : colors.muted,
                          backgroundColor:
                              selected == method ? colors.surface : null,
                          disabledBackgroundColor:
                              selected == method ? colors.surface : null,
                          textStyle: labelStyle?.copyWith(
                            fontSize: 13,
                            fontWeight: selected == method
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                        child: Text(label.of(context),
                            textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(MobileCopy.scanPairingCode.of(context))),
        body: _PairCamera(onScan: (value) => Navigator.of(context).pop(value)),
      );
}

class _PairCamera extends StatefulWidget {
  const _PairCamera({required this.onScan});

  final ValueChanged<String> onScan;

  @override
  State<_PairCamera> createState() => _PairCameraState();
}

class _PairCameraState extends State<_PairCamera> {
  final controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _finished = false;

  @override
  void dispose() {
    unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
        controller: controller,
        overlayBuilder: (context, constraints) => const _ScanReticle(),
        errorBuilder: (context, error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
                error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? MobileCopy.cameraPermissionHelp.of(context)
                    : MobileCopy.cameraUnavailableHelp.of(context),
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center),
          ),
        ),
        onDetect: (capture) {
          if (_finished || !mounted) return;
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (value == null || value.isEmpty) continue;
            try {
              Pairing.parse(value, saved: false);
            } on MissingRemoteIdentity {
              // Let the pairing screen explain what is missing from this QR code.
            } catch (_) {
              continue;
            }
            _finished = true;
            widget.onScan(value);
            break;
          }
        },
      );
}

class _ScanReticle extends StatelessWidget {
  const _ScanReticle({this.showIcon = false});

  final bool showIcon;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Center(
          child: CustomPaint(
            painter: _ScanReticlePainter(showIcon: showIcon),
            size: const Size.square(100),
          ),
        ),
      );
}

class _ScannerGradientTransform extends GradientTransform {
  const _ScannerGradientTransform();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final center = const Alignment(0, .5).withinRect(bounds);
    final scaleX = bounds.width / (bounds.shortestSide * 1.5);
    final scaleY = bounds.height / bounds.shortestSide;
    return Matrix4.diagonal3Values(scaleX, scaleY, 1)
      ..setTranslationRaw(
          center.dx * (1 - scaleX), center.dy * (1 - scaleY), 0);
  }
}

class _ScanReticlePainter extends CustomPainter {
  const _ScanReticlePainter({required this.showIcon});
  final bool showIcon;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1), const Radius.circular(15)));
    final paint = Paint()
      ..color = const Color(0xffdddddd)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final metric in outline.computeMetrics()) {
      for (var offset = 0.0; offset < metric.length; offset += 10) {
        canvas.drawPath(metric.extractPath(offset, offset + 6), paint);
      }
    }
    if (showIcon) _drawQrMark(canvas, size.center(Offset.zero));
  }

  void _drawQrMark(Canvas canvas, Offset center) {
    const dimension = 45.0;
    canvas.save();
    canvas.translate(center.dx - dimension / 2, center.dy - dimension / 2);
    canvas.scale(dimension / 24);
    final pen = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final offset in const [Offset(3, 3), Offset(16, 3), Offset(3, 16)]) {
      final rect = offset & const Size.square(5);
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1)), pen);
    }
    final segments = Path()
      ..moveTo(21, 16)
      ..lineTo(18, 16)
      ..quadraticBezierTo(16, 16, 16, 18)
      ..lineTo(16, 21)
      ..moveTo(12, 7)
      ..lineTo(12, 10)
      ..quadraticBezierTo(12, 12, 10, 12)
      ..lineTo(7, 12)
      ..moveTo(16, 12)
      ..lineTo(17, 12)
      ..moveTo(12, 21)
      ..lineTo(12, 20);
    canvas.drawPath(segments, pen);
    pen.style = PaintingStyle.fill;
    for (final dot in const [
      Offset(21, 21),
      Offset(3, 12),
      Offset(12, 3),
      Offset(12, 16),
      Offset(21, 12)
    ]) {
      canvas.drawCircle(dot, .6, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScanReticlePainter oldDelegate) =>
      oldDelegate.showIcon != showIcon;
}
