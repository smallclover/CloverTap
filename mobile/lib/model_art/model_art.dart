import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../model_families.dart';
export '../model_families.dart' show cloverToolModelFamily;

part 'artwork.dart';
part 'catalog.dart';
part 'gallery.dart';
part 'work_viewer.dart';
part 'tool_artwork.dart';

/// A model portrait for the 萌 theme. Pass the reported model ID as [family]
/// when the server has no recognized family.
class CloverModelAvatar extends StatelessWidget {
  const CloverModelAvatar({super.key, this.family, this.size = 40});

  final String? family;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = _reportedFamily(family);
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: name == null
            ? const _AvatarSymbol(Icons.help_outline_rounded, '模型未报告')
            : _WithCollection(
                loading: _AvatarSymbol(Icons.person_outline, name),
                error: _AvatarSymbol(
                  Icons.broken_image_outlined,
                  '$name · 图片暂不可用',
                ),
                builder: (context, collection) {
                  final work = collection.byFamily(name);
                  if (work != null) return _Portrait(work: work, size: size);
                  return _TerminalAvatar(name);
                },
              ),
      ),
    );
  }
}

/// A model's standing artwork or official portrait and its attribution.
class CloverModelProfile extends StatelessWidget {
  const CloverModelProfile({super.key, this.family, this.onOpenGallery});

  final String? family;
  final VoidCallback? onOpenGallery;

  @override
  Widget build(BuildContext context) {
    final name = _reportedFamily(family);
    if (name == null) return const Text('模型未报告');
    return _WithCollection(
      loading: const _CollectionLoading(),
      error: _CollectionError(name),
      builder: (context, collection) {
        final model = collection.byFamily(name);
        return _ProfileCard(
          model: model,
          unlistedName: model == null ? name : null,
          onOpenGallery: onOpenGallery,
        );
      },
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.model,
    this.unlistedName,
    this.onOpenGallery,
    this.toolDetail = false,
  });

  final _ModelWork? model;
  final String? unlistedName;
  final VoidCallback? onOpenGallery;
  final bool toolDetail;

  @override
  Widget build(BuildContext context) {
    final model = this.model;
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                model?.name ?? unlistedName ?? '未收录模型',
                style: theme.textTheme.titleLarge,
              ),
            ),
            if (!toolDetail) ...[
              const SizedBox(height: 4),
              Text(
                model == null
                    ? '未收录形象'
                    : '${model.format == _WorkFormat.standing ? '社区立绘' : '官方头像'} · '
                        '${model.description}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
            const SizedBox(height: 12),
            if (model == null)
              const _DutyTerminal()
            else ...[
              _FullArtwork(
                key: ValueKey(model.id),
                model: model,
                standingHeight: toolDetail ? 240 : 300,
              ),
              const SizedBox(height: 12),
              Text('作者 · ${model.author}'),
              const SizedBox(height: 4),
              Text(model.usage, style: theme.textTheme.bodySmall),
              Wrap(
                spacing: 4,
                children: [
                  if (model.source != null)
                    _SourceLink(label: '原作', url: model.source!),
                  if (model.avatarSource != null)
                    _SourceLink(label: '官方头像', url: model.avatarSource!),
                  if (model.originalDesigner != null)
                    _SourceLink(label: '原设作者', url: model.originalDesigner!),
                  if (model.license != null)
                    _SourceLink(label: '许可条款', url: model.license!),
                  if (model.notice != null && model.notice != model.source)
                    _SourceLink(label: '作者声明', url: model.notice!),
                ],
              ),
            ],
            if (onOpenGallery != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onOpenGallery,
                  icon: const Icon(Icons.auto_stories_outlined),
                  label: const Text('角色图鉴'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({
    required this.label,
    required this.url,
    this.compact = false,
  });

  final String label;
  final Uri url;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: compact
          ? TextButton.styleFrom(
              minimumSize: const Size(0, 24),
              padding: const EdgeInsets.symmetric(horizontal: 2),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontSize: 12,
                    decoration: TextDecoration.underline,
                  ),
            )
          : null,
      onPressed: () => _openSourceLink(context, url),
      child: Text(label),
    );
  }
}

Future<void> _openSourceLink(BuildContext context, Uri url) async {
  try {
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
  } on PlatformException {
    // The dialog below offers the exact URL.
  } on MissingPluginException {
    // The dialog below offers the exact URL.
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('无法打开链接'),
      content: SelectableText(url.toString()),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url.toString()));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('复制链接'),
        ),
      ],
    ),
  );
}
