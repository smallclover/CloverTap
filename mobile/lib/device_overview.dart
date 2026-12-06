part of 'main.dart';

bool _retainsOnlinePosition(Monitor device) =>
    device.confirming && device.lastConfirmedConnection == Connection.online;

class _DeviceOverview extends StatefulWidget {
  const _DeviceOverview({
    required this.book,
    required this.onlineExpanded,
    required this.offlineExpanded,
    required this.toggleOnline,
    required this.toggleOffline,
    required this.openDevice,
  });

  final DeviceBook book;
  final bool onlineExpanded, offlineExpanded;
  final VoidCallback toggleOnline, toggleOffline;
  final ValueChanged<String> openDevice;

  @override
  State<_DeviceOverview> createState() => _DeviceOverviewState();
}

class _DeviceOverviewState extends State<_DeviceOverview> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await Future.wait([
        for (final device in widget.book.devices)
          device.sync(immediate: true, includeDetail: false),
      ]);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _pair() => _pairScreen(context, widget.book, widget.openDevice);

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    if (book.loading) return const Center(child: CircularProgressIndicator());
    if (book.loadFailed) {
      return Center(
        child: OutlinedButton(
          onPressed: book.restore,
          child: Text(MobileCopy.reloadDevicesAndSettings.of(context)),
        ),
      );
    }
    final devices = book.devices;
    final available = <Monitor>[];
    final confirming = <Monitor>[];
    final offline = <Monitor>[];
    final needsPairing = <Monitor>[];
    final needsPermission = <Monitor>[];
    var onlineCount = 0;
    var pendingInPlace = 0;
    for (final device in devices) {
      if (device.online) {
        onlineCount++;
        available.add(device);
      } else if (_retainsOnlinePosition(device)) {
        pendingInPlace++;
        available.add(device);
      } else if (device.confirming) {
        confirming.add(device);
      } else if (device.invalid) {
        needsPairing.add(device);
      } else if (device.accessRevoked) {
        needsPermission.add(device);
      } else if (device.connection == Connection.offline) {
        offline.add(device);
      }
    }
    final inset = _previewInset(context);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const PageStorageKey('device-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(inset, _previewTop(context), inset, 18),
        children: [
          Row(
            children: [
              Expanded(
                child: _PreviewHeading(
                  MobileCopy.myDevices.of(context),
                  moe: book.theme == CloverTheme.moe,
                  size: 29,
                ),
              ),
              if (devices.isNotEmpty) ...[
                IconButton(
                  tooltip: MobileCopy.refreshDevices.of(context),
                  onPressed: _refreshing ? null : _refresh,
                  icon: _refreshing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 21),
                ),
                IconButton(
                  tooltip: MobileCopy.pairPhone.of(context),
                  onPressed: _pair,
                  icon: const Icon(Icons.add, size: 21),
                ),
              ],
            ],
          ),
          if (devices.isEmpty) ...[
            const SizedBox(height: 16),
            _meta(context, MobileCopy.noPairedComputersYet.of(context)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _pair,
                icon: const Icon(Icons.add, size: 17),
                label: Text(MobileCopy.pairPhone.of(context)),
              ),
            ),
          ] else ...[
            const SizedBox(height: 4),
            _DeviceGroupHeader(
              title: pendingInPlace == 0 ? MobileCopy.onlineDevices.of(context) : MobileCopy.onlineAndChecking.of(context),
              online: pendingInPlace == 0 || onlineCount > 0,
              expanded: widget.onlineExpanded,
              count: onlineCount,
              pendingCount: pendingInPlace,
              onTap: widget.toggleOnline,
            ),
            if (widget.onlineExpanded)
              ..._banners(context, available, MobileCopy.noDevicesOnline.of(context)),
            if (confirming.isNotEmpty) ...[
              const SizedBox(height: 12),
              _DeviceGroupHeader(title: MobileCopy.checking.of(context), count: confirming.length),
              ..._banners(context, confirming, ''),
            ],
            const SizedBox(height: 12),
            _DeviceGroupHeader(
              title: MobileCopy.offlineDevices.of(context),
              expanded: widget.offlineExpanded,
              count: offline.length,
              onTap: widget.toggleOffline,
            ),
            if (widget.offlineExpanded) ..._banners(context, offline, MobileCopy.noOfflineDevices.of(context)),
            if (needsPermission.isNotEmpty) ...[
              const SizedBox(height: 12),
              _DeviceGroupHeader(title: MobileCopy.noAccessOnThisConnection.of(context), count: needsPermission.length),
              ..._banners(context, needsPermission, ''),
            ],
            if (needsPairing.isNotEmpty) ...[
              const SizedBox(height: 12),
              _DeviceGroupHeader(title: MobileCopy.pairAgain.of(context), count: needsPairing.length),
              ..._banners(context, needsPairing, ''),
            ],
          ],
        ],
      ),
    );
  }

  List<Widget> _banners(
          BuildContext context, List<Monitor> devices, String empty) =>
      devices.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: _meta(context, empty),
              ),
            ]
          : [
              for (final (index, device) in devices.indexed) ...[
                if (index > 0) const SizedBox(height: 9),
                _DeviceBanner(
                  key: ValueKey('device-banner-${device.hostId}'),
                  device: device,
                  moe: widget.book.theme == CloverTheme.moe,
                  session:
                      !device.canViewShared || widget.book.theme == CloverTheme.minimal
                          ? null
                          : widget.book.recentFor(device).firstOrNull,
                  onTap: () => widget.openDevice(device.hostId),
                ),
              ],
            ];
}

