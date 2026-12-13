part of 'main.dart';

enum _DeviceFilter { all, online, offline }

enum _HomeAction { gallery, album, refresh }

class _DeviceOverview extends StatefulWidget {
  const _DeviceOverview({
    required this.book,
    required this.filter,
    required this.onFilter,
    required this.openDevice,
  });

  final DeviceBook book;
  final _DeviceFilter filter;
  final ValueChanged<_DeviceFilter> onFilter;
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
        for (final device in widget.book.devices) device.refreshDevice(),
      ]);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _pair() => openPairing(context, widget.book, widget.openDevice);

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
    final groups = groupDevices(devices);
    final visible = switch (widget.filter) {
      _DeviceFilter.all => devices,
      _DeviceFilter.online => groups.available,
      _DeviceFilter.offline => groups.offline,
    };
    final empty = switch (widget.filter) {
      _DeviceFilter.all => MobileCopy.noPairedComputersYet,
      _DeviceFilter.online => MobileCopy.noDevicesOnline,
      _DeviceFilter.offline => MobileCopy.noOfflineDevices,
    };
    final title = switch (widget.filter) {
      _DeviceFilter.all => MobileCopy.allDevices,
      _DeviceFilter.online => MobileCopy.onlineDevices,
      _DeviceFilter.offline => MobileCopy.offlineDevices,
    };
    final narrow = _deviceHomeNarrow(context);
    final inset = narrow ? 14.0 : 20.0;
    final moe = book.theme == CloverTheme.moe;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const PageStorageKey('device-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(inset, 25, inset, 20),
        children: [
          _DeviceOverviewHeader(
            moe: moe,
            onPair: _pair,
            onRefresh: devices.isEmpty || _refreshing ? null : _refresh,
          ),
          const SizedBox(height: 21),
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: MobileCopy.deviceStatusFilter.of(context),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 114,
                  child: _statusFilter(_DeviceFilter.online, groups.onlineCount,
                      checking: groups.checkingCount),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 100,
                  child:
                      _statusFilter(_DeviceFilter.offline, groups.offlineCount),
                ),
              ],
            ),
          ),
          if (!book.networkAvailable) ...[
            const SizedBox(height: 9),
            _meta(context, MobileCopy.phoneOffline.of(context)),
          ],
          const SizedBox(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      '${title.of(context)} · ${visible.length}',
                      key: const ValueKey('device-list-title'),
                      style: TextStyle(
                        color: _colors(context).ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (widget.filter != _DeviceFilter.all)
                  TextButton(
                    key: const ValueKey('device-filter-all'),
                    onPressed: () => widget.onFilter(_DeviceFilter.all),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle:
                          Theme.of(context).textTheme.labelLarge?.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                    ),
                    child: Text(MobileCopy.allDevices.of(context)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          if (visible.isEmpty) _meta(context, empty.of(context)),
          for (final (index, device) in visible.indexed)
            Padding(
              padding:
                  EdgeInsets.only(bottom: index == visible.length - 1 ? 0 : 4),
              child: _DeviceBanner(
                key: ValueKey('device-banner-${device.hostId}'),
                device: device,
                moe: moe,
                first: index == 0,
                last: index == visible.length - 1,
                portraitDelay: index == 1
                    ? const Duration(milliseconds: 200)
                    : Duration.zero,
                report: !device.canViewShared
                    ? null
                    : device.deviceModel(book.recentFor(device)),
                onTap: device.canOpenTools
                    ? () {
                        if (device.canOpenTools)
                          widget.openDevice(device.hostId);
                      }
                    : null,
                onManage: () => _manageDevice(context, book, device),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusFilter(_DeviceFilter filter, int count, {int checking = 0}) {
    final selected = widget.filter == filter;
    return DeviceStatusMetric(
      online: filter == _DeviceFilter.online,
      count: count,
      checking: checking,
      selected: selected,
      onTap: () => widget.onFilter(selected ? _DeviceFilter.all : filter),
    );
  }
}

bool _deviceHomeNarrow(BuildContext context) =>
    MediaQuery.sizeOf(context).width <= 370;

class _DeviceOverviewHeader extends StatelessWidget {
  const _DeviceOverviewHeader({
    required this.moe,
    required this.onPair,
    required this.onRefresh,
  });

  final bool moe;
  final VoidCallback onPair;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final label = Theme.of(context).textTheme.labelLarge;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              MobileCopy.myDevices.of(context),
              style: cloverHeading(_deviceHomeNarrow(context) ? 29 : 32)
                  .copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.6),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .34,
          ),
          child: FilledButton(
            key: const ValueKey('device-pair'),
            onPressed: onPair,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle:
                  label?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(22),
                  topRight: Radius.circular(22),
                  bottomLeft: Radius.circular(22),
                  bottomRight: Radius.circular(10),
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 3,
              children: [
                const Icon(Icons.add_rounded, size: 16),
                Flexible(
                  child: Text(
                    MobileCopy.pairAction.of(context),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        Material(
          color: colors.group,
          shape: const CircleBorder(),
          child: SizedBox.square(
            dimension: 48,
            child: PopupMenuButton<_HomeAction>(
              key: const ValueKey('home-more'),
              tooltip: MobileCopy.moreActions.of(context),
              icon: Icon(Icons.more_horiz, size: 23, color: colors.ink),
              padding: const EdgeInsets.all(12),
              position: PopupMenuPosition.under,
              offset: const Offset(0, 4),
              onSelected: (action) {
                switch (action) {
                  case _HomeAction.gallery:
                    _openGallery(context);
                  case _HomeAction.album:
                    openCloverCardAlbum(context);
                  case _HomeAction.refresh:
                    onRefresh?.call();
                }
              },
              itemBuilder: (_) => [
                if (moe)
                  PopupMenuItem(
                    value: _HomeAction.gallery,
                    child: Row(
                      children: [
                        const Icon(Icons.menu_book_outlined),
                        const SizedBox(width: 10),
                        Flexible(child: Text(MobileCopy.gallery.of(context))),
                      ],
                    ),
                  ),
                if (moe)
                  PopupMenuItem(
                    key: const ValueKey('home-card-album'),
                    value: _HomeAction.album,
                    child: Row(
                      children: [
                        const Icon(Icons.collections_bookmark_outlined),
                        const SizedBox(width: 10),
                        Flexible(child: Text(MobileCopy.cardAlbum.of(context))),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: _HomeAction.refresh,
                  enabled: onRefresh != null,
                  child: Row(
                    children: [
                      const Icon(Icons.refresh),
                      const SizedBox(width: 10),
                      Flexible(
                          child: Text(MobileCopy.refreshDevices.of(context))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
