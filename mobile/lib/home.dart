part of 'main.dart';

class MonitorHome extends StatefulWidget {
  const MonitorHome({super.key, required this.book});
  final DeviceBook book;

  @override
  State<MonitorHome> createState() => _MonitorHomeState();
}

class _MonitorHomeState extends State<MonitorHome> {
  DeviceRoute? _view;
  final _walletSelections = <String, String>{};
  final _toolFilters = <DeviceRoute, _ToolSessionFilter>{};
  bool _onlineExpanded = true, _offlineExpanded = true;

  void _go(DeviceRoute? view) => setState(() => _view = view);

  void _home() => _go(null);

  Future<void> openNotification(SessionAddress? address, String? turnId, {bool toolOnly = false}) async {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final book = widget.book;
    final monitor = address == null ? null : book.device(address.host);
    if (monitor == null || monitor.invalid || address == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('这条通知关联的电脑已不可用')));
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
        canPop: selected == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && selected != null) _back();
        },
        child: Scaffold(
          appBar: _previewBar(
            context,
            book,
            leading: tool == null ? null : _BackLink('工具卡包', _back),
          ),
          bottomNavigationBar: _previewNav(
            context,
            book,
            onHome: _home,
            onGallery: () => _openGallery(context, book, onHome: _home),
          ),
          body: SafeArea(
            top: false,
            bottom: book.theme == CloverTheme.minimal,
            child: selected == null || active == null
                ? _DeviceOverview(
                    book: book,
                    onlineExpanded: _onlineExpanded,
                    offlineExpanded: _offlineExpanded,
                    toggleOnline: () => setState(() => _onlineExpanded = !_onlineExpanded),
                    toggleOffline: () => setState(() => _offlineExpanded = !_offlineExpanded),
                    openDevice: (host) => _go((host: host, tool: null)),
                  )
                : _DeviceDetail(
                    key: ValueKey(selected),
                    book: book,
                    monitor: active,
                    tool: tool,
                    onBack: _back,
                    onHome: _home,
                    onDevice: (host) => _go((host: host, tool: null)),
                    walletSelection: _walletSelections[active.hostId],
                    onWalletSelect: (source) => setState(
                      () => _walletSelections[active.hostId] = source.id,
                    ),
                    toolFilter: _toolFilters[selected] ?? _noToolSessionFilter,
                    onToolFilter: (filter) => setState(() {
                      if (filter == _noToolSessionFilter) {
                        _toolFilters.remove(selected);
                      } else {
                        _toolFilters[selected] = filter;
                      }
                    }),
                    onTool: (source) {
                      _walletSelections[active.hostId] = source.id;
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
  BuildContext context,
  DeviceBook book, {
  String? family,
  String backLabel = '返回',
  VoidCallback? onHome,
}) async {
  final home = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (context) => ListenableBuilder(
        listenable: book,
        builder: (context, _) {
          if (book.theme == CloverTheme.minimal) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted &&
                  ModalRoute.of(context)?.isCurrent == true) {
                Navigator.of(context).pop(false);
              }
            });
            return Scaffold(appBar: _previewBar(context, book));
          }
          return Scaffold(
            appBar: _previewBar(context, book),
            bottomNavigationBar: _previewNav(
              context,
              book,
              gallery: true,
              onHome: () => Navigator.of(context).pop(true),
              onGallery: () {},
            ),
            body: SafeArea(
              top: false,
              bottom: false,
              child: _CharacterGallery(
                initialFamily: family,
                backLabel: backLabel,
                onBack: family == null
                    ? null
                    : () => Navigator.of(context).pop(false),
              ),
            ),
          );
        },
      ),
    ),
  );
  if (home == true && context.mounted) onHome?.call();
}

void _openToolArtwork(BuildContext context, DeviceBook book, AgentTool tool) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: _previewBar(context, book),
          body: SafeArea(
            child: ListView(
              padding: EdgeInsets.all(_previewInset(context)),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _BackLink('返回', () => Navigator.of(context).pop()),
                ),
                CloverToolArtwork(toolId: tool.id, compact: false),
              ],
            ),
          ),
        ),
      ),
    );

String? _artFamily(ModelChoice model) => model.family ?? model.id;

String _deviceStatus(Monitor monitor) => switch (monitor.connection) {
  Connection.online ||
  Connection.checkingSource ||
  Connection.sourceUnavailable => '在线',
  Connection.offline => '离线',
  Connection.revoked => '授权已撤销',
  Connection.identityChanged => '证书校验未通过',
  Connection.connecting => '正在确认',
  _ => '正在连接',
};

