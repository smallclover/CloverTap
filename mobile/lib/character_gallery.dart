part of 'main.dart';

class _CharacterGallery extends StatelessWidget {
  const _CharacterGallery({
    this.initialFamily,
    this.onBack,
    this.backLabel,
  });

  final String? initialFamily;
  final VoidCallback? onBack;
  final String? backLabel;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 12),
          child: CloverGalleryContent(
            initialFamily: initialFamily ?? 'qwen',
            onBack: onBack,
            backLabel: backLabel,
          ),
        ),
      );
}
