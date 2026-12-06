import 'mobile_copy.dart';
import 'package:flutter/material.dart';

/// The avatar for the person using CloverTap in a conversation.
class CloverUserAvatar extends StatelessWidget {
  const CloverUserAvatar({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      image: true,
      label: MobileCopy.you.of(context),
      child: ClipOval(
        child: ColoredBox(
          color: dark ? Colors.black : Colors.white,
          child: Image.asset(
            dark
                ? 'assets/branding/user_avatar_dark.png'
                : 'assets/branding/user_avatar.png',
            key: const ValueKey('conversation-user-avatar'),
            width: size,
            height: size,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}
