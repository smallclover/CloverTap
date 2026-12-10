import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/clover_text.dart';

class AppIconSetting extends StatefulWidget {
  const AppIconSetting({
    super.key,
    required this.channel,
    required this.scope,
    this.onChanged,
    this.previewAssetPrefix,
    this.leading,
    this.pickerPage = false,
    this.rowBuilder,
  });

  final MethodChannel channel;

  /// Localized description of the host surfaces that use the selected icon.
  final String scope;
  final ValueChanged<bool>? onChanged;
  final String? previewAssetPrefix;
  final Widget? leading;
  final bool pickerPage;

  /// Builds a host-specific row while reusing the launcher preference logic.
  final Widget Function(
      String title, bool? dark, String status, VoidCallback? onTap)? rowBuilder;

  @override
  State<AppIconSetting> createState() => _AppIconSettingState();
}

class _AppIconSettingState extends State<AppIconSetting> {
  bool? _dark;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    bool? value;
    try {
      value = await widget.channel.invokeMethod<bool>('getDarkIcon');
    } on Exception {
      // A tap on the tile retries a failed native read.
    }
    if (!mounted) return;
    setState(() {
      _dark = value;
      _busy = false;
    });
    if (value != null) widget.onChanged?.call(value);
  }

  Widget _preview(bool dark, double size) => ClipRRect(
        borderRadius: BorderRadius.circular(size * .18),
        child: Image.asset(
          "${widget.previewAssetPrefix ?? 'assets/icons/'}${dark ? 'black' : 'white'}.png",
          package: widget.previewAssetPrefix == null ? 'clovertap_about' : null,
          width: size,
          height: size,
          excludeFromSemantics: true,
        ),
      );

  Future<void> _choose() async {
    if (_busy) return;
    if (_dark == null) {
      setState(() => _busy = true);
      await _read();
      if (!mounted || _dark == null) return;
    }
    List<Widget> choices(BuildContext context) => [
          for (final dark in [false, true])
            ListTile(
              leading: _preview(dark, 48),
              title: Text(
                  (dark ? CloverText.black : CloverText.white).of(context)),
              selected: dark == _dark,
              trailing: dark == _dark ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, dark),
            ),
        ];
    final selected = widget.pickerPage
        ? await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (context) => Scaffold(
                appBar: AppBar(title: Text(CloverText.icon.of(context))),
                body: SafeArea(
                  top: false,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card.outlined(
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: choices(context)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : await showDialog<bool>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(CloverText.icon.of(context)),
              children: choices(context),
            ),
          );
    if (!mounted || selected == null || selected == _dark) return;
    setState(() => _busy = true);
    try {
      await widget.channel.invokeMethod<void>('setDarkIcon', selected);
      if (mounted) {
        setState(() => _dark = selected);
        widget.onChanged?.call(selected);
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(CloverText.iconError.of(context))),
        );
      }
      await _read();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = CloverText.icon.of(context);
    final onTap = _busy ? null : _choose;
    final status = _dark == null
        ? (_busy ? CloverText.iconLoading : CloverText.iconRetry).of(context)
        : (_dark! ? CloverText.black : CloverText.white).of(context);
    if (widget.rowBuilder case final buildRow?) {
      return Semantics(
          label: widget.scope, child: buildRow(title, _dark, status, onTap));
    }
    return ListTile(
      leading: widget.leading ??
          (_dark == null
              ? const Icon(Icons.apps_outlined)
              : _preview(_dark!, 40)),
      title: Text(title),
      subtitle: Text(_dark == null ? status : '$status · ${widget.scope}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
