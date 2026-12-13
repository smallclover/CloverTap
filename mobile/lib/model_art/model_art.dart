import '../mobile_copy.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../model_families.dart';
import '../design/clover_design.dart';
import 'card_album.dart';
import 'portrait_stage_layout.dart';
export '../model_families.dart' show cloverToolModelFamily;

part 'artwork.dart';
part 'catalog.dart';
part 'character_art.dart';
part 'character_art_data.dart';
part 'character_blink_data.dart';
part 'gallery.dart';
part 'gallery_hero.dart';
part 'gallery_rail.dart';
part 'gallery_framing.dart';
part 'work_viewer.dart';
part 'tool_artwork.dart';
part 'tool_portrait_motion.dart';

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
            ?  _AvatarSymbol(Icons.help_outline_rounded, MobileCopy.modelNotReported.of(context))
            : _WithCollection(
                loading: _AvatarSymbol(Icons.person_outline, name),
                error: _AvatarSymbol(
                  Icons.broken_image_outlined,
                  MobileCopy.imageUnavailableMessage.of(context, [name]),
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
    if (name == null) return Text(MobileCopy.modelNotReported.of(context));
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
                model?.name ?? unlistedName ?? MobileCopy.unlistedModel.of(context),
                style: theme.textTheme.titleLarge,
              ),
            ),
            if (!toolDetail) ...[
              const SizedBox(height: 4),
              Text(
                model == null
                    ? MobileCopy.noArtworkInGallery.of(context)
                    : '${model.format == _WorkFormat.standing ? MobileCopy.communityPortrait.of(context) : MobileCopy.officialAvatar.of(context)} · '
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
              Text(MobileCopy.artist.of(context, [model.author])),
              const SizedBox(height: 4),
              Text(model.usage, style: theme.textTheme.bodySmall),
              Wrap(
                spacing: 4,
                children: [
                  _SourceLink(label: MobileCopy.originalWork.of(context), url: model.source),
                  if (model.avatarSource != null)
                    _SourceLink(label: MobileCopy.officialAvatar.of(context), url: model.avatarSource!),
                  if (model.originalDesigner != null)
                    _SourceLink(label: '上善无形', url: model.originalDesigner!),
                  if (model.license != null)
                    _SourceLink(label: MobileCopy.licenseTerms.of(context), url: model.license!),
                  if (model.notice != model.source)
                    _SourceLink(label: MobileCopy.artistStatement.of(context), url: model.notice),
                ],
              ),
            ],
            if (onOpenGallery != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onOpenGallery,
                  icon: const Icon(Icons.auto_stories_outlined),
                  label: Text(MobileCopy.gallery.of(context)),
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
      title: Text(MobileCopy.couldNotOpenLink.of(context)),
      content: SelectableText(url.toString()),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MobileCopy.close.of(context)),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url.toString()));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: Text(MobileCopy.copyLink.of(context)),
        ),
      ],
    ),
  );
}