class _DeviceGroupHeader extends StatelessWidget {
  const _DeviceGroupHeader({
    required this.title,
    required this.count,
    this.online = false,
    this.expanded,
    this.pendingCount = 0,
    this.onTap,
  });

  final String title;
  final bool online;
  final bool? expanded;
  final int count, pendingCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final moe = colors == _moeColors;
    final onlineColor = moe ? _moeLive.ink : colors.accent;
    final onlineFill = moe ? _moeLive.fill : colors.tint;
    return Semantics(
      label: pendingCount == 0
          ? MobileCopy.deviceGroupCount.of(context, [title, count])
          : MobileCopy.onlineCheckingCount.of(context, [count, pendingCount]),
      expanded: expanded,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              const SizedBox(width: 4),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: online ? onlineColor : null,
                  border:
                      Border.all(color: online ? onlineColor : colors.muted),
                  boxShadow: online
                      ? [BoxShadow(color: onlineFill, spreadRadius: 3)]
                      : null,
                ),
              ),
              const SizedBox(width: 9),
              Text(
                title,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Text(
                pendingCount == 0 ? '$count' : MobileCopy.onlineCheckingShort.of(context, [count, pendingCount]),
                style: TextStyle(
                    color: colors.muted, fontSize: 11, fontFamily: 'monospace'),
              ),
              const SizedBox(width: 10),
              const Expanded(child: Divider(height: 1)),
              if (expanded != null) ...[
                const SizedBox(width: 5),
                Icon(expanded! ? Icons.expand_less : Icons.expand_more,
                    size: 20, color: colors.muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum _DevicePattern { orbit, arcs, grid, stars, terminal }

class _DevicePalette {
  const _DevicePalette(this.tint, this.end, this.engraving, this.pattern);

  final int tint, end, engraving;
  final _DevicePattern pattern;

  static const terminal = _DevicePalette(
    0xfff5f5f7, 0xffe3e3e9, 0xff9a97a5, _DevicePattern.terminal,
  );

  static _DevicePalette forModel(String? family, _ToolModelEffect effect) =>
      switch (effect) {
        _ToolModelEffect.sol => _gpt,
        _ToolModelEffect.astra => const _DevicePalette(
            0xfffaf6fc, 0xffe7d9ed, 0xff9772a4, _DevicePattern.stars),
        _ToolModelEffect.flash => _deepseek,
        _ToolModelEffect.vision => const _DevicePalette(
            0xfff3f2fc, 0xffdbdef0, 0xff7b7cac, _DevicePattern.grid),
        _ToolModelEffect.neutral => switch (family) {
            'gpt' => _gpt,
            'claude' => const _DevicePalette(
                0xfffdf5ed, 0xffeed5c6, 0xffa56e44, _DevicePattern.arcs),
            'glm' => const _DevicePalette(
                0xfff0f5f3, 0xffd8e5e0, 0xff6d9384, _DevicePattern.grid),
            'gemini' => const _DevicePalette(
                0xfff6f3fa, 0xffe6dcee, 0xff927ba8, _DevicePattern.stars),
            'deepseek' => _deepseek,
            'qwen' => const _DevicePalette(
                0xfff5f1fc, 0xffe1d7f3, 0xff8466ac, _DevicePattern.grid),
            'grok' => const _DevicePalette(
                0xfff2f4f7, 0xffdce2eb, 0xff768497, _DevicePattern.stars),
            'kimi' => const _DevicePalette(
                0xfff2f6fb, 0xffd9e5f4, 0xff6186a9, _DevicePattern.orbit),
            'minimax' => const _DevicePalette(
                0xfffbf2f8, 0xffedd8e6, 0xffa16b8f, _DevicePattern.stars),
            'mistral' => const _DevicePalette(
                0xfffdf5ec, 0xffefddca, 0xffa67c55, _DevicePattern.grid),
            'llama' => const _DevicePalette(
                0xffeef6f9, 0xffd3e6ee, 0xff6694a8, _DevicePattern.orbit),
            'hunyuan' => const _DevicePalette(
                0xffeff7f6, 0xffd1e8e4, 0xff65958f, _DevicePattern.arcs),
            'mimo' => const _DevicePalette(
                0xfffcf3f2, 0xffefd9d8, 0xffa97070, _DevicePattern.orbit),
            'seed' => const _DevicePalette(
                0xfff4f7f0, 0xffe0e9d6, 0xff829a6c, _DevicePattern.grid),
            'doubao' => const _DevicePalette(
                0xfff5f4fc, 0xffe1e0f3, 0xff8380a7, _DevicePattern.stars),
            _ => terminal,
          },
      };

  static const _gpt = _DevicePalette(
    0xfff9f7fc, 0xffded4eb, 0xff866ba8, _DevicePattern.orbit,
  );
  static const _deepseek = _DevicePalette(
    0xfff0f6fb, 0xffcddfe9, 0xff5486a4, _DevicePattern.arcs,
  );
}

class _ModelPrint extends StatelessWidget {
  const _ModelPrint(this.palette, {this.muted = false, this.texture = true});

  final _DevicePalette palette;
  final bool muted, texture;

  @override
  Widget build(BuildContext context) {
    Color toned(int value) {
      final color = Color(value);
      return muted ? Color.lerp(color, _colors(context).line, .68)! : color;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, toned(palette.tint), toned(palette.end)],
          stops: const [0, .36, 1],
        ),
      ),
      child: texture
          ? CustomPaint(
              painter: _DeviceTexture(palette.pattern, toned(palette.engraving)))
          : null,
    );
  }
}

