part of 'main.dart';

const _builtInSources = <Json>[
  {'id': 'codex', 'name': 'Codex', 'kind': 'directory'},
  {'id': 'opencode', 'name': 'OpenCode', 'kind': 'api'},
  {'id': 'deepseek-harness', 'name': 'DeepSeek Harness', 'kind': 'directory'},
];

class ToolSetup extends StatefulWidget {
  const ToolSetup({
    super.key,
    required this.bridge,
    required this.configured,
    required this.revision,
    this.original,
  });
  final DesktopBridge bridge;
  final List<Json> configured;
  final String revision;
  final Json? original;
  @override
  State<ToolSetup> createState() => _SetupState();
}

class _SetupState extends State<ToolSetup> {
  List<Json> catalog = _builtInSources;
  Json? chosen, original, preview;
  int step = 0;
  bool working = false, credentials = false, scopeInitialized = false;
  String? problem;
  Set<String> selected = {};
  final location = TextEditingController(),
      user = TextEditingController(text: 'opencode'),
      password = TextEditingController();
  bool get api => chosen?['kind'] == 'api';
  String get id => chosen!['id'];
  String get defaultPath =>
      (chosen?['home'] ??
              chosen?['url'] ??
              (api ? 'http://127.0.0.1:4096' : ''))
          .toString();
  Json? get auth => api && credentials
      ? {
          'url': location.text.trim(),
          'username': user.text,
          'password': password.text,
        }
      : null;
  Json get entry => {
    'id': id,
    'enabled': original?['enabled'] ?? true,
    if (api)
      'url': location.text.trim()
    else if (location.text.trim().isNotEmpty)
      'home': location.text.trim(),
  };
  List<Json> get projects {
    if (preview?['projectMode'] == 'workspaces')
      return rows(preview?['projects']);
    final items = <String, Json>{};
    for (final item in [
      ...rows(preview?['sharedProjects']),
      ...rows(preview?['projects']),
    ]) {
      if (item['id'] is String) items[item['id']] = item;
    }
    return items.values.toList();
  }

  Set<String> get shared =>
      rows(preview?['sharedProjects']).map((p) => p['id'] as String).toSet();
  @override
  void initState() {
    super.initState();
    unawaited(discover());
  }

