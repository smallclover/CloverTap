part of 'main.dart';

class MonitorHome extends StatefulWidget {
  const MonitorHome({super.key, required this.book});
  final DeviceBook book;

  @override
  State<MonitorHome> createState() => _MonitorHomeState();
}

class _MonitorHomeState extends State<MonitorHome> {
  DeviceRoute? _view;
  final _stackedWallets = <String>{};
  final _toolFilters = <DeviceRoute, _ToolSessionFilter>{};
  _DeviceFilter _deviceFilter = _DeviceFilter.all;
  bool _settingsSelected = false;

  void _go(DeviceRoute? view) {
    final previous = _view?.host;
    setState(() {
      _view = view;
      _settingsSelected = false;
    });
    if (previous == view?.host) return;
    if (previous != null) widget.book.device(previous)?.viewDevice(false);
    if (view != null) widget.book.device(view.host)?.viewDevice(true);
  }

  void _home() => _go(null);

  Future<void> openNotification(SessionAddress? address, String? turnId,
      {bool toolOnly = false, bool? completion, int? turnOrder}) async {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final book = widget.book;
    final monitor = address == null || !toolOnly && !address.valid
        ? null
        : book.device(address.host);
    final accessLost = monitor != null &&
        address != null &&
        !toolOnly &&
        (monitor.accessRevoked ||
            !monitor.shares(address.tool, address.project));
    if (monitor == null ||
        !monitor.canViewShared ||
        address == null ||
        accessLost) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(
          content: Text(
        (accessLost
                ? MobileCopy.sessionAccessLost
                : MobileCopy.notificationDeviceUnavailable)
            .of(context),
      )));
      return;
    }
    _go((host: address.host, tool: address.tool));
    if (toolOnly) return;
    unawaited(
      _openSession(
        context,
        book,
        monitor.sessionAt(address),
        _home,
        turnId: turnId,
        completion: completion,
        turnOrder: turnOrder,
      ),
    );
  }

  void _back() {
    final route = _view;
    if (route == null || route.tool == null) {
      _home();
    } else {
      _go((host: route.host, tool: null));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.book,
        builder: (context, _) {
          final book = widget.book;
          final route = _view;
          final active = route == null ? null : book.device(route.host);
          if (route != null && active == null) {
            _view = null;
          } else if (route?.tool != null &&
              active?.online == true &&
              !active!.tools.any((tool) => tool.id == route!.tool)) {
            _view = (host: route!.host, tool: null);
          }
          final selected = _view;
          final toolId = selected?.tool;
          final tool = toolId == null
              ? null
              : active?.tools.where((item) => item.id == toolId).firstOrNull;
          return PopScope<void>(
            canPop: selected == null && !_settingsSelected,
            onPopInvokedWithResult: (popped, _) {
              if (!popped && (selected != null || _settingsSelected)) _back();
            },
            child: Scaffold(
              bottomNavigationBar: selected == null
                  ? _RootNavigation(
                      settingsSelected: _settingsSelected,
                      onSelected: (settings) =>
                          setState(() => _settingsSelected = settings),
                    )
                  : null,
              body: _settingsSelected
                  ? _SettingsPage(book, embedded: true)
                  : SafeArea(
                      child: selected == null || active == null
                          ? _DeviceOverview(
                              book: book,
                              filter: _deviceFilter,
                              onFilter: (filter) =>
                                  setState(() => _deviceFilter = filter),
                              openDevice: (host) =>
                                  _go((host: host, tool: null)),
                            )
                          : _DeviceDetail(
                              key: ValueKey(selected),
                              book: book,
                              monitor: active,
                              tool: tool,
                              onBack: _back,
                              onHome: _home,
                              onDevice: (host) => _go((host: host, tool: null)),
                              stacked: _stackedWallets.contains(active.hostId),
                              onStack: () => setState(() {
                                if (!_stackedWallets.add(active.hostId)) {
                                  _stackedWallets.remove(active.hostId);
                                }
                              }),
                              toolFilter: _toolFilters[selected] ??
                                  _noToolSessionFilter,
                              onToolFilter: (filter) => setState(() {
                                if (filter == _noToolSessionFilter) {
                                  _toolFilters.remove(selected);
                                } else {
                                  _toolFilters[selected] = filter;
                                }
                              }),
                              onTool: (source) {
                                _go((host: active.hostId, tool: source.id));
                              },
                            ),
                    ),
            ),
          );
        },
      );
}