const _artTextFade = LinearGradient(
  colors: [Colors.white, Color(0xc4ffffff), Color(0x00ffffff)],
  stops: [0, .43, .68],
);

class _DeviceArtwork {
  const _DeviceArtwork(this.name,
      {this.family,
      this.portrait,
      this.reportedName,
      this.effect = _ToolModelEffect.neutral});

  final String name;
  final String? family, portrait, reportedName;
  final _ToolModelEffect effect;

  factory _DeviceArtwork.forSession(Monitor device, Session? session,
      {AgentTool? fallbackTool}) {
    final model = session?.reportedModel;
    if (model != null) {
      final family = _toolModelVisualFamily(model);
      final name = model.id?.split('/').last;
      return _DeviceArtwork(
        name == null || name.isEmpty ? model.label : name,
        family: family,
        portrait: family,
        reportedName: model.label,
        effect: _ToolModelEffect.of(model),
      );
    }
    final tool = session == null ? fallbackTool : device.sessionTool(session);
    if (tool == null) return _DeviceArtwork(MobileCopy.standInTerminal.current);
    final family = _toolModelVisualFamily(tool.defaultModel) ??
        cloverToolModelFamily(tool.id);
    return _DeviceArtwork(
      MobileCopy.toolDefault.format([tool.name]),
      family: family,
      portrait: family ?? (isOpenCodeTool(tool.id) ? tool.id : null),
    );
  }
}

