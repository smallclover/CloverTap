part of 'main.dart';

class _RelayDialog extends StatefulWidget {
  const _RelayDialog({required this.current});
  final String current;
  @override
  State<_RelayDialog> createState() => _RelayDialogState();
}

class _RelayDialogState extends State<_RelayDialog> {
  late bool custom = widget.current.isNotEmpty;
  late String address = widget.current;
  String? error;

  void save() {
    if (!custom) {
      Navigator.pop(context, '');
      return;
    }
    final value = address.trim();
    final url = Uri.tryParse(value);
    const label = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?';
    final origin = RegExp(
      '^https://$label(?:\\.$label)*\\.?(?::[1-9][0-9]{0,4})?/?\$',
      caseSensitive: false,
    );
    if (url == null ||
        value.length > 240 ||
        !origin.hasMatch(value) ||
        InternetAddress.tryParse(url.host) != null ||
        url.port < 1 ||
        url.port > 65535) {
      setState(() => error = '请输入 HTTPS 域名，可带端口');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('远程中继'),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Iroh 官方')),
              ButtonSegment(value: true, label: Text('自建 Iroh')),
            ],
            selected: {custom},
            onSelectionChanged: (s) => setState(() {
              custom = s.first;
              error = null;
            }),
          ),
          const SizedBox(height: 16),
          if (custom)
            TextFormField(
              initialValue: address,
              autofocus: true,
              onChanged: (v) => address = v,
              onFieldSubmitted: (_) => save(),
              decoration: InputDecoration(
                labelText: 'Iroh 中继地址',
                hintText: 'https://relay.example.com',
                errorText: error,
              ),
            ),
          const SizedBox(height: 12),
          const Text('保存后会重新连接。已绑定手机可在局域网刷新，或重新扫码获取新地址。'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: save, child: const Text('保存')),
    ],
  );
}

String? modelField(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

final _toolEntryStyle =
    OutlinedButton.styleFrom(
      foregroundColor: _irisInk,
      backgroundColor: _irisTint,
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? const BorderSide(color: _iris, width: 2)
            : const BorderSide(color: _irisBorder),
      ),
    );

String toolName(String? id) => switch (id) {
  'codex' => 'Codex',
  'opencode' => 'OpenCode',
  'deepseek-harness' => 'DeepSeek Harness',
  'claude-code' || 'claudecode' => 'Claude Code',
  _ => id ?? '未知工具',
};
String stateName(dynamic state) => switch (state) {
  'ready' => '可用',
  'empty' => '暂无会话',
  'unavailable' => '暂不可用',
  'auth' => '认证失败',
  'indexing' => '读取中',
  'disabled' => '已停用',
  _ => '等待检测',
};

extension Management on _Desk {
  String toolSource(Json tool) =>
      (tool['url'] ??
              tool['home'] ??
              switch (tool['id']) {
                'opencode' => '本机 OpenCode API',
                'deepseek-harness' => '本机 DeepSeek Harness 数据目录',
                'codex' => '本机 Codex 数据目录',
                _ => '本机数据源',
              })
          .toString();

  String toolScope(Json tool) => tool['projectIds'] is List
      ? '共享 ${(tool['projectIds'] as List).length} 个项目或工作区'
      : '沿用共享项目范围';

