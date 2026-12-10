import 'dart:convert';

import 'package:clovertap_about/model_families.dart';
import 'package:flutter/material.dart';

IconData toolSymbol(String id) => switch (cloverToolModelFamily(id)) {
  'gpt' => Icons.terminal,
  'deepseek' => Icons.waves,
  'claude' => Icons.flare,
  _ => Icons.code,
};

class DesktopToolMark extends StatelessWidget {
  const DesktopToolMark({
    super.key,
    required this.toolId,
    required this.minimal,
    this.fallbackIcon,
  });

  final String toolId;
  final bool minimal;
  final IconData? fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final brand = cloverToolBrand(toolId);
    final bundled = cloverBundledToolMarks.contains(brand);
    final symbol = Icon(
      fallbackIcon ?? toolSymbol(toolId),
      key: brand == null || bundled ? null : ValueKey('tool-brand-$brand'),
      size: 21,
    );
    Widget mark = minimal || !bundled
        ? symbol
        : Image.asset(
            'assets/tools/$brand.png',
            key: ValueKey('tool-brand-$brand'),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => symbol,
          );
    if (!minimal && brand == 'codex') {
      mark = DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xff252137),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Padding(padding: const EdgeInsets.all(3), child: mark),
      );
    }
    return ExcludeSemantics(child: SizedBox.square(dimension: 23, child: mark));
  }
}

typedef _Portrait = ({String asset, bool avatar});

class DesktopToolPortrait extends StatelessWidget {
  const DesktopToolPortrait({super.key, this.modelId, this.modelFamily});

  final String? modelId, modelFamily;

  static Future<Map<String, _Portrait>> _parse(String json) async {
    final catalog = jsonDecode(json) as Map<String, dynamic>;
    final portraits = <String, _Portrait>{};
    for (final entry in catalog['models'] as List<dynamic>) {
      final portrait = entry['toolPortraitAsset'] as String?;
      final asset = portrait ?? entry['avatarAsset'] as String?;
      if (asset != null) {
        portraits[entry['id'] as String] = (
          asset: asset,
          avatar: portrait == null,
        );
      }
    }
    return portraits;
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset(
      'assets/models/terminal-device-portrait.webp',
      key: const ValueKey('neutral-tool-portrait'),
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    Widget image(_Portrait portrait) {
      final artwork = Image.asset(
        'assets/models/${portrait.asset}',
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      );
      if (portrait.avatar) {
        return Center(child: SizedBox.square(dimension: 72, child: artwork));
      }
      if (portrait.asset != 'gpt-tool-portrait.png') return artwork;
      // Size the mask to the source image, even in a wider card that letterboxes it.
      return Align(
        alignment: Alignment.bottomCenter,
        child: AspectRatio(
          aspectRatio: 1120 / 885,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              colors: [Colors.white, Color(0x00ffffff)],
              stops: [.92, 1],
            ).createShader(bounds),
            child: artwork,
          ),
        ),
      );
    }

    final family = cloverReportedModelFamily(
      modelId: modelId,
      modelFamily: modelFamily,
    );
    if (family == null) return fallback;
    return FutureBuilder<Map<String, _Portrait>>(
      future: DefaultAssetBundle.of(
        context,
      ).loadStructuredData('assets/models/model-art.json', _parse),
      builder: (_, snapshot) {
        final portrait = snapshot.data?[family];
        return portrait == null ? fallback : image(portrait);
      },
    );
  }
}
