part of 'main.dart';

class _RelayDialog extends StatefulWidget {
  const _RelayDialog({required this.current, required this.bridge});
  final DesktopBridge bridge;
  final String current;
  @override
  State<_RelayDialog> createState() => _RelayDialogState();
}

class _RelayDialogState extends State<_RelayDialog> {
  late bool custom = widget.current.isNotEmpty;
  late String address = widget.current;
  bool invalidAddress = false;
  String Function(DesktopStrings)? result;
  bool testing = false;

  String? origin() {
    if (!custom) {
      return '';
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
      setState(() => invalidAddress = true);
      return null;
    }
    return value;
  }

  void save() {
    final value = origin();
    if (value != null) Navigator.pop(context, value);
  }

  Future<void> testRelay() async {
    final value = origin();
    if (value == null) return;
    setState(() {
      testing = true;
      invalidAddress = false;
      result = null;
    });
    try {
      final response = await widget.bridge.call('testRelay', {'url': value});
      if (!mounted) return;
      setState(
        () => result = (l) => response is Json && response['ok'] == true
            ? l.relayResponse(response['host'])
            : l.relayFailed,
      );
    } catch (_) {
      if (mounted) setState(() => result = (l) => l.relayTestFailed);
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(l.relayTitle),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(l.officialIroh)),
              ButtonSegment(value: true, label: Text(l.customIroh)),
            ],
            selected: {custom},
            onSelectionChanged: testing
                ? null
                : (s) => setState(() {
                    custom = s.first;
                    invalidAddress = false;
                    result = null;
                  }),
          ),
          const SizedBox(height: 16),
          if (custom)
            TextFormField(
              initialValue: address,
              autofocus: true,
              enabled: !testing,
              onChanged: (v) => setState(() {
                address = v;
                invalidAddress = false;
                result = null;
              }),
              onFieldSubmitted: (_) {
                if (!testing) save();
              },
              decoration: InputDecoration(
                labelText: l.relayAddress,
                hintText: 'https://relay.example.com',
                errorMaxLines: 3,
                errorText: invalidAddress ? l.httpsDomain : null,
              ),
            ),
          const SizedBox(height: 12),
          Text(l.relayReconnect),
          if (result != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(result!(l), key: const ValueKey('relayTestResult')),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(l.cancel),
      ),
      OutlinedButton(
        onPressed: testing ? null : testRelay,
        child: Text(testing ? l.testing : l.testConnection),
      ),
      FilledButton(onPressed: testing ? null : save, child: Text(l.save)),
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

extension _ToolNames on DesktopStrings {
  String toolName(String? id) => switch (id) {
    'codex' => 'Codex',
    'opencode' => 'OpenCode',
    'deepseek-harness' => 'DeepSeek Harness',
    'claude-code' || 'claudecode' => 'Claude Code',
    _ => id ?? unknownTool,
  };
  String stateName(dynamic state) => switch (state) {
    'ready' => ready,
    'empty' => empty,
    'unavailable' => unavailable,
    'auth' => authFailed,
    'indexing' => indexing,
    'disabled' => disabled,
    _ => pending,
  };
}

extension Management on _Desk {
  String toolSource(Json tool) =>
      (tool['url'] ??
              tool['home'] ??
              switch (tool['id']) {
                'opencode' => l.localOpenCode,
                'deepseek-harness' => l.localDeepSeek,
                'codex' => l.localCodex,
                _ => l.localSource,
              })
          .toString();

  String toolScope(Json tool) => tool['projectIds'] is List
      ? l.scopeCount((tool['projectIds'] as List).length)
      : l.inheritScope;