  Widget toolGrid(BuildContext c) {
    if (tools.isEmpty) return boxText('尚未添加工具。');
    return LayoutBuilder(
      builder: (ctx, box) {
        final width = box.maxWidth > 620
            ? (box.maxWidth - 16) / 2
            : box.maxWidth;
        return Wrap(
          spacing: 16,
          runSpacing: 12,
          children: tools.map((t) {
            final id = t['id'] as String, enabled = t['enabled'] == true;
            final status = enabled
                ? (device['sourceStatus'] as Json? ?? {})[id]
                : 'disabled';
            return SizedBox(
              width: width,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: canEdit ? () => editTool(c, original: t) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!minimal)
                        Container(
                          height: (width * .48).clamp(148.0, 208.0).toDouble(),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xfffaf9fb), _irisTint],
                            ),
                          ),
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                          child: DesktopToolPortrait(toolId: id),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(15),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  toolLabel(id, size: 18),
                                  Text(
                                    enabled
                                        ? '已启用 · ${stateName(status)}'
                                        : '已停用',
                                  ),
                                  Text(
                                    toolSource(t),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(toolScope(t)),
                                ],
                              ),
                            ),
                            if (canEdit)
                              TextButton(
                                onPressed: () => editTool(c, original: t),
                                child: const Text('配置'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget toolLabel(String id, {required double size}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DesktopToolMark(toolId: id, minimal: minimal),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          toolName(id),
          style: TextStyle(fontSize: size, fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );

  List<Widget> toolPage(BuildContext c) => [
    Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.icon(
        onPressed: canEdit ? () => editTool(c) : null,
        icon: const Icon(Icons.add),
        label: const Text('添加工具'),
      ),
    ),
    if (tools.isEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: boxText('添加工具后，可以选择要共享的项目或工作区。'),
      ),
    for (final t in tools)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 190,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      toolLabel(t['id'] as String, size: 19),
                      Text(
                        toolSource(t),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
                      Text(
                        t['enabled'] == true
                            ? '已启用 · ${stateName((device['sourceStatus'] as Json?)?[t['id']])}'
                            : '已停用',
                      ),
                      Text(
                        toolScope(t),
                        style: Theme.of(c).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: canEdit ? () => editTool(c, original: t) : null,
                  child: const Text('配置'),
                ),
                TextButton(
                  onPressed: canEdit ? () => testTool(t) : null,
                  child: const Text('测试连接'),
                ),
                TextButton(
                  onPressed: canEdit
                      ? () => saveTools(
                          tools
                              .map(
                                (a) => a['id'] == t['id']
                                    ? {...a, 'enabled': a['enabled'] != true}
                                    : a,
                              )
                              .toList(),
                        )
                      : null,
                  child: Text(t['enabled'] == true ? '停用' : '启用'),
                ),
                IconButton(
                  tooltip: '移除 ${toolName(t['id'])}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: canEdit
                      ? () async {
                          if (await confirm(
                            c,
                            '移除 ${toolName(t['id'])}？',
                            '手机将停止显示这个工具。',
                          )) {
                            await saveTools(
                              tools.where((a) => a['id'] != t['id']).toList(),
                            );
                          }
                        }
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    group(
      '共享项目',
      action: TextButton.icon(
        onPressed: canEdit ? () => action('addProject') : null,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: const Text('添加目录'),
      ),
    ),
    if (roots.isEmpty) boxText('还没有共享目录。选择项目后，手机可以查看其中的会话。'),
    for (final p in roots)
      Card(
        child: ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(
            p.split(RegExp(r'[/\\]')).where((x) => x.isNotEmpty).lastOrNull ??
                p,
          ),
          subtitle: Text(p),
          trailing: IconButton(
            tooltip: '移除共享目录',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: canEdit
                ? () async {
                    if (await confirm(c, '停止共享这个目录？', p))
                      await action('removeProject', {'path': p});
                  }
                : null,
          ),
        ),
      ),
  ];
  Future<bool> confirm(
    BuildContext c,
    String title,
    String message, {
    String accept = '确认',
  }) async =>
      await showDialog<bool>(
        context: c,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(accept),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> saveTools(List<Json> updated, {Json? auth}) => action('tools', {
    'tools': updated,
    'revision': info['revision'],
    if (auth != null) 'auth': auth,
  });
  Future<void> testTool(Json t) async {
    try {
      final status = await bridge.call('test', {
        'tool': t['id'],
        'url': t['url'],
        'home': t['home'],
      });
      announce('${toolName(t['id'])} · ${stateName(status)}');
    } catch (e) {
      announce(clean(e));
    }
  }

  Future<void> editTool(BuildContext c, {Json? original}) async {
    if (busy) return;
    update(() => busy = true);
    try {
      final updated = await showDialog<Json>(
        context: c,
        builder: (_) => ToolSetup(
          bridge: bridge,
          configured: tools,
          original: original,
          revision: info['revision'],
        ),
      );
      if (updated != null) {
        update(() {
          info = updated;
          error = null;
        });
      }
    } finally {
      update(() => busy = false);
      unawaited(tick());
    }
  }

  List<Widget> settingsPage(BuildContext c) => [
    ...phoneSettings(c),
    group('外观'),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 18,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('界面主题'),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.eco_outlined),
                  label: Text('萌主题'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.contrast),
                  label: Text('极简黑白'),
                ),
              ],
              selected: {minimal},
              onSelectionChanged: (v) async {
                final next = v.first;
                try {
                  await bridge.call('theme', {'minimal': next});
                  update(() => minimal = next);
                } catch (e) {
                  announce(clean(e));
                }
              },
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 8),
    Card(
      child: AppIconSetting(
        channel: channel,
        scope: '窗口、系统托盘和品牌区',
        onChanged: (value) {
          if (value != darkIcon) update(() => darkIcon = value);
        },
      ),
    ),
    group('连接与服务'),
    Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.lan_outlined),
            title: const Text('同一网络连接'),
            subtitle: Text(
              '${networkLabel(rows(info['adapters']).where((a) => a['ip'] == info['ip']).firstOrNull ?? {'ip': info['ip']})}\n'
              '手机和电脑连接同一路由器时使用。通常沿用当前选择，有多个网络或连不上时再调整。',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: canEdit
                ? () async {
                    final picked = await showDialog<Json>(
                      context: c,
                      builder: (ctx) => SimpleDialog(
                        title: const Text('选择同一网络连接'),
                        children: [
                          for (final a in rows(info['adapters']))
                            SimpleDialogOption(
                              onPressed: () => Navigator.pop(ctx, a),
                              child: Text(
                                '${a['ip'] == info['ip'] ? '当前 · ' : ''}${networkLabel(a)}',
                              ),
                            ),
                        ],
                      ),
                    );
                    if (picked != null)
                      await action('lan', {'ip': picked['ip']});
                  }
                : null,
          ),
          ExpansionTile(
            leading: const Icon(Icons.tune),
            title: const Text('高级连接设置'),
            children: [
              ListTile(
                leading: const Icon(Icons.alt_route),
                title: const Text('远程中继'),
                subtitle: Text(modelField(info['relayUrl']) ?? 'Iroh 官方中继（默认）'),
                onTap: canEdit
                    ? () async {
                        final url = await showDialog<String>(
                          context: c,
                          builder: (_) => _RelayDialog(
                            current: modelField(info['relayUrl']) ?? '',
                          ),
                        );
                        if (url != null) await action('relay', {'url': url});
                      }
                    : null,
              ),
            ],
          ),
        ],
      ),
    ),
    group('关于'),
    Card(
      child: ListTile(
        leading: const Icon(Icons.info_outline),
        title: const Text('关于三叶窗'),
        subtitle: const Text('版本 $_desktopVersion · 作者、版权与开源许可'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => nav.currentState!.push(
          MaterialPageRoute(
            builder: (ctx) => CloverAboutPage(
              version: _desktopVersion,
              buildNumber: _desktopBuild,
              onOpenExternal: (uri) async =>
                  await channel.invokeMethod<bool>('open', uri.toString()) ??
                  false,
              onOpenPlatformNotices: () => showNotices(ctx),
            ),
          ),
        ),
      ),
    ),
    const SizedBox(height: 18),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        icon: const Icon(Icons.exit_to_app),
        label: const Text('退出三叶窗'),
        onPressed: () async {
          if (await confirm(c, '退出三叶窗？', '此电脑的监控服务会停止。')) {
            timer?.cancel();
            await bridge.close();
            await channel.invokeMethod('exit');
          }
        },
      ),
    ),
  ];
  void showNotices(BuildContext c) {
    final root = File(Platform.resolvedExecutable).parent;
    nav.currentState!.push(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: const Text('Windows 第三方许可')),
          body: FutureBuilder<List<File>>(
            future: () async {
              final files = <File>[];
              final directory = Directory('${root.path}/notices');
              if (await directory.exists()) {
                await for (final e in directory.list(
                  recursive: true,
                  followLinks: false,
                )) {
                  if (e is File && e.lengthSync() < 4 * 1024 * 1024)
                    files.add(e);
                }
              }
              final engine = File('${root.path}/license.windows_flutter.md');
              if (await engine.exists()) files.add(engine);
              return files..sort((a, b) => a.path.compareTo(b.path));
            }(),
            builder: (ctx, snapshot) {
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              return ListView(
                children: [
                  ListTile(
                    title: const Text('Flutter 与 Dart 依赖'),
                    onTap: () =>
                        showLicensePage(context: ctx, applicationName: '三叶窗'),
                  ),
                  for (final f in snapshot.data!)
                    ListTile(
                      title: Text(f.path.substring(root.path.length + 1)),
                      onTap: () => nav.currentState!.push(
                        MaterialPageRoute(
                          builder: (ctx) => Scaffold(
                            appBar: AppBar(
                              title: Text(f.uri.pathSegments.last),
                            ),
                            body: FutureBuilder<String>(
                              future: f.readAsString(encoding: utf8),
                              builder: (ctx, data) => SingleChildScrollView(
                                padding: const EdgeInsets.all(20),
                                child: SelectableText(
                                  data.data ??
                                      (data.hasError ? '无法读取该许可文件。' : '正在读取…'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FollowupPairingDialog extends StatefulWidget {
  const _FollowupPairingDialog({
    required this.bridge,
    required this.phoneId,
    required this.name,
  });

  final DesktopBridge bridge;
  final String phoneId, name;

  @override
  State<_FollowupPairingDialog> createState() => _FollowupPairingDialogState();
}

class _FollowupPairingDialogState extends State<_FollowupPairingDialog> {
  String? _code, _message;
  DateTime? _expiresAt;
  Timer? _expiry;
  bool _loading = false;

  Future<void> _generate() async {
    _expiry?.cancel();
    setState(() {
      _loading = true;
      _code = null;
      _expiresAt = null;
      _message = null;
    });
    final Json? result;
    try {
      result =
          await widget.bridge.call('createFollowupPairingCode', {
                'phoneId': widget.phoneId,
              })
              as Json?;
    } catch (_) {
      if (mounted) _finish('无法生成授权码，请确认本机服务已启动后重试。');
      return;
    }
    if (!mounted) return;
    final code = result?['code'];
    final rawExpiry = result?['expiresAt'];
    final expiresAt = rawExpiry is String ? DateTime.tryParse(rawExpiry) : null;
    if (code is! String ||
        !RegExp(r'^[0-9]{6}$').hasMatch(code) ||
        expiresAt == null) {
      _finish(switch (result?['error']) {
        'no_paired_device' => '这份手机绑定已不存在。',
        'followup_unavailable' => '请先启用 Codex 并共享至少一个项目。',
        'service_not_ready' => '请先启动本机服务。',
        'request_timeout' => '生成授权码超时，请重试。',
        _ => '无法生成授权码，请重试。',
      });
      return;
    }
    final remaining = expiresAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _finish('授权码已过期，请重新生成。');
      return;
    }
    setState(() {
      _loading = false;
      _code = code;
      _expiresAt = expiresAt.toLocal();
    });
    _expiry = Timer(remaining, () {
      setState(() {
        _code = null;
        _expiresAt = null;
        _message = '授权码已过期，请重新生成。';
      });
    });
  }

  void _finish(String message) => setState(() {
    _loading = false;
    _message = message;
  });

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = _code, expiresAt = _expiresAt, message = _message;
    final expiryTime = expiresAt == null
        ? null
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(expiresAt),
            alwaysUse24HourFormat: true,
          );
    return AlertDialog(
      title: Text('授权 ${widget.name} 提交任务'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '输入六位码后，这台手机可通过同一网络或 USB 向原 Codex 会话提交任务，并沿用该会话的工具权限。纯文字追问权限可在手机菜单中单独设置。',
            ),
            const SizedBox(height: 8),
            const Text('手机通过局域网或 USB 连接这台电脑后，在 Codex 会话中点「输入授权码」。'),
            const SizedBox(height: 8),
            const Text('授权码绑定到这份配对，五分钟内可用一次。'),
            if (_loading) ...[
              const SizedBox(height: 16),
              const Text('正在生成授权码…'),
            ],
            if (code != null && expiryTime != null) ...[
              const SizedBox(height: 16),
              SelectableText(
                code,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              Text('有效至 $expiryTime（本机时间）'),
            ],
            if (message != null) ...[
              const SizedBox(height: 16),
              Semantics(liveRegion: true, child: Text(message)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: _loading ? null : _generate,
          child: Text(code == null ? '生成授权码' : '重新生成'),
        ),
      ],
    );
  }
}