  @override
  void dispose() {
    location.dispose();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> discover() async {
    setState(() {
      working = true;
      problem = null;
    });
    try {
      final data = await widget.bridge.call('discover') as Json;
      final found = rows(data['tools']);
      // Retain manual setup if only some sources can be discovered.
      final map = {for (final s in _builtInSources) s['id']: Json.from(s)};
      for (final s in found) {
        if (s['id'] is String) map[s['id']] = {...?map[s['id']], ...s};
      }
      if (mounted) setState(() => catalog = map.values.toList());
    } catch (e) {
      if (mounted) setState(() => problem = '自动发现暂时不可用，可以手动选择来源。');
    } finally {
      if (mounted) {
        setState(() => working = false);
        if (widget.original != null && chosen == null)
          choose(catalog.firstWhere((t) => t['id'] == widget.original!['id']));
      }
    }
  }

  void choose(Json source) {
    final prior = widget.configured
        .where((t) => t['id'] == source['id'])
        .firstOrNull;
    setState(() {
      chosen = source;
      original = prior;
      preview = null;
      scopeInitialized = false;
      credentials = false;
      user.text = 'opencode';
      password.clear();
      problem = null;
      step = 1;
      location.text =
          (prior?['home'] ?? prior?['url'] ?? (api ? defaultPath : ''))
              .toString();
    });
  }

  String? validation() {
    final v = location.text.trim();
    if (!api) {
      if (v.isNotEmpty && !RegExp(r'^[A-Za-z]:[\\/]').hasMatch(v))
        return '请输入本机绝对目录，或留空使用默认位置。';
      return null;
    }
    final u = Uri.tryParse(v);
    if (u == null ||
        u.scheme != 'http' ||
        !['127.0.0.1', '::1'].contains(u.host) ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/') ||
        u.port < 1 ||
        u.port > 65535)
      return '请输入本机回环 HTTP 地址，例如 http://127.0.0.1:4096。';
    return null;
  }

  void changed() {
    setState(() {
      preview = null;
      problem = null;
      scopeInitialized = false;
    });
  }

  Future<void> inspect() async {
    final invalid = validation();
    if (invalid != null) {
      setState(() => problem = invalid);
      return;
    }
    setState(() {
      working = true;
      problem = null;
    });
    try {
      final result =
          await widget.bridge.call('preview', {
                'tool': entry,
                'summaryOnly': true,
                if (auth != null) 'auth': auth,
              })
              as Json;
      if (!mounted) return;
      setState(() {
        preview = result;
        if (!scopeInitialized) {
          final all = projects.map((p) => p['id']).toSet();
          final changedGroups =
              result['projectMode'] == 'workspaces' &&
              (original?['projectMode'] != 'workspaces' ||
                  (original?['home'] ?? '') != (entry['home'] ?? ''));
          selected = changedGroups
              ? <String>{}
              : original?['projectIds'] is List
              ? (original!['projectIds'] as List)
                    .whereType<String>()
                    .where(all.contains)
                    .toSet()
              : original == null
              ? <String>{}
              : shared;
          scopeInitialized = true;
        }
      });
    } catch (e) {
      if (mounted)
        setState(() => problem = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> save() async {
    if (preview == null) return;
    setState(() {
      working = true;
      problem = null;
    });
    try {
      final updated = await widget.bridge.call('configureTool', {
        'tool': {...entry, 'projectIds': selected.toList()..sort()},
        'revision': widget.revision,
        if (auth != null) 'auth': auth,
      });
      if (mounted) Navigator.pop(context, updated);
    } catch (e) {
      if (mounted)
        setState(() => problem = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  List<Widget> catalogView() => [
    for (final source in catalog)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          source['kind'] == 'api' ? Icons.lan_outlined : Icons.folder_outlined,
        ),
        title: Text(source['name'] ?? toolName(source['id'])),
        subtitle: Text(
          [
            switch (source['status']) {
              'found' => '本机已发现',
              'missing' => '默认位置未发现',
              'manual' => '可手动配置',
              _ => '可手动配置',
            },
            if (widget.configured.any((t) => t['id'] == source['id'])) '已添加',
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: working ? null : () => choose(source),
      ),
  ];
  List<Widget> previewView() {
    final known = rows(preview?['projects']);
    final count = preview?['sessionCount'] ?? 0;
    final ungrouped = known.where((p) => p['kind'] == 'ungrouped').firstOrNull;
    final projectCount = known.where((p) => p['kind'] != 'ungrouped').length;
    return [
      Text(
        chosen!['name'] ?? toolName(id),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 14),
      TextField(
        enabled: !working,
        controller: location,
        onChanged: (_) => changed(),
        decoration: InputDecoration(
          labelText: api ? '本机 API 地址' : '数据目录（可选）',
          hintText: defaultPath.isEmpty || original?['home'] != null
              ? '默认数据目录'
              : defaultPath,
          helperText: api
              ? '仅连接本机回环 HTTP 地址。'
              : (defaultPath.isEmpty || original?['home'] != null
                    ? '留空使用工具的默认位置。'
                    : '默认位置：$defaultPath'),
          suffixIcon: api
              ? null
              : IconButton(
                  tooltip: '浏览数据目录',
                  icon: const Icon(Icons.folder_open),
                  onPressed: working
                      ? null
                      : () async {
                          final path = await widget.bridge.call('pickHome');
                          if (path is String && mounted) {
                            location.text = path;
                            changed();
                          }
                        },
                ),
        ),
      ),
      if (api) ...[
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('设置本机认证'),
          value: credentials,
          onChanged: working
              ? null
              : (v) {
                  credentials = v!;
                  changed();
                },
        ),
        if (credentials) ...[
          TextField(
            enabled: !working,
            controller: user,
            decoration: const InputDecoration(labelText: '用户名'),
            onChanged: (_) => changed(),
          ),
          TextField(
            enabled: !working,
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(labelText: '密码'),
            onChanged: (_) => changed(),
          ),
        ],
      ],
      const SizedBox(height: 14),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: working ? null : inspect,
          icon: const Icon(Icons.search),
          label: Text(preview == null ? '检测来源' : '重新检测'),
        ),
      ),
      if (preview != null) ...[
        const Divider(height: 28),
        Text(
          '${stateName(preview!['status'])} · $projectCount 个项目 · $count 个会话'
          '${ungrouped == null ? '' : '（${ungrouped['sessionCount']} 个未分组）'}',
        ),
      ],
    ];
  }

  List<Widget> scopeView() => [
    Text('选择允许 ${toolName(id)} 在手机上显示的项目。'),
    if (projects.isEmpty)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Text('尚未发现项目。可以先保存工具，稍后添加共享目录并在这里勾选。'),
      ),
    for (final p in projects)
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: selected.contains(p['id']),
        title: Text(p['name'] ?? p['root']),
        subtitle: Text(
          p['kind'] == 'ungrouped'
              ? 'DeepSeek Harness 未归入工作区的会话'
              : p['kind'] == 'workspace'
              ? '${p['root']} · ${p['sessionCount']} 个会话'
              : '${p['root']}${shared.contains(p['id']) ? ' · 已共享' : ''}',
        ),
        onChanged: working
            ? null
            : (v) => setState(() {
                v == true ? selected.add(p['id']) : selected.remove(p['id']);
              }),
      ),
    if (projects.isNotEmpty)
      Text(
        '已选择 ${selected.length} 个项目',
        style: Theme.of(context).textTheme.bodySmall,
      ),
  ];
  @override
  Widget build(BuildContext c) => AlertDialog(
    title: Text(['选择工具', '预览来源', '共享项目'][step]),
    content: SizedBox(
      width: 535,
      height: 400,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (working) const LinearProgressIndicator(),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                problem!,
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
            ),
          Expanded(
            child: ListView(
              key: ValueKey(step),
              children: switch (step) {
                0 => catalogView(),
                1 => previewView(),
                _ => scopeView(),
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: working ? null : () => Navigator.pop(c),
        child: const Text('取消'),
      ),
      if (step > 0)
        TextButton(
          onPressed: working
              ? null
              : () => setState(() {
                  step--;
                  problem = null;
                }),
          child: const Text('上一步'),
        ),
      if (step == 0)
        TextButton(
          onPressed: working ? null : discover,
          child: const Text('重新发现'),
        ),
      if (step == 1)
        FilledButton(
          onPressed: working || preview == null
              ? null
              : () => setState(() => step = 2),
          child: const Text('选择共享项目'),
        ),
      if (step == 2)
        FilledButton(onPressed: working ? null : save, child: const Text('保存')),
    ],
  );
}