Future<void> _showFailure(
  BuildContext context,
  Future<void> work,
  String message,
) async {
  try {
    await work;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

Future<void> _openGallery(
  BuildContext context, {
  String? family,
  String? backLabel,
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        body: _CharacterGallery(
          initialFamily: family,
          backLabel: backLabel ?? MobileCopy.myDevices.of(context),
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    ),
  );
}

void _openToolArtwork(BuildContext context, DeviceBook book, AgentTool tool) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tool.name)),
          body: SafeArea(
            child: ListView(
              padding: EdgeInsets.all(_previewInset(context)),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _BackLink(MobileCopy.back.of(context),
                      () => Navigator.of(context).pop()),
                ),
                CloverToolArtwork(toolId: tool.id, compact: false),
              ],
            ),
          ),
        ),
      ),
    );

String? _artFamily(ModelChoice model, {String? toolId}) =>
    _toolModelVisualFamily(model, toolId: toolId);

String _deviceStatus(Monitor monitor, BuildContext context) =>
    (switch (monitor.connection) {
      Connection.online => MobileCopy.online,
      Connection.checkingSource => MobileCopy.indexing,
      Connection.sourceUnavailable => MobileCopy.sourceUnavailable,
      Connection.offline => MobileCopy.offline,
      Connection.revoked => MobileCopy.noAccessOnThisConnection,
      Connection.bindingExpired => MobileCopy.pairingExpiredScanAgain,
      Connection.identityChanged => MobileCopy.certificateVerificationFailed,
      Connection.connecting => MobileCopy.checking,
      _ => MobileCopy.connecting,
    })
        .of(context);

AgentTool _currentTool(Monitor monitor, Session session) =>
    monitor.sessionTool(session);

String _projectLabel(List<SharedProject> projects, SharedProject project) =>
    projects.where((item) => item.name == project.name).length > 1 &&
            project.parent.isNotEmpty
        ? '${project.displayName} · ${project.parent}'
        : project.displayName;

Future<void> _openSession(
  BuildContext context,
  DeviceBook book,
  Session item,
  VoidCallback? onHome, {
  String? turnId,
  bool? completion,
  int? turnOrder,
}) async {
  final monitor = book.device(item.host);
  if (monitor == null) return;
  monitor.select(item);
  final showHome = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => SessionDetail(
        book: book,
        monitor: monitor,
        session: item,
        initialTurn: turnId,
        completionNotice: completion,
        noticeTurnOrder: turnOrder,
      ),
    ),
  );
  if (identical(book.device(item.host), monitor)) monitor.select(null);
  if (showHome == true && context.mounted) onHome?.call();
}

const _toolMetadataHeight = 40.0;

enum _DeviceAction { sync, pair, binding }

class ToolWatchButton extends StatefulWidget {
  const ToolWatchButton({
    super.key,
    required this.follows,
    required this.monitor,
    required this.tool,
    this.backgroundOpacity = 1,
  });
  final SessionFollows follows;
  final Monitor monitor;
  final AgentTool tool;
  final double backgroundOpacity;

  @override
  State<ToolWatchButton> createState() => _ToolWatchButtonState();
}

class _ToolWatchButtonState extends State<ToolWatchButton> {
  bool _saving = false;

