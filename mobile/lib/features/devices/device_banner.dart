part of '../../main.dart';

class _DeviceBanner extends StatelessWidget {
  const _DeviceBanner({
    super.key,
    required this.device,
    required this.moe,
    required this.first,
    required this.last,
    required this.portraitDelay,
    required this.report,
    required this.onTap,
    required this.onManage,
  });

  final Monitor device;
  final bool moe;
  final bool first, last;
  final Duration portraitDelay;
  final ToolCardModel? report;
  final VoidCallback? onTap;
  final VoidCallback onManage;

  String? _connection(BuildContext context) {
    if (device.online) return null;
    if (device.confirming) {
      final lastSync = device.lastOnline;
      return lastSync == null
          ? MobileCopy.checkingConnection.of(context)
          : MobileCopy.checkingLastOnline.of(context, [
              _clock(lastSync, includeDate: true),
            ]);
    }
    if (device.connection == Connection.offline && device.lastOnline != null) {
      return MobileCopy.lastOnline.of(context, [
        _clock(device.lastOnline, includeDate: true),
      ]);
    }
    return 'Windows · ${_deviceStatus(device, context)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final model = _modelFromCard(report);
    final toolId = device.bannerTool;
    final family = _toolModelVisualFamily(model, toolId: toolId);
    final awaitingModel = report == null && device.bannerEvidencePending;
    final modelName = model.reported
        ? _modelEvidenceName(context, model, toolId: toolId)
        : (awaitingModel
                ? MobileCopy.statusUnconfirmed
                : MobileCopy.modelNotReported)
            .of(context);
    final source = _cardModelSource(
      context,
      report,
      cached: !device.cardModelCurrent(report),
    );
    final online = device.online;
    final available = device.canOpenTools;
    final offline = device.connection == Connection.offline;
    final status =
        online ? MobileCopy.online.of(context) : _deviceStatus(device, context);
    final connection = _connection(context);
    final ink = online
        ? _liveColors(context).ink
        : device.invalid || device.accessRevoked
            ? _errorColors(context).ink
            : colors.muted;
    final summary = [
      'Windows',
      if (device.canViewShared)
        MobileCopy.sharedToolCount.of(context, [device.tools.length]),
      if (!online && device.canViewShared && device.tools.isNotEmpty)
        MobileCopy.cached.of(context),
    ].join(' · ');
    final description = [
      device.deviceName,
      status,
      summary,
      modelName,
      if (source != null) source,
      if (connection != null) connection,
    ];

    final dark = Theme.of(context).brightness == Brightness.dark;
    final imageColors = switch ((dark, available)) {
      (false, true) => const [Color(0xffebe8ef), Color(0xffc9d9cd)],
      (false, false) => const [Color(0xffe8eef1), Color(0xffc9d2e0)],
      (true, true) => const [Color(0xff504f5e), Color(0xff32343a)],
      (true, false) => const [Color(0xff434f5e), Color(0xff353c48)],
    };
    final narrow = _deviceHomeNarrow(context);
    final artWidth = narrow ? 82.0 : 100.0;
    final top = Radius.circular(first ? 26 : 7);
    final bottom = Radius.circular(last ? 26 : 7);
    Widget portrait = moe && !awaitingModel
        ? CloverToolBackdrop(
            toolId: family ?? '',
            alignment: Alignment.topCenter,
            fallbackToTerminal: true,
            deviceBanner: true,
            portraitDelay: portraitDelay,
          )
        : Center(
            child: Icon(Icons.desktop_windows_outlined, color: colors.muted));
    if (moe && !available && !awaitingModel) {
      portrait = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .213,
          .715,
          .072,
          0,
          0,
          .213,
          .715,
          .072,
          0,
          0,
          .213,
          .715,
          .072,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: portrait,
      );
    }
    return Material(
      color: offline ? colors.group : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: top, bottom: bottom),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Semantics(
            label: description.join(' · '),
            button: onTap != null,
            onTap: onTap,
            excludeSemantics: true,
            child: Tooltip(
              message: description.join('\n'),
              excludeFromSemantics: true,
              child: Stack(
                children: [
                  PositionedDirectional(
                    start: 7,
                    top: 7,
                    bottom: 7,
                    width: artWidth,
                    child: ClipRRect(
                      key: ValueKey('device-art-${device.hostId}'),
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(20),
                        right: Radius.circular(8),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: moe ? null : colors.tint,
                          gradient: moe
                              ? LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: imageColors,
                                )
                              : null,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (moe)
                              const Positioned(
                                left: 6,
                                right: -9,
                                top: 12,
                                bottom: -14,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.fromBorderSide(
                                        BorderSide(color: Color(0x70ffffff))),
                                    boxShadow: [
                                      BoxShadow(
                                          color: Color(0x1cffffff),
                                          spreadRadius: 6)
                                    ],
                                  ),
                                ),
                              ),
                            portrait,
                          ],
                        ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 118),
                    child: Padding(
                      key: ValueKey('device-info-${device.hostId}'),
                      padding: EdgeInsetsDirectional.fromSTEB(
                        7 + artWidth + (narrow ? 10 : 13),
                        14,
                        51,
                        14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            device.deviceName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: cloverHeading(18).copyWith(
                              color: offline ? colors.muted : colors.ink,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.45,
                            ),
                          ),
                          const SizedBox(height: 4),
                          _meta(context, summary, maxLines: 2),
                          const SizedBox(height: 4),
                          _meta(context, modelName, maxLines: 2),
                          if (connection != null &&
                              (device.confirming ||
                                  offline && device.lastOnline != null ||
                                  device.invalid ||
                                  device.accessRevoked)) ...[
                            const SizedBox(height: 4),
                            _meta(context, connection, maxLines: 2),
                          ],
                        ],
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: 13,
                    bottom: 14,
                    width: artWidth - 12,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: dark
                              ? const Color(0xf0202022)
                              : const Color(0xf5ffffff),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: online ? ink : null,
                                  border:
                                      online ? null : Border.all(color: ink),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 11,
                                    height: 1.25,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Positioned.fill(
                      child: Material(
                        color: Colors.transparent,
                        child:
                            InkWell(onTap: onTap, excludeFromSemantics: true),
                      ),
                    ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: 1,
            top: 0,
            bottom: 0,
            child: Center(
              child: IconButton(
                key: ValueKey('device-manage-${device.hostId}'),
                tooltip:
                    MobileCopy.manageDevice.of(context, [device.deviceName]),
                onPressed: onManage,
                icon: Icon(Icons.more_horiz, size: 21, color: colors.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