AgentTool _currentTool(Monitor monitor, Session session) =>
    monitor.sessionTool(session);

String _projectLabel(List<SharedProject> projects, SharedProject project) =>
    projects.where((item) => item.name == project.name).length > 1 &&
        project.parent.isNotEmpty
    ? '${project.name} · ${project.parent}'
    : project.name;

Future<void> _openSession(
  BuildContext context,
  DeviceBook book,
  Session item,
  VoidCallback? onHome, {
  String? turnId,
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
      ),
    ),
  );
  if (identical(book.device(item.host), monitor)) monitor.select(null);
  if (showHome == true && context.mounted) onHome?.call();
}

class _LineTap extends StatelessWidget {
  const _LineTap({
    required this.child,
    required this.onTap,
  });
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final side = BorderSide(color: _colors(context).line);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          border: Border(top: side),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionLine extends StatelessWidget {
  const _SessionLine({
    super.key,
    required this.book,
    required this.session,
    this.modelLabel,
    this.onHome,
  });
  final DeviceBook book;
  final Session session;
  final String? modelLabel;
  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    final monitor = book.device(session.host);
    final subtitle = '${session.project} · ${modelLabel ?? '模型未报告'}';
    return _LineTap(
      onTap: () => _openSession(context, book, session, onHome),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                _meta(context, subtitle, maxLines: 2),
              ],
            ),
          ),
          const SizedBox(width: 11),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (session.updatedAt != null)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: _meta(context, _clock(session.updatedAt)),
                ),
              _TaskStatusTag(
                monitor?.sessionStatus(session) ?? session.status.asRecord,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

const _toolMetadataHeight = 40.0;

enum _DeviceAction { sync, pair, binding, remote }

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
          ? '关注状态已变化，请再试一次。'
          : !enable
              ? '已取消 ${tool.name} 的工具关注，单独关注的会话设置已保留。'
              : '已关注 ${tool.name} 现有及后续新增的会话。';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(needsSettings ? '${message}请检查系统通知权限和通知类别。' : message),
          action: needsSettings
              ? SnackBarAction(
                  label: '通知设置',
                  onPressed: () => _showFailure(
                      context, follows.notices.openSettings(), '系统通知设置无法打开'),
                )
              : null,
        ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('工具关注设置保存失败，请重试。')));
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
              ? '${watching ? '取消关注' : '关注'}${tool.name}的全部会话'
              : follows.loadFailed
                  ? '关注设置暂时无法读取'
                  : _saving || !follows.ready
                      ? '正在准备工具关注'
                      : '等待设备和工具就绪';
          final sk = _colors(context);
          final moe = sk == _moeColors;
          return GestureDetector(
            // Keep a disabled bell from activating the surrounding tool card.
            onTap: ready ? null : () {},
            excludeFromSemantics: true,
            child: IconButton(
              tooltip: tooltip,
              isSelected: watching,
              onPressed: ready ? () => _toggle(!watching) : null,
              constraints: const BoxConstraints.tightFor(width: 44, height: _toolMetadataHeight),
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
    required this.walletSelection,
    required this.onWalletSelect,
    required this.toolFilter,
    required this.onToolFilter,
  });
  final DeviceBook book;
  final Monitor monitor;
  final AgentTool? tool;
  final VoidCallback onBack, onHome;
  final ValueChanged<String> onDevice;
  final ValueChanged<AgentTool> onTool;
  final String? walletSelection;
  final ValueChanged<AgentTool> onWalletSelect;
  final _ToolSessionFilter toolFilter;
  final ValueChanged<_ToolSessionFilter> onToolFilter;

  @override
  State<_DeviceDetail> createState() => _DeviceDetailState();
}

class _DeviceDetailState extends State<_DeviceDetail> {
  bool _removing = false;
  Monitor get monitor => widget.monitor;
  DeviceBook get book => widget.book;

