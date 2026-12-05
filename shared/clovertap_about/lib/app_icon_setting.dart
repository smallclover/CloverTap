import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppIconSetting extends StatefulWidget {
  const AppIconSetting({
    super.key,
    required this.channel,
    required this.scope,
    this.onChanged,
  });

  final MethodChannel channel;
  final String scope;
  final ValueChanged<bool>? onChanged;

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
      'assets/icons/${dark ? 'black' : 'white'}.png',
      package: 'clovertap_about',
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
    final selected = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('应用图标'),
        children: [
          for (final dark in [false, true])
            ListTile(
              leading: _preview(dark, 48),
              title: Text(dark ? '黑底' : '白底'),
              selected: dark == _dark,
              trailing: dark == _dark ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, dark),
            ),
        ],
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图标切换失败，请重试')));
      }
      await _read();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: _dark == null
        ? const Icon(Icons.apps_outlined)
        : _preview(_dark!, 40),
    title: const Text('应用图标'),
    subtitle: Text(
      _dark == null
          ? (_busy ? '正在读取' : '无法读取，点按重试')
          : '${_dark! ? '黑底' : '白底'} · ${widget.scope}',
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: _busy ? null : _choose,
  );
}