  Future<void> _toggle(bool enable) async {
    if (_saving) return;
    final follows = widget.follows;
    final tool = widget.tool;
    final monitor = widget.monitor;
    setState(() => _saving = true);
    try {
      await follows.setToolWatch(monitor, tool, enable);
      if (!mounted) return;
      final saved = follows.watchesTool(monitor.hostId, tool.id) == enable;
      final support = follows.capabilities;
      final needsSettings = saved &&
          enable &&
          (!support.enabled ||
              !support.runningEnabled ||
              tool.supportsCompletion && !support.completedEnabled);
      final message = !saved
          ? MobileCopy.followStatusChangedTryAgain.of(context)
          : !enable
              ? MobileCopy.toolUnfollowed.of(context, [tool.name])
              : MobileCopy.toolFollowed.of(context, [tool.name]);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(needsSettings
              ? MobileCopy.checkNotificationPermissions.of(context, [message])
              : message),
          action: needsSettings
              ? SnackBarAction(
                  label: MobileCopy.notificationSettings.of(context),
                  onPressed: () => _showFailure(
                      context,
                      follows.notices.openSettings(),
                      MobileCopy.couldNotOpenNotificationSettings.of(context)),
                )
              : null,
        ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(MobileCopy.toolWatchSaveError.of(context))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.follows,
        builder: (context, _) {
          final follows = widget.follows;
          final tool = widget.tool;
          final watching = follows.watchesTool(widget.monitor.hostId, tool.id);
          final ready = !_saving &&
              follows.ready &&
              (watching ||
                  widget.monitor.online &&
                      tool.status != ToolSourceStatus.unavailable &&
                      tool.status != ToolSourceStatus.indexing);
          final tooltip = ready
              ? MobileCopy.watchAllToolSessions.of(context, [
                  watching
                      ? MobileCopy.unfollow.of(context)
                      : MobileCopy.follow.of(context),
                  tool.name
                ])
              : follows.loadFailed
                  ? MobileCopy.followSettingsUnavailable.of(context)
                  : _saving || !follows.ready
                      ? MobileCopy.preparingToolUpdates.of(context)
                      : MobileCopy.waitingForDeviceAndTool.of(context);
          final sk = _colors(context);
          final moe = isCloverMoe(context);
          return GestureDetector(
            // Keep a disabled bell from activating the surrounding tool card.
            onTap: ready ? null : () {},
            excludeFromSemantics: true,
            child: IconButton(
              tooltip: tooltip,
              isSelected: watching,
              onPressed: ready ? () => _toggle(!watching) : null,
              constraints: const BoxConstraints.tightFor(
                  width: 44, height: _toolMetadataHeight),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: watching ? sk.accent : sk.muted,
                backgroundColor: moe && watching
                    ? sk.selected.withValues(alpha: widget.backgroundOpacity)
                    : null,
              ),
              iconSize: 19,
              icon: const Icon(Icons.notifications_none_rounded),
              selectedIcon: const Icon(Icons.notifications_active_rounded),
            ),
          );
        },
      );
}

Future<void> _removeDevice(
    BuildContext context, DeviceBook book, Monitor monitor) async {
  final localOnly = !monitor.online || !monitor.canUnbindOnline;
  final confirm = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(localOnly
          ? MobileCopy.removeFromThisPhoneOnly.of(context)
          : MobileCopy.unpair.of(context)),
      content: Text(
        localOnly
            ? MobileCopy.removeLocalPairingHelp.of(context)
            : MobileCopy.unpairHelp.of(context),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(MobileCopy.cancel.of(context)),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(localOnly
              ? MobileCopy.remove.of(context)
              : MobileCopy.unpair.of(context)),
        ),
      ],
    ),
  );
  if (confirm != true || !context.mounted) return;
  await _showFailure(
    context,
    book.remove(monitor.hostId, localOnly: localOnly),
    MobileCopy.unpairFailed.of(context),
  );
}

