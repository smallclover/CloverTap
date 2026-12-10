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

extension _ToolNames on DesktopStrings {
  String toolName(String? id) => switch (id) {
    'codex' => 'Codex',
    'opencode' => 'OpenCode',
    'deepseek-harness' => 'DeepSeek Harness',
    'qoder' => 'Qoder',
    'workbuddy' => 'WorkBuddy',
    'antigravity' => 'Google Antigravity',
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

  String cardModelDescription(ToolCardModel? model) {
    final label = model?.label(locale);
    String localize(String zh, String en, String ja) =>
        switch (locale.languageCode) {
          'zh' => zh,
          'ja' => ja,
          _ => en,
        };
    if (model == null || label == null) {
      return localize('模型未报告', 'Model not reported', 'モデル情報なし');
    }
    final source = switch (model.source) {
      ToolCardModelSource.active =>
        model.isSelection || model.isAuto
            ? localize('活动会话选中', 'Selected in active session', '実行中のセッションで選択')
            : model.isReported
            ? localize('活动会话使用', 'Used in active session', '実行中のセッションで使用')
            : localize('活动会话记录', 'Active session record', '実行中のセッションの記録'),
      ToolCardModelSource.recent =>
        model.isSelection || model.isAuto
            ? localize('最近会话选中', 'Selected in recent session', '最近のセッションで選択')
            : model.isReported
            ? localize('最近使用', 'Last used model', '最後に使用したモデル')
            : localize('最近会话记录', 'Recent session record', '最近のセッションの記録'),
      ToolCardModelSource.configured => localize(
        '新会话默认',
        'Default for new sessions',
        '新規セッションの既定モデル',
      ),
    };
    final actual = model.actualLabel(locale);
    final name = actual != null
        ? '$label ($actual)'
        : model.isAuto
        ? '$label · ${localize('实际回复模型未知', 'Reply model unknown', '応答モデル不明')}'
        : label;
    return '$name · $source';
  }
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
      : tool['projectMode'] == 'discovered' ||
            tool['projectMode'] == 'workspaces'
      ? l.shareAllProjectOption
      : l.inheritScope;

  String toolStatus(Json tool) {
    if (tool['enabled'] != true) return 'disabled';
    return (device['sourceStatus'] as Json?)?[tool['id']]?.toString() ?? '';
  }

  ToolCardModel? toolModel(Json tool) => tool['enabled'] == true
      ? ToolCardModel.parse((device['toolModels'] as Json?)?[tool['id']])
      : null;

  Widget toolDescription(BuildContext c, Json tool) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        l.toolName(tool['id']),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      Text(
        l.cardModelDescription(toolModel(tool)),
        style: Theme.of(c).textTheme.bodySmall,
      ),
      Text(
        toolSource(tool),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(c).textTheme.bodySmall,
      ),
      Text(toolScope(tool), style: Theme.of(c).textTheme.bodySmall),
    ],
  );

  Widget overviewTool(BuildContext c, Json tool) {
    final status = toolStatus(tool);
    final indicator = _StatusDot(
      l.stateName(status),
      positive: status == 'ready',
    );
    final description = toolDescription(c, tool);
    return InkWell(
      onTap: canEdit ? () => editTool(c, original: tool) : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
        child: LayoutBuilder(
          builder: (context, box) {
            final stacked =
                box.maxWidth < MediaQuery.textScalerOf(context).scale(305);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _RowMark(DesktopToolMark(toolId: tool['id'], minimal: minimal)),
                const SizedBox(width: 11),
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            description,
                            const SizedBox(height: 4),
                            indicator,
                          ],
                        )
                      : description,
                ),
                if (!stacked) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 105),
                    child: indicator,
                  ),
                  if (canEdit) const Icon(Icons.chevron_right, size: 17),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget toolManagementRow(
    BuildContext c,
    Json tool, {
    required bool iconsOnly,
  }) {
    final id = tool['id'] as String;
    final status = toolStatus(tool);
    final description = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RowMark(
          DesktopToolMark(toolId: id, minimal: minimal),
          key: const ValueKey('desktop-managed-mark'),
        ),
        const SizedBox(width: _managedMarkGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              toolDescription(c, tool),
              const SizedBox(height: 4),
              _StatusDot(l.stateName(status), positive: status == 'ready'),
            ],
          ),
        ),
      ],
    );
    final controls = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton(
          onPressed: canEdit ? () => editTool(c, original: tool) : null,
          child: Text(l.configure),
        ),
        TextButton(
          onPressed: canEdit ? () => testTool(tool) : null,
          child: Text(l.testConnection),
        ),
        TextButton(
          onPressed: canEdit
              ? () => saveTools([
                  for (final current in tools)
                    if (current['id'] == id)
                      {...current, 'enabled': current['enabled'] != true}
                    else
                      current,
                ])
              : null,
          child: Text(tool['enabled'] == true ? l.disable : l.enable),
        ),
        IconButton(
          tooltip: l.removeTool(l.toolName(id)),
          icon: const Icon(Icons.delete_outline, size: 18),
          onPressed: canEdit
              ? () async {
                  if (await confirm(
                    c,
                    (l) => l.removeToolQuestion(l.toolName(id)),
                    (l) => l.removeToolBody,
                  )) {
                    await saveTools(
                      tools.where((item) => item['id'] != id).toList(),
                    );
                  }
                }
              : null,
        ),
      ],
    );
    return Padding(
      key: ValueKey(('desktop-tool', id)),
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          description,
          const SizedBox(height: 9),
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: iconsOnly ? 0 : _RowMark.size + _managedMarkGap,
            ),
            child: controls,
          ),
        ],
      ),
    );
  }

  List<Widget> toolPage(BuildContext c, {required bool iconsOnly}) => [
    if (tools.isEmpty)
      boxText(l.afterAdd)
    else
      _RowList(
        key: const ValueKey('desktop-tools-list'),
        horizontalInset: _managedCardInset,
        children: [
          for (final tool in tools)
            toolManagementRow(c, tool, iconsOnly: iconsOnly),
        ],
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
    if (roots.isEmpty)
      boxText(l.noFolders)
    else
      _RowList(
        key: const ValueKey('desktop-shared-projects-list'),
        horizontalInset: _managedCardInset,
        children: [
          for (final p in roots)
            ListTile(
              contentPadding: EdgeInsets.zero,
              horizontalTitleGap: _managedMarkGap,
              minLeadingWidth: _RowMark.size,
              leading: const _RowMark(Icon(Icons.folder_outlined, size: 18)),
              title: Text(
                p
                        .split(RegExp(r'[/\\]'))
                        .where((x) => x.isNotEmpty)
                        .lastOrNull ??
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
        ],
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
        animationStyle: dialogAnimation,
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
        animationStyle: dialogAnimation,
        builder: (_) => ToolSetup(
          minimal: minimal,
          bridge: bridge,
          configured: tools,
          original: original,
          model: original == null ? null : toolModel(original),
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

  AnimationStyle? get dialogAnimation =>
      reduceMotion ? AnimationStyle.noAnimation : null;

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
                  animationStyle: dialogAnimation,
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
    group(l.appearance),
    Card(
      key: const ValueKey('desktop-appearance-card'),
      child: LayoutBuilder(
        builder: (context, box) {
          const horizontalInset = 16.0;
          const columnGap = 10.0;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final labelWidth = 114 * scale;
          final stacked =
              box.maxWidth - 2 * horizontalInset <
              labelWidth + columnGap + 340 * scale;

          Widget choiceRow(String title, Widget options) {
            final label = Text(title);
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: horizontalInset,
                vertical: 10,
              ),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, const SizedBox(height: 7), options],
                    )
                  : Row(
                      children: [
                        SizedBox(width: labelWidth, child: label),
                        const SizedBox(width: columnGap),
                        Flexible(child: options),
                      ],
                    ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              choiceRow(
                l.theme,
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.eco_outlined),
                      label: Text(l.playful),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.contrast),
                      label: Text(l.minimal),
                    ),
                  ],
                  selected: {minimal},
                  onSelectionChanged: !started || savingAppearance
                      ? null
                      : (v) async {
                          final next = v.single;
                          update(() => savingAppearance = true);
                          try {
                            await bridge.call('theme', {'minimal': next});
                            update(() => minimal = next);
                          } catch (e) {
                            announce(l.diagnostic(clean(e)));
                          } finally {
                            update(() => savingAppearance = false);
                          }
                        },
                ),
              ),
              const Divider(height: 1),
              choiceRow(
                l.colorMode,
                Wrap(
                  spacing: 7,
                  runSpacing: 5,
                  children: [
                    for (final value in _brightnesses)
                      ChoiceChip(
                        label: Text(l.brightnessName(value)),
                        selected: appearance.brightness == value,
                        onSelected: !started || savingAppearance
                            ? null
                            : (_) => saveAppearance(
                                appearance.copyWith(brightness: value),
                              ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              choiceRow(l.palette, paletteMenu(c)),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: horizontalInset,
                ),
                title: Text(l.reduceMotion),
                subtitle: Text(l.motionHint),
                value: appearance.reduce,
                onChanged: !started || savingAppearance
                    ? null
                    : (value) =>
                          saveAppearance(appearance.copyWith(reduce: value)),
              ),
              const Divider(height: 1),
              AppIconSetting(
                channel: channel,
                scope: l.iconScope,
                onChanged: (value) {
                  if (value != darkIcon) update(() => darkIcon = value);
                },
              ),
            ],
          );
        },
      ),
    ),
    group(l.connections),
    Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.power_settings_new),
            title: Text(running ? l.serviceRunning : l.serviceStopped),
            trailing: OutlinedButton(
              onPressed: canEdit
                  ? () => action(info['started'] == true ? 'stop' : 'start')
                  : null,
              child: Text(
                info['started'] == true ? l.stopService : l.startService,
              ),
            ),
          ),
          const Divider(height: 1),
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
                      animationStyle: dialogAnimation,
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
