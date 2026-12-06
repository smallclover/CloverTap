import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'model_families.dart';
import 'src/clover_text.dart';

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
      appBar: AppBar(title: Text(CloverText.about.of(context))),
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
                ? '${CloverText.version.of(context)} $version'
                : '${CloverText.version.of(context)} $version · ${CloverText.build.of(context)} $build',
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Text(CloverText.intro.of(context)),
          const SizedBox(height: 24),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(CloverText.notices.of(context)),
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
    appBar: AppBar(title: Text(CloverText.notices.of(context))),
    body: _PageBody(
      children: [
        _SectionTitle(CloverText.software.of(context)),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                title: Text(CloverText.flutter.of(context)),
                subtitle: Text(CloverText.offline.of(context)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: '三叶窗（CloverTap）',
                  applicationVersion: version,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('Iroh 1.6.0'),
                subtitle: Text(CloverText.irohNotice.of(context)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const _IrohLicensesPage()),
                ),
              ),
              if (onOpenPlatformNotices != null) ...[
                const Divider(height: 1),
                ListTile(
                  title: Text(CloverText.localFiles.of(context)),
                  trailing: const Icon(Icons.open_in_new_rounded),
                  onTap: onOpenPlatformNotices,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        _SectionTitle(CloverText.artwork.of(context)),
        const SizedBox(height: 8),
        Text(CloverText.artworkTerms.of(context)),
        const SizedBox(height: 12),
        _ArtworkCredits(asset: artCatalogAsset, onOpenExternal: onOpenExternal),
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
        Text(CloverText.irohOrigin.of(context)),
        const SizedBox(height: 12),
        for (final (title, asset) in const [
          (CloverText.mit, 'iroh-LICENSE-MIT.txt'),
          (CloverText.apache, 'iroh-LICENSE-APACHE.txt'),
          (CloverText.bsd, 'iroh-NOTICE.txt'),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title.of(context)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => _LicenseTextPage(title: title, asset: asset),
              ),
            ),
          ),
      ],
    ),
  );
}

class _LicenseTextPage extends StatelessWidget {
  const _LicenseTextPage({required this.title, required this.asset});

  final CloverText title;
  final String asset;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title.of(context))),
    body: FutureBuilder<String>(
      future: DefaultAssetBundle.of(
        context,
      ).loadString('$_licenseDirectory$asset'),
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data != null) return _PageBody(children: [SelectableText(data)]);
        return _PageBody(
          children: [
            Text(
              snapshot.hasError
                  ? CloverText.licenseMissing.of(context)
                  : CloverText.licenseLoading.of(context),
            ),
          ],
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
      final credits = _parseArtwork(snapshot.data, context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (credits.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                snapshot.connectionState == ConnectionState.waiting
                    ? CloverText.artLoading.of(context)
                    : CloverText.artMissing.of(context),
              ),
            ),
          for (final credit in [...credits, _openCode(context)])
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
  Map<CloverText, String> links,
});

_Credit _openCode(BuildContext context) => (
  name: CloverText.openCodeArt.of(context),
  author: 'ZipZipPipe',
  usage: CloverText.openCodeTerms.of(context),
  links: {
    CloverText.source: 'https://www.bilibili.com/opus/1233069202138464289',
    CloverText.statement: 'https://www.bilibili.com/video/BV1bARXBYEZz/',
  },
);

List<_Credit> _parseArtwork(String? json, BuildContext context) {
  if (json == null) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return const [];
  }
  final models = decoded is Map<String, dynamic> ? decoded['models'] : null;
  if (models is! List) return const [];
  final locale = Localizations.localeOf(context);
  final credits = <_Credit>[];
  for (final model in models.whereType<Map<String, dynamic>>()) {
    final name = _text(model['name']);
    final author = _text(model['author']);
    final usage = _text(model['usage']);
    if (name == null || author == null || usage == null) continue;
    final links = <CloverText, String>{};
    for (final (label, key) in const [
      (CloverText.source, 'source'),
      (CloverText.designer, 'originalDesigner'),
      (CloverText.statement, 'notice'),
      (CloverText.terms, 'license'),
    ]) {
      final value = _text(model[key]);
      final url = value == null ? null : Uri.tryParse(value);
      if (url == null || url.scheme != 'https' || url.host.isEmpty) continue;
      if (!links.containsValue(value)) links[label] = value!;
    }
    final id = _text(model['id']);
    credits.add((
      name: cloverModelFamilyNames[id] == name
          ? cloverModelFamilyName(id, locale)!
          : name,
      author: _catalogLabel(context, author),
      usage: _catalogLabel(context, usage),
      links: links,
    ));
  }
  return credits;
}

// Translate only catalog wording we know. A new attribution or license from a
// host catalog must always surface as supplied.
const _catalogLabels = [
  CloverText.collectionTerms,
  CloverText.hunyuanTerms,
  CloverText.mimoTerms,
  CloverText.doubaoTerms,
  CloverText.deepSeekArtists,
  CloverText.doubaoArtists,
];

String _catalogLabel(BuildContext context, String original) {
  for (final label in _catalogLabels) {
    if (label.zh == original) return label.of(context);
  }
  return original;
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
            Text(
              '${CloverText.artist.of(context)} · ${credit.author}',
              style: theme.textTheme.bodyMedium,
            ),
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
                      child: Text(link.key.of(context)),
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
      title: Text(CloverText.url.of(context)),
      content: SelectableText(uri.toString()),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(CloverText.close.of(context)),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: uri.toString()));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: Text(CloverText.copy.of(context)),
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