  Widget toolGrid(BuildContext c) {
    if (tools.isEmpty) return boxText(l.noTools);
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
                                        ? l.enabledStatus(l.stateName(status))
                                        : l.disabled,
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
                                child: Text(l.configure),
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
          l.toolName(id),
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
        label: Text(l.addTool),
      ),
    ),
    if (tools.isEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: boxText(l.afterAdd),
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
                            ? l.enabledStatus(
                                l.stateName(
                                  (device['sourceStatus'] as Json?)?[t['id']],
                                ),
                              )
                            : l.disabled,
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
                  child: Text(l.configure),
                ),
                TextButton(
                  onPressed: canEdit ? () => testTool(t) : null,
                  child: Text(l.testConnection),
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
                  child: Text(t['enabled'] == true ? l.disable : l.enable),
                ),
                IconButton(
                  tooltip: l.removeTool(l.toolName(t['id'])),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: canEdit
                      ? () async {
                          if (await confirm(
                            c,
                            (l) => l.removeToolQuestion(l.toolName(t['id'])),
                            (l) => l.removeToolBody,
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
      l.sharedProjects,
      action: TextButton.icon(
        onPressed: canEdit
            ? () => action('addProject', {'title': l.sharedFolderTitle})
            : null,
        icon: const Icon(Icons.create_new_folder_outlined),
        label: Text(l.addFolder),
      ),
    ),
    if (roots.isEmpty) boxText(l.noFolders),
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
            tooltip: l.removeFolder,
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: canEdit
                ? () async {
                    if (await confirm(c, (l) => l.stopSharing, (_) => p))
                      await action('removeProject', {'path': p});
                  }
                : null,
          ),
        ),
      ),
  ];
  Future<bool> confirm(
    BuildContext c,
    String Function(DesktopStrings) title,
    String Function(DesktopStrings) message, {
    String Function(DesktopStrings)? accept,
  }) async =>
      await showDialog<bool>(
        context: c,
        builder: (ctx) {
          final l = DesktopStrings(Localizations.localeOf(ctx));
          return AlertDialog(
            scrollable: true,
            title: Text(title(l)),
            content: Text(message(l)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(accept?.call(l) ?? l.confirm),
              ),
            ],
          );
        },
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
      announce('${l.toolName(t['id'])} · ${l.stateName(status)}');
    } catch (e) {
      announce(l.diagnostic(clean(e)));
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

  String languageName(String value) => switch (value) {
    'zh' => '简体中文',
    'en' => 'English',
    'ja' => '日本語',
    _ => l.system,
  };

  List<Widget> settingsPage(BuildContext c) => [
    Card(
      child: ListTile(
        key: const ValueKey('desktopLanguage'),
        leading: const Icon(Icons.language),
        title: Text(l.language),
        subtitle: Text(languageName(preference)),
        trailing: const Icon(Icons.chevron_right),
        onTap: savingLanguage
            ? null
            : () async {
                final next = await showDialog<String>(
                  context: c,
                  builder: (ctx) => SimpleDialog(
                    title: Text(l.language),
                    children: [
                      for (final value in const ['system', 'zh', 'en', 'ja'])
                        ListTile(
                          title: Text(languageName(value)),
                          selected: preference == value,
                          trailing: preference == value
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(ctx, value),
                        ),
                    ],
                  ),
                );
                if (next != null && mounted) await chooseLanguage(next);
              },
      ),
    ),
    ...phoneSettings(c),
    group(l.appearance),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 18,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l.theme),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.eco_outlined),
                  label: Text(l.playful),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.contrast),
                  label: Text(l.minimal),
                ),
              ],
              selected: {minimal},
              onSelectionChanged: (v) async {
                final next = v.first;
                try {
                  await bridge.call('theme', {'minimal': next});
                  update(() => minimal = next);
                } catch (e) {
                  announce(l.diagnostic(clean(e)));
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
        scope: l.iconScope,
        onChanged: (value) {
          if (value != darkIcon) update(() => darkIcon = value);
        },
      ),
    ),
    group(l.connections),
    Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.lan_outlined),
            title: Text(l.lan),
            subtitle: Text(
              lanAddresses.isEmpty
                  ? l.noLanAddress
                  : lanAddresses.join('  ·  '),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.alt_route),
            title: Text(l.remote),
            subtitle: Text(remoteStatus),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: Text(l.relaySettings),
            subtitle: Text(
              "${modelField(info['relayUrl']) ?? l.defaultRelay}\n"
              "${l.relayExplanation}",
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: canEdit
                ? () async {
                    final url = await showDialog<String>(
                      context: c,
                      builder: (_) => _RelayDialog(
                        bridge: bridge,
                        current: modelField(info['relayUrl']) ?? '',
                      ),
                    );
                    if (url != null) await action('relay', {'url': url});
                  }
                : null,
          ),
        ],
      ),
    ),
    group(l.about),
    Card(
      child: ListTile(
        leading: const Icon(Icons.info_outline),
        title: Text(l.aboutApp),
        subtitle: Text(l.aboutVersion(_desktopVersion)),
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
        label: Text(l.exitApp),
        onPressed: () async {
          if (await confirm(c, (l) => l.exitQuestion, (l) => l.exitBody)) {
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
          appBar: AppBar(title: Text(l.notices)),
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
              if (snapshot.hasError)
                return Center(child: Text(l.licenseFailed));
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              return ListView(
                children: [
                  ListTile(
                    title: Text(l.dependencies),
                    onTap: () =>
                        showLicensePage(context: ctx, applicationName: l.brand),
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
                                      (data.hasError
                                          ? l.licenseFailed
                                          : l.loading),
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