class _DeviceBanner extends StatelessWidget {
  const _DeviceBanner({
    super.key,
    required this.device,
    required this.moe,
    required this.session,
    required this.onTap,
  });

  final Monitor device;
  final bool moe;
  final Session? session;
  final VoidCallback onTap;

  String get _connection {
    if (device.online) {
      return ['Windows', device.channelLabel, ...[if (device.permissionLabel case final permission?) permission]].join(' · ');
    }
    if (device.confirming) {
      final lastSync = device.lastSync;
      return lastSync == null
          ? MobileCopy.checkingConnection.current
          : MobileCopy.checkingLastOnline.format([_clock(lastSync, includeDate: true)]);
    }
    if (device.connection == Connection.offline && device.lastSync != null) {
      return MobileCopy.lastOnline.format([_clock(device.lastSync, includeDate: true)]);
    }
    return 'Windows · ${_deviceStatus(device)}';
  }

  static const _offlineFilter = ColorFilter.matrix([
    .4882,
    .4648,
    .0469,
    0,
    0,
    .1382,
    .8148,
    .0469,
    0,
    0,
    .1382,
    .4648,
    .3969,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final artwork = moe ? _DeviceArtwork.forSession(device, session) : null;
    final palette = artwork == null
        ? _DevicePalette.terminal
        : _DevicePalette.forModel(artwork.family, artwork.effect);
    final bannerLabel =
        artwork?.reportedName ?? artwork?.name ?? _deviceStatus(device);
    final online = device.online;
    final keepPosition = online || _retainsOnlinePosition(device);
    final connection = _connection;
    final stateColor = online && moe ? _moeLive.ink : colors.muted;

    return Material(
      color: colors.surface,
      elevation: moe ? 1 : 0,
      shadowColor: const Color(0x25211b36),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        label: '${device.deviceName}，$connection，$bannerLabel',
        button: true,
        onTap: onTap,
        excludeSemantics: true,
        child: Tooltip(
          message: '${device.deviceName}\n$connection\n$bannerLabel',
          excludeFromSemantics: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: keepPosition ? 106 : 90),
            child: Stack(
              alignment: Alignment.centerLeft,
              fit: StackFit.passthrough,
              children: [
                if (artwork != null) ...[
                  Positioned.fill(child: _ModelPrint(palette, muted: !keepPosition)),
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size =
                            math.min(constraints.maxWidth * .63, 256.0);
                        final portrait = CloverToolBackdrop(
                          toolId: artwork.portrait ?? '',
                          alignment: Alignment.topRight,
                          fallbackToTerminal: true,
                          deviceBanner: true,
                        );
                        return Stack(
                          children: [
                            Positioned(
                              right: constraints.maxWidth * .035,
                              top: switch (artwork.family) {
                                'claude' => 0,
                                'gemini' => -27,
                                _ => -5,
                              },
                              width: size,
                              height:
                                  math.max(constraints.maxHeight * 1.38, 130),
                              child: keepPosition
                                  ? portrait
                                  : ColorFiltered(
                                      colorFilter: _offlineFilter,
                                      child: portrait),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: _artTextFade),
                    ),
                  ),
                ] else
                  Positioned.fill(
                    right: 40,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Icon(
                        Icons.desktop_windows_outlined,
                        size: 30,
                        color: online ? colors.ink : colors.muted,
                      ),
                    ),
                  ),
                FractionallySizedBox(
                  widthFactor: .60,
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(15, 10, 0, 10),
                    child: DefaultTextStyle(
                      style: TextStyle(color: colors.ink, height: 1.2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                  width: 15,
                                  height: 2,
                                  color: stateColor),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  artwork?.name ?? _deviceStatus(device),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 1.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            device.deviceName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: keepPosition ? 23 : 21,
                              letterSpacing: -.4,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            connection,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11,
                                height: 1.3,
                                color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 8,
                  right: 8,
                  child: moe
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                              color: colors.surface.withValues(alpha: .90),
                              shape: BoxShape.circle),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(Icons.chevron_right,
                                color: colors.muted, size: 15),
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(Icons.chevron_right,
                              color: colors.muted, size: 15),
                        ),
                ),
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(onTap: onTap),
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
              Offset(w * .75, h * 1.09), h * .93 + offset, stroke);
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