  Future<void> _remove() async {
    final localOnly = !monitor.online || !monitor.canUnbindOnline;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(localOnly ? '仅从此手机移除' : '解除绑定'),
        content: Text(
          localOnly
              ? '本机配对、固定项和会话缓存会被清除。要撤销电脑上的授权，请在局域网或 USB 连接时解除绑定，也可以在电脑服务窗口输入 revoke。'
              : '电脑会先撤销这部手机的授权，随后清除本机配对、固定项和会话缓存。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(localOnly ? '移除' : '解除绑定'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _removing = true);
    await _showFailure(
      context,
      book.remove(monitor.hostId, localOnly: localOnly),
      '解绑未完成，请检查这台电脑的连接',
    );
    if (mounted) setState(() => _removing = false);
  }

  Future<void> _binding() async {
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
              Text('共享范围与绑定', style: Theme.of(context).textTheme.titleLarge),
              ListTile(
                title: const Text('绑定状态'),
                trailing: Text(monitor.invalid ? '需重新配对' : '已绑定'),
              ),
              ListTile(
                title: const Text('最近同步'),
                trailing: Text(_clock(monitor.lastSync, includeDate: true)),
              ),
              ListTile(
                title: const Text('连接通道'),
                trailing: Text(monitor.access.label),
              ),
              for (final project in monitor.projects)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(_projectLabel(monitor.projects, project)),
                ),
              OutlinedButton(
                onPressed: _removing
                    ? null
                    : () => Navigator.of(context).pop(true),
                child: Text(
                  monitor.online && monitor.canUnbindOnline
                      ? '解除绑定'
                      : '仅从此手机移除',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && remove == true) await _remove();
  }

  Future<void> _testRemote() async {
    if (monitor.testingRemote) {
      monitor.testRemote(RemoteTest.disabled);
      return;
    }
    final test = await showDialog<RemoteTest>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('测试远程'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, RemoteTest.automatic),
            child: const Text('自动选择直连或中继'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, RemoteTest.relayOnly),
            child: Text(
              monitor.pairing?.iroh?.customRelay == true
                  ? '仅测试自选中继'
                  : '仅测试官方中继',
            ),
          ),
        ],
      ),
    );
    if (mounted && test != null) monitor.testRemote(test);
  }

  Widget _deviceMenu() => PopupMenuButton<_DeviceAction>(
    tooltip: '设备操作',
    padding: EdgeInsets.zero,
    icon: const Icon(Icons.more_horiz, size: 18),
    onSelected: (action) {
      switch (action) {
        case _DeviceAction.sync:
          monitor.sync(immediate: true);
        case _DeviceAction.pair:
          _pairScreen(context, book, widget.onDevice);
        case _DeviceAction.binding:
          _binding();
        case _DeviceAction.remote:
          _testRemote();
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: _DeviceAction.sync, child: Text('立即同步')),
      if (monitor.canTestRemote || monitor.testingRemote)
        PopupMenuItem(
          value: _DeviceAction.remote,
          child: Text(monitor.testingRemote ? '退出远程测试' : '测试远程'),
        ),
      if (monitor.invalid)
        const PopupMenuItem(value: _DeviceAction.pair, child: Text('重新配对')),
      const PopupMenuItem(value: _DeviceAction.binding, child: Text('共享范围与绑定')),
    ],
  );

  String get _windowsConnection => 'Windows · ${monitor.access.label}';

  Widget _devicePage(BuildContext context, {required bool moe}) {
    final tools = monitor.tools;
    final showTools = !monitor.invalid && tools.isNotEmpty;
    final walletTool = showTools
        ? tools
                  .where((item) => item.id == widget.walletSelection)
                  .firstOrNull ??
              tools.first
        : null;
    final inset = _previewInset(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(inset, _previewTop(context), inset, 14),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _BackLink('我的设备', widget.onBack),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: _PreviewHeading(monitor.deviceName, moe: moe)),
            const SizedBox(width: 6),
            if (monitor.online)
              _onlineTag(context, '已绑定 · ${_deviceStatus(monitor)}', moe: moe),
            SizedBox(
              width: 32,
              height: 32,
              child: _deviceMenu(),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _meta(
          context,
          monitor.online
              ? _windowsConnection
              : '${monitor.invalid ? '需重新配对' : '已绑定'} · ${_deviceStatus(monitor)}',
        ),
        if (!monitor.online)
          _OfflineNote(
            moe: moe,
            message:
                '${monitor.access.label}。最近同步于 ${_clock(monitor.lastSync, includeDate: true)}。',
          ),
        const SizedBox(height: 18),
        _sectionHeading(context, '工具卡包',
            showTools ? _meta(context, '${tools.length} 张') : null),
        if (walletTool != null)
          _ToolWallet(
            monitor: monitor,
            tools: tools,
            front: walletTool,
            sessions: book.recentFor(monitor),
            moe: moe,
            onSelect: widget.onWalletSelect,
            onOpen: widget.onTool,
          )
        else if (!monitor.invalid)
          _meta(context, monitor.online ? '暂无已共享的工具' : '暂无缓存工具'),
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
