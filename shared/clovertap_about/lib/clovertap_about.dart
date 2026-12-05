import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared CloverTap information screen. The host supplies its version and
/// bundles the model catalogue using [artCatalogAsset].
class CloverAboutPage extends StatelessWidget {
  const CloverAboutPage({
    super.key,
    required this.version,
    this.buildNumber,
    this.artCatalogAsset = 'assets/models/model-art.json',
    this.onOpenExternal,
    this.onOpenPlatformNotices,
  });

  final String version;
  final String? buildNumber;
  final String artCatalogAsset;
  final Future<bool> Function(Uri)? onOpenExternal;
  final VoidCallback? onOpenPlatformNotices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final build = buildNumber?.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('关于三叶窗')),
      body: _PageBody(
        children: [
          Text(
            '三叶窗',
            style: theme.textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'CloverTap',
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            build == null || build.isEmpty
                ? '版本 $version'
                : '版本 $version · 构建 $build',
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          const Text(
            '三叶窗用于查看已共享的 Codex、OpenCode 和 DeepSeek Harness 会话。'
            '安卓端可配对电脑并查看会话，Windows 端可管理本机服务和共享目录。',
          ),
          const SizedBox(height: 24),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('版权、素材与许可'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => CloverNoticesPage(
                    version: version,
                    artCatalogAsset: artCatalogAsset,
                    onOpenExternal: onOpenExternal,
                    onOpenPlatformNotices: onOpenPlatformNotices,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared artwork credits and component licenses.
class CloverNoticesPage extends StatelessWidget {
  const CloverNoticesPage({
    super.key,
    required this.version,
    this.artCatalogAsset = 'assets/models/model-art.json',
    this.onOpenExternal,
    this.onOpenPlatformNotices,
  });

  final String version;
  final String artCatalogAsset;
  final Future<bool> Function(Uri)? onOpenExternal;
  final VoidCallback? onOpenPlatformNotices;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('版权、素材与许可')),
        body: _PageBody(
          children: [
            const _SectionTitle('软件组件许可'),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Flutter 组件许可'),
                    subtitle: const Text('离线查阅随应用打包的许可'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: '三叶窗（CloverTap）',
                      applicationVersion: version,
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    title: const Text('CloverTap MIT 许可'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                          builder: (_) => const _LicenseTextPage(
                                title: 'CloverTap MIT 许可',
                                asset: 'clovertap-LICENSE.txt',
                              )),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    title: const Text('Iroh 1.6.0'),
                    subtitle: const Text(
                      'MIT OR Apache-2.0 · 含 BSD 3-Clause NOTICE',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                          builder: (_) => const _IrohLicensesPage()),
                    ),
                  ),
                  if (onOpenPlatformNotices != null) ...[
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('本机发行包许可文件'),
                      trailing: const Icon(Icons.open_in_new_rounded),
                      onTap: onOpenPlatformNotices,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            const _SectionTitle('角色与工具素材'),
            const SizedBox(height: 8),
            const Text('随应用提供的模型和工具图示由 CloverTap 的资源脚本生成。'),
            const SizedBox(height: 12),
            _ArtworkCredits(
                asset: artCatalogAsset, onOpenExternal: onOpenExternal),
          ],
        ),
      );
}

const _licenseDirectory = 'packages/clovertap_about/assets/licenses/';

class _IrohLicensesPage extends StatelessWidget {
  const _IrohLicensesPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Iroh 1.6.0')),
        body: _PageBody(
          children: [
            const _SectionTitle('MIT OR Apache-2.0'),
            const SizedBox(height: 8),
            const Text('Iroh 的部分代码源自 Tailscale，相关 BSD 3-Clause 声明随 NOTICE 提供。'),
            const SizedBox(height: 12),
            for (final (title, asset) in const [
              ('MIT 许可全文', 'iroh-LICENSE-MIT.txt'),
              ('Apache-2.0 许可全文', 'iroh-LICENSE-APACHE.txt'),
              ('Iroh NOTICE（BSD 3-Clause）', 'iroh-NOTICE.txt'),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(title),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        _LicenseTextPage(title: title, asset: asset),
                  ),
                ),
              ),
          ],
        ),
      );
}

class _LicenseTextPage extends StatelessWidget {
  const _LicenseTextPage({required this.title, required this.asset});

  final String title;
  final String asset;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FutureBuilder<String>(
          future: DefaultAssetBundle.of(
            context,
          ).loadString('$_licenseDirectory$asset'),
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data != null)
              return _PageBody(children: [SelectableText(data)]);
            return _PageBody(
              children: [Text(snapshot.hasError ? '无法读取随包许可文件。' : '正在读取许可文件…')],
            );
          },
        ),
      );
}

class _ArtworkCredits extends StatelessWidget {
  const _ArtworkCredits({required this.asset, required this.onOpenExternal});

  final String asset;
  final Future<bool> Function(Uri)? onOpenExternal;

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: DefaultAssetBundle.of(context).loadString(asset),
        builder: (context, snapshot) {
          final credits = _parseArtwork(snapshot.data);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (credits.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    snapshot.connectionState == ConnectionState.waiting
                        ? '正在读取随包素材资料…'
                        : '无法读取随包模型图鉴资料。',
                  ),
                ),
              for (final credit in credits)
                _CreditCard(credit: credit, onOpenExternal: onOpenExternal),
            ],
          );
        },
      );
}

typedef _Credit = ({
  String name,
  String author,
  String usage,
  Map<String, String> links,
});

List<_Credit> _parseArtwork(String? json) {
  if (json == null) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return const [];
  }
  final models = decoded is Map<String, dynamic> ? decoded['models'] : null;
  if (models is! List) return const [];
  final credits = <_Credit>[];
  for (final model in models.whereType<Map<String, dynamic>>()) {
    final name = _text(model['name']);
    final author = _text(model['author']);
    final usage = _text(model['usage']);
    if (name == null || author == null || usage == null) continue;
    final links = <String, String>{};
    for (final (label, key) in const [
      ('原作', 'source'),
      ('原设作者', 'originalDesigner'),
      ('作者声明', 'notice'),
      ('许可条款', 'license'),
    ]) {
      final value = _text(model[key]);
      final url = value == null ? null : Uri.tryParse(value);
      if (url == null || url.scheme != 'https' || url.host.isEmpty) continue;
      if (!links.containsValue(value)) links[label] = value!;
    }
    credits.add((name: name, author: author, usage: usage, links: links));
  }
  return credits;
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

class _CreditCard extends StatelessWidget {
  const _CreditCard({required this.credit, required this.onOpenExternal});

  final _Credit credit;
  final Future<bool> Function(Uri)? onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(credit.name, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('作者 · ${credit.author}', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text(credit.usage, style: theme.textTheme.bodySmall),
            if (credit.links.isNotEmpty)
              Wrap(
                spacing: 4,
                children: [
                  for (final link in credit.links.entries)
                    TextButton(
                      onPressed: () => _openExternal(
                        context,
                        Uri.parse(link.value),
                        onOpenExternal,
                      ),
                      child: Text(link.key),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openExternal(
  BuildContext context,
  Uri uri,
  Future<bool> Function(Uri)? open,
) async {
  if (open != null) {
    try {
      if (await open(uri)) return;
    } catch (_) {
      // Offer the same address in a selectable dialog.
    }
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('链接地址'),
      content: SelectableText(uri.toString()),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: uri.toString()));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('复制链接'),
        ),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      );
}

class _PageBody extends StatelessWidget {
  const _PageBody({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      );
}