Future<void> _manageDevice(
    BuildContext context, DeviceBook book, Monitor monitor) async {
  final remove = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => ListenableBuilder(
      listenable: monitor,
      builder: (context, _) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text(MobileCopy.sharingAndPairing.of(context),
                style: Theme.of(context).textTheme.titleLarge),
            ListTile(
              title: Text(MobileCopy.pairingStatus.of(context)),
              trailing: Text(monitor.invalid
                  ? MobileCopy.pairingRequired.of(context)
                  : MobileCopy.paired.of(context)),
            ),
            ListTile(
              title: Text(MobileCopy.lastSync.of(context)),
              trailing: Text(_clock(monitor.lastSync, includeDate: true)),
            ),
            if (monitor.lastOnline case final last?)
              ListTile(
                title: Text(MobileCopy.lastOnline
                    .of(context, [_clock(last, includeDate: true)])),
              ),
            ListTile(
              title: Text(MobileCopy.connection.of(context)),
              trailing: Text(monitor.channelLabel),
              subtitle: monitor.channelLabel == monitor.access.label
                  ? null
                  : Text(monitor.access.label),
            ),
            if (monitor.permissionLabel case final permission?)
              ListTile(
                title: Text(MobileCopy.currentPermissions.of(context)),
                trailing: Text(permission),
                subtitle: monitor.activePolicy?.permission ==
                        DevicePermission.readWrite
                    ? null
                    : Text(MobileCopy.setDesktopPermissions.of(context)),
              ),
            for (final project in monitor.canViewShared
                ? monitor.projects
                : const <SharedProject>[])
              ListTile(
                dense: true,
                leading: const Icon(Icons.folder_outlined),
                title: Text(_projectLabel(monitor.projects, project)),
              ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                monitor.online && monitor.canUnbindOnline
                    ? MobileCopy.unpair.of(context)
                    : MobileCopy.removeFromThisPhoneOnly.of(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (context.mounted && remove == true)
    await _removeDevice(context, book, monitor);
}

class _DeviceDetail extends StatefulWidget {
  const _DeviceDetail({
    super.key,
    required this.book,
    required this.monitor,
    required this.tool,
    required this.onBack,
    required this.onHome,
    required this.onDevice,
    required this.onTool,
    required this.stacked,
    required this.onStack,
    required this.toolFilter,
    required this.onToolFilter,
  });
  final DeviceBook book;
  final Monitor monitor;
  final AgentTool? tool;
  final VoidCallback onBack, onHome;
  final ValueChanged<String> onDevice;
  final ValueChanged<AgentTool> onTool;
  final bool stacked;
  final VoidCallback onStack;
  final _ToolSessionFilter toolFilter;
  final ValueChanged<_ToolSessionFilter> onToolFilter;

  @override
  State<_DeviceDetail> createState() => _DeviceDetailState();
}

class _DeviceDetailState extends State<_DeviceDetail> {
  Timer? _updateHint;
  bool _showUpdate = false;

  @override
  void initState() {
    super.initState();
    if (widget.tool == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(monitor.refreshDevice());
      });
      _updateHint = Timer(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _showUpdate = true);
      });
    }
  }

  @override
  void dispose() {
    _updateHint?.cancel();
    super.dispose();
  }

  Monitor get monitor => widget.monitor;
  DeviceBook get book => widget.book;

  Widget _deviceMenu({Widget? child}) => PopupMenuButton<_DeviceAction>(
        tooltip: MobileCopy.deviceActions.of(context),
        padding: EdgeInsets.zero,
        icon: child == null ? const Icon(Icons.more_horiz, size: 18) : null,
        child: child,
        onSelected: (action) {
          switch (action) {
            case _DeviceAction.sync:
              unawaited(monitor.refreshDevice());
              unawaited(monitor.sync(immediate: true));
            case _DeviceAction.pair:
              openPairing(context, book, widget.onDevice,
                  backLabel: MobileCopy.toolCards);
            case _DeviceAction.binding:
              unawaited(_manageDevice(context, book, monitor));
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
              value: _DeviceAction.sync,
              child: Text(MobileCopy.syncNow.of(context))),
          if (monitor.invalid)
            PopupMenuItem(
                value: _DeviceAction.pair,
                child: Text(MobileCopy.pairPhone.of(context))),
          PopupMenuItem(
              value: _DeviceAction.binding,
              child: Text(MobileCopy.sharingAndPairing.of(context))),
        ],
      );

  String get _windowsConnection => [
        'Windows',
        monitor.channelLabel,
        ...[if (monitor.permissionLabel case final permission?) permission],
      ].join(' · ');

  Widget _devicePage(BuildContext context, {required bool moe}) {
    final tools = monitor.tools;
    final showTools = monitor.canViewShared && tools.isNotEmpty;
    final inset = _previewInset(context);
    final connection = monitor.online
        ? _windowsConnection
        : [
            if (!monitor.confirming || _showUpdate)
              _deviceStatus(monitor, context),
            if (monitor.lastOnline case final last?)
              MobileCopy.lastOnline.of(context, [
                _clock(last, includeDate: true),
              ]),
          ].join(' · ');
    return ListView(
      key: PageStorageKey(('tool-wallet', monitor.hostId)),
      padding: EdgeInsets.fromLTRB(inset, moe ? 12 : 6, inset, 20),
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child:
                    _BackLink(MobileCopy.myDevices.of(context), widget.onBack),
              ),
            ),
            if (!moe) _deviceMenu(),
          ],
        ),
        SizedBox(height: moe ? 12 : 4),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _PreviewHeading(MobileCopy.toolCards.of(context),
                      moe: moe, size: moe ? 32 : 28),
                  const SizedBox(height: 5),
                  if (moe)
                    _deviceMenu(
                      child: _meta(
                          context,
                          [
                            monitor.deviceName,
                            if (showTools)
                              MobileCopy.sharedToolCount
                                  .of(context, [tools.length]),
                          ].join(' · ')),
                    )
                  else
                    _meta(context, monitor.deviceName),
                ],
              ),
            ),
            if (showTools)
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Semantics(
                    expanded: !widget.stacked,
                    child: TextButton(
                      key: const ValueKey('wallet-stack-toggle'),
                      onPressed: widget.onStack,
                      style: TextButton.styleFrom(
                        minimumSize: Size(0, moe ? 48 : 44),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        foregroundColor: _colors(context).accent,
                        backgroundColor: _colors(context).tint,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(moe ? 22 : 12),
                        ),
                      ),
                      child: Text((widget.stacked
                              ? MobileCopy.expandToolCards
                              : MobileCopy.stackToolCards)
                          .of(context)),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if ((!moe || !monitor.online) && connection.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: _meta(context, connection),
          ),
        if (monitor.accessRevoked)
          _OfflineNote(
            moe: moe,
            message: MobileCopy.phoneChannelPermissionHelp.of(context),
          ),
        if (monitor.connection == Connection.offline ||
            monitor.connection == Connection.sourceUnavailable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                unawaited(monitor.refreshDevice());
                unawaited(monitor.sync(immediate: true));
              },
              child: Text(MobileCopy.tryAgain.of(context)),
            ),
          ),
        SizedBox(height: moe ? 19 : 20),
        if (showTools)
          _ToolWallet(
            monitor: monitor,
            tools: tools,
            sessions: book.recentFor(monitor),
            portraitMotion: book.portraitMotion,
            moe: moe,
            stacked: widget.stacked,
            onOpen: widget.onTool,
          )
        else if (monitor.canViewShared)
          _meta(
              context,
              (monitor.online
                      ? MobileCopy.noToolsSharedYet
                      : MobileCopy.noCachedTools)
                  .of(context)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final moe = book.theme == CloverTheme.moe;
    final tool = widget.tool;
    if (tool == null) return _devicePage(context, moe: moe);

    return _ToolSessions(
      book: book,
      monitor: monitor,
      tool: tool,
      moe: moe,
      filter: widget.toolFilter,
      onFilter: widget.onToolFilter,
      menu: _deviceMenu(),
      onBack: widget.onBack,
      onHome: widget.onHome,
    );
  }
}

class _OfflineNote extends StatelessWidget {
  const _OfflineNote({required this.moe, required this.message});
  final bool moe;
  final String message;

  @override
  Widget build(BuildContext context) {
    final sk = _colors(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: moe
          ? const EdgeInsets.symmetric(horizontal: 9, vertical: 5)
          : const EdgeInsets.symmetric(vertical: 6),
      decoration: moe
          ? BoxDecoration(
              color: sk.tint,
              border: Border(left: BorderSide(color: sk.muted, width: 3)),
            )
          : null,
      child: _meta(context, message),
    );
  }
}
