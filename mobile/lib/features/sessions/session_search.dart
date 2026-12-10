import 'package:flutter/material.dart';

import '../../design/clover_design.dart';
import '../../mobile_copy.dart';

String sessionSearchKey(String text) => String.fromCharCodes(
      text.runes.map(
          (rune) => rune >= 0xff01 && rune <= 0xff5e ? rune - 0xfee0 : rune),
    ).toLowerCase().replaceAll(RegExp(r'[\s\u3000]+', unicode: true), '');

class SessionSearchField extends StatelessWidget {
  const SessionSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
    this.clearable = false,
  });

  final TextEditingController controller;
  final MobileCopy hint;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool clearable;

  @override
  Widget build(BuildContext context) {
    final colors = cloverPaletteOf(context);
    final verticalPadding = clearable ? 13.0 : 12.0;
    OutlineInputBorder outline(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color),
        );
    return TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16, height: 1.25, color: colors.ink),
      decoration: InputDecoration(
        isDense: true,
        constraints: BoxConstraints(minHeight: clearable ? 46 : 44),
        contentPadding: EdgeInsetsDirectional.fromSTEB(
          0,
          verticalPadding,
          10,
          verticalPadding,
        ),
        filled: true,
        fillColor: colors.surface,
        hintText: hint.of(context),
        hintStyle: TextStyle(color: colors.muted),
        prefixIcon: Icon(Icons.search, size: 17, color: colors.muted),
        prefixIconConstraints: const BoxConstraints(minWidth: 35),
        suffixIconConstraints:
            const BoxConstraints(minWidth: 44, minHeight: 44),
        suffixIcon: clearable && controller.text.isNotEmpty
            ? IconButton(
                tooltip: MobileCopy.clearSessionSearch.of(context),
                color: colors.muted,
                iconSize: 17,
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
                icon: const Icon(Icons.close),
              )
            : null,
        border: outline(colors.line),
        enabledBorder: outline(colors.line),
        focusedBorder: outline(colors.accent),
      ),
    );
  }
}
