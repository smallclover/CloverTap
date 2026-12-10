part of 'main.dart';

const _builtInSources = <Json>[
  {'id': 'codex', 'name': 'Codex', 'kind': 'directory'},
  {'id': 'opencode', 'name': 'OpenCode', 'kind': 'api'},
  {'id': 'deepseek-harness', 'name': 'DeepSeek Harness', 'kind': 'directory'},
  {'id': 'qoder', 'name': 'Qoder', 'kind': 'directory'},
  {'id': 'workbuddy', 'name': 'WorkBuddy', 'kind': 'directory'},
  {'id': 'antigravity', 'name': 'Google Antigravity', 'kind': 'directory'},
];

class ToolSetup extends StatefulWidget {
  const ToolSetup({
    super.key,
    required this.bridge,
    required this.configured,
    required this.revision,
    this.minimal = false,
    this.original,
    this.model,
  });
  final DesktopBridge bridge;
  final List<Json> configured;
  final String revision;
  final bool minimal;
  final Json? original;
  final ToolCardModel? model;
  @override
  State<ToolSetup> createState() => _SetupState();
}

class _SetupState extends State<ToolSetup> {
  List<Json> catalog = [], matches = [];
  Json? chosen, original, preview;
  int step = 0;
  bool working = false, credentials = false, scopeInitialized = false;
  bool shareAll = false, showLocation = false;
  bool allInScope = false;
  String Function(DesktopStrings)? problem;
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
    if (preview?['scopeProjects'] is List) {
      final discovered = {
        for (final item in rows(preview?['projects'])) item['id']: item,
      };
      return rows(
        preview?['scopeProjects'],
      ).map((item) => {...item, ...?discovered[item['id']]}).toList();
    }
    if (original == null ||
        original?['projectMode'] != null ||
        preview?['projectMode'] == 'workspaces') {
      return rows(preview?['projects']);
    }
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
      if (mounted) {
        setState(() {
          matches = [];
          catalog = rows(
            data['tools'],
          ).where((s) => s['status'] == 'found').toList();
        });
      }
    } catch (e) {
      if (mounted) setState(() => problem = (l) => l.discoverFailed);
    } finally {
      if (mounted) {
        setState(() => working = false);
        if (widget.original != null && chosen == null) {
          final id = widget.original!['id'];
          choose(
            catalog.where((t) => t['id'] == id).firstOrNull ??
                _builtInSources.where((t) => t['id'] == id).firstOrNull ??
                {
                  'id': id,
                  'kind': widget.original!['url'] is String
                      ? 'api'
                      : 'directory',
                },
          );
        }
      }
    }
  }

  void choose(Json source, {bool bind = false, bool limit = false}) {
    if (working) return;
    final prior = widget.configured
        .where((t) => t['id'] == source['id'])
        .firstOrNull;
    setState(() {
      chosen = source;
      original = prior;
      shareAll =
          prior == null ||
          (prior['projectMode'] != null && prior['projectIds'] == null);
      showLocation = false;
      allInScope = false;
      preview = null;
      scopeInitialized = false;
      credentials = false;
      user.text = 'opencode';
      password.clear();
      problem = null;
      step = bind ? 0 : 1;
      location.text =
          (source['status'] == 'import'
                  ? source['home']
                  : prior?['home'] ?? prior?['url'] ?? (api ? defaultPath : ''))
              .toString();
    });
    if (bind) {
      unawaited(save(all: true, autoPreview: true));
    } else {
      unawaited(inspect(limit: limit));
    }
  }

  Future<void> browseFolder() async {
    final preferred = chosen;
    setState(() {
      working = true;
      problem = null;
    });
    Json? match;
    try {
      final folder = await widget.bridge.call('pickHome', {
        'title': l.toolImportFolder,
      });
      if (!mounted || folder is! String) return;
      final result =
          await widget.bridge.call('identifyTool', {
                'folder': folder,
                if (preferred != null) 'tool': {'id': preferred['id']},
              })
              as Json;
      if (!mounted) return;
      final options = rows(result['tools']);
      final preferredMatch = options
          .where((item) => item['id'] == preferred?['id'])
          .firstOrNull;
      if (preferredMatch != null || options.length == 1) {
        match = preferredMatch ?? options.single;
      } else {
        setState(() {
          matches = options;
          problem = options.isEmpty ? (l) => l.unrecognizedToolFolder : null;
          if (options.isNotEmpty) step = 0;
        });
      }
    } catch (e) {
      if (mounted)
        setState(
          () =>
              problem = (l) =>
                  l.diagnostic(e.toString().replaceFirst('Bad state: ', '')),
        );
    } finally {
      if (mounted) setState(() => working = false);
    }
    if (mounted && match != null) choose(match);
  }

  String Function(DesktopStrings)? validation() {
    final v = location.text.trim();
    if (!api) {
      if (v.isNotEmpty && !RegExp(r'^[A-Za-z]:[\\/]').hasMatch(v))
        return (l) => l.absoluteFolder;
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
      return (l) => l.loopbackAddress;
    return null;
  }

  void changed() {
    setState(() {
      preview = null;
      problem = null;
      scopeInitialized = false;
    });
  }

  Future<void> inspect({bool limit = false}) async {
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
        if (result['status'] == 'unavailable') showLocation = true;
        if (limit && available) step = 2;
        if (!scopeInitialized) {
          final changedGroups =
              result['projectMode'] == 'workspaces' &&
              (original?['projectMode'] != 'workspaces' ||
                  (original?['home'] ?? '') != (entry['home'] ?? ''));
          selected = changedGroups
              ? <String>{}
              : original?['projectIds'] is List
              ? (original!['projectIds'] as List)
                    .whereType<String>()
                    .where(projects.map((item) => item['id']).toSet().contains)
                    .toSet()
              : original == null || shareAll
              ? <String>{}
              : shared.intersection(
                  projects
                      .map((item) => item['id'])
                      .whereType<String>()
                      .toSet(),
                );
          scopeInitialized = true;
        }
      });
    } catch (e) {
      if (mounted)
        setState(
          () =>
              problem = (l) =>
                  l.diagnostic(e.toString().replaceFirst('Bad state: ', '')),
        );
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  bool get available =>
      preview?['status'] == 'ready' || preview?['status'] == 'empty';
  bool get newScope =>
      original == null ||
      original?['projectMode'] != null ||
      preview?['scopeMode'] == 'discovered' ||
      preview?['projectMode'] == 'workspaces';

  Future<void> save({bool all = false, bool autoPreview = false}) async {
    if (working || (!autoPreview && !available)) return;
    final invalid = validation();
    if (invalid != null) {
      setState(() => problem = invalid);
      return;
    }
    setState(() {
      working = true;
      problem = null;
    });
    bool committed = false;
    try {
      final updated = await widget.bridge.call('configureTool', {
        'tool': {
          ...entry,
          if (newScope || all) 'projectMode': 'discovered',
          if (!all)
            'projectIds':
                (selected
                    .intersection(
                      projects
                          .map((item) => item['id'])
                          .whereType<String>()
                          .toSet(),
                    )
                    .toList()
                  ..sort()),
        },
        'revision': widget.revision,
        if (autoPreview) 'autoPreview': true,
        if (!autoPreview && preview?['previewToken'] is String)
          'previewToken': preview!['previewToken'],
        if (auth != null) 'auth': auth,
      });
      committed = true;
      if (mounted) {
        if (updated is Json && updated['bindingPending'] == true) {
          ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(SnackBar(content: Text(l.openCodeBindingPending)));
        }
        Navigator.pop(context, updated);
      }
    } catch (e) {
      if (mounted)
        setState(
          () =>
              problem = (l) =>
                  l.diagnostic(e.toString().replaceFirst('Bad state: ', '')),
        );
    } finally {
      if (mounted && !committed) setState(() => working = false);
    }
  }

  List<Widget> catalogView() => [
    if (!working && catalog.isEmpty && matches.isEmpty)
      Text(l.noInstalledTools),
    if (matches.length > 1) Text(l.chooseMatchingTool),
    for (final source in matches.isEmpty ? catalog : matches)
      catalogRow(source),
  ];

  Widget catalogRow(Json source) {
    final configured = widget.configured.any((t) => t['id'] == source['id']);
    final installed = source['status'] == 'found';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: DesktopToolMark(
        toolId: source['id'] as String,
        minimal: widget.minimal,
        fallbackIcon: source['kind'] == 'api'
            ? Icons.lan_outlined
            : Icons.folder_outlined,
      ),
      title: Text(source['name'] ?? l.toolName(source['id'])),
      subtitle: Text(
        configured
            ? l.added
            : installed
            ? l.catalogBindingScope
            : l.manualHistory,
      ),
      trailing: installed && !configured
          ? Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: working ? null : () => choose(source, limit: true),
                  child: Text(l.catalogSelectProjects),
                ),
                FilledButton(
                  onPressed: working ? null : () => choose(source, bind: true),
                  child: Text(l.bindAndShare),
                ),
              ],
            )
          : TextButton(
              onPressed: working ? null : () => choose(source),
              child: Text(configured ? l.manageBoundTool : l.manualHistory),
            ),
      onTap: working ? null : () => choose(source),
    );
  }

  List<Widget> previewView() {
    final known = rows(preview?['projects']);
    final count = preview?['sessionCount'] ?? 0;
    final ungrouped = known.where((p) => p['kind'] == 'ungrouped').firstOrNull;
    final projectCount = known.where((p) => p['kind'] != 'ungrouped').length;
    return [
      if (!widget.minimal && widget.original != null)
        SizedBox(
          height: 104,
          child: DesktopToolPortrait(
            modelId: widget.model?.artworkId,
            modelFamily: widget.model?.artworkFamily,
          ),
        ),
      Text(
        chosen!['name'] ?? l.toolName(id),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (!showLocation)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: working
                ? null
                : () => setState(() => showLocation = true),
            child: Text(l.changeToolLocation),
          ),
        ),
      if (showLocation) ...[
        const SizedBox(height: 14),
        if (api && !available) Text(l.openCodeServiceHelp),
        TextField(
          enabled: !working,
          controller: location,
          onChanged: (_) => changed(),
          decoration: InputDecoration(
            labelText: api ? l.apiAddress : l.optionalFolder,
            hintText: defaultPath.isEmpty || original?['home'] != null
                ? l.defaultFolder
                : defaultPath,
            helperMaxLines: 4,
            helperText: api
                ? l.loopbackHint
                : (defaultPath.isEmpty || original?['home'] != null
                      ? l.defaultHint
                      : l.defaultLocation(defaultPath)),
            suffixIcon: api
                ? null
                : IconButton(
                    tooltip: l.browseFolder,
                    icon: const Icon(Icons.folder_open),
                    onPressed: working ? null : browseFolder,
                  ),
          ),
        ),
        if (api) ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.authentication),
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
              decoration: InputDecoration(labelText: l.username),
              onChanged: (_) => changed(),
            ),
            TextField(
              enabled: !working,
              controller: password,
              obscureText: true,
              decoration: InputDecoration(labelText: l.password),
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
            label: Text(preview == null ? l.checkSource : l.recheck),
          ),
        ),
      ],
      if (preview != null) ...[
        const Divider(height: 28),
        Text(
          '${l.stateName(preview!['status'])} · ${l.projectCount(projectCount)} · ${l.sessionCount(count)}'
          '${ungrouped == null ? '' : l.ungroupedCount(ungrouped['sessionCount'])}',
        ),
        if (preview?['modelId'] is String)
          Text(
            l.previewModel(
              preview!['modelId'],
              preview!['modelSource'] == 'configured',
            ),
          ),
        if (available && shareAll) ...[
          const SizedBox(height: 12),
          Text(l.shareAllToolProjects(l.toolName(id))),
        ],
      ],
    ];
  }

  List<Widget> scopeView() => [
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(l.shareAllProjectOption),
      value: allInScope,
      onChanged: working ? null : (value) => setState(() => allInScope = value),
    ),
    Text(
      allInScope
          ? l.shareAllToolProjects(l.toolName(id))
          : l.shareSelectedToolProjects(l.toolName(id)),
    ),
    if (!allInScope && projects.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(l.noBindingProjects),
      ),
    if (!allInScope)
      for (final p in projects)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: selected.contains(p['id']),
          title: Text(
            p['unavailable'] == true
                ? l.previouslySharedProject
                : p['kind'] == 'ungrouped'
                ? l.ungrouped
                : p['name'] ?? p['root'],
          ),
          subtitle: Text(
            p['unavailable'] == true
                ? l.previouslySharedProjectHint(p['id'])
                : p['kind'] == 'ungrouped'
                ? l.ungroupedHelp
                : p['kind'] == 'workspace'
                ? '${p['root']} · ${l.sessionCount(p['sessionCount'])}'
                : shared.contains(p['id'])
                ? l.alreadyShared(p['root'])
                : p['root'],
          ),
          onChanged: working
              ? null
              : (v) => setState(() {
                  v == true ? selected.add(p['id']) : selected.remove(p['id']);
                }),
        ),
    if (!allInScope && projects.isNotEmpty)
      Text(
        l.selectedCount(selected.length),
        style: Theme.of(context).textTheme.bodySmall,
      ),
  ];
  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !working,
    child: AlertDialog(
      title: Text([l.chooseTool, l.previewSource, l.sharedProjects][step]),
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
                  problem!(l),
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
          child: Text(l.cancel),
        ),
        if (step > 0)
          TextButton(
            onPressed: working
                ? null
                : () => setState(() {
                    step--;
                    problem = null;
                  }),
            child: Text(l.back),
          ),
        if (step == 0)
          TextButton(
            onPressed: working ? null : discover,
            child: Text(l.rediscover),
          ),
        if (step == 0)
          OutlinedButton.icon(
            onPressed: working ? null : browseFolder,
            icon: const Icon(Icons.folder_open),
            label: Text(l.chooseInstallOrDataFolder),
          ),
        if (step == 1 && available)
          TextButton(
            onPressed: working ? null : () => setState(() => step = 2),
            child: Text(l.chooseProjects),
          ),
        if (step == 1 && available && shareAll)
          FilledButton(
            onPressed: working ? null : () => save(all: true),
            child: Text(original == null ? l.bindAndShare : l.save),
          ),
        if (step == 2)
          FilledButton(
            onPressed: working ? null : () => save(all: allInScope),
            child: Text(
              allInScope && original == null ? l.bindAndShare : l.save,
            ),
          ),
      ],
    ),
  );
}
