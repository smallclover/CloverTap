part of 'main.dart';

extension PhoneManagement on _Desk {
  String networkLabel(Json adapter) {
    final ip = adapter['ip'];
    if (ip == null) return '仅本机与远程 · USB 和远程连接仍可用';
    final kind = switch (adapter['kind']) {
      'wifi' => 'Wi-Fi',
      'ethernet' => '以太网',
      _ => '网络',
    };
    final name = adapter['name'];
    final label = name == null || name == kind ? kind : '$kind · $name';
    return '$label · $ip:${info['port'] ?? 47831}';
  }

  List<Widget> phoneSettings(BuildContext context) => [
    group('已配对手机'),
    Card(
      child: Column(
        children: [
          for (final phone in phones ?? const <Json>[])
            phoneTile(context, phone),
          if (phones == null || phones!.isEmpty)
            ListTile(
              leading: const Icon(Icons.smartphone),
              title: Text(
                !running
                    ? '启动本机服务后可管理手机'
                    : phonesError ?? (phones == null ? '正在读取绑定' : '还没有配对手机'),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.qr_code_2),
            title: const Text('配对新手机'),
            subtitle: const Text('在手机上扫描远程配对二维码'),
            onTap: canEdit ? requestPair : null,
          ),
        ],
      ),
    ),
    if (running && phones != null)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: canEdit
              ? () async {
                  if (await confirm(
                    context,
                    '撤销全部手机授权？',
                    '所有手机将失去读取和追问权限，待用配对码也会失效。手机已缓存的内容仍可离线阅读。',
                    accept: '撤销授权',
                  )) {
                    await action('revokePhones');
                  }
                }
              : null,
          child: const Text('撤销全部手机授权'),
        ),
      ),
  ];

  Widget phoneTile(BuildContext context, Json phone) {
    final id = phone['id'] as String;
    final name = phone['name'] as String;
    final permission = phone['permission'];
    final suffix = id.substring(id.length - 8).toUpperCase();
    final label = switch (permission) {
      'text' => '可追问（纯文字）',
      'legacy' => '可提交 Codex 任务（高级）',
      _ => '只读',
    };
    return ListTile(
      key: ValueKey(id),
      leading: const Icon(Icons.smartphone),
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        name == '手机 · $suffix' ? '已配对 · $label' : '已配对 · $label\n绑定编号 $suffix',
      ),
      trailing: PopupMenuButton<String>(
        tooltip: '管理 $name',
        enabled: canEdit && running,
        onSelected: (operation) =>
            managePhone(context, id, name, permission, operation),
        itemBuilder: (_) => [
          CheckedPopupMenuItem(
            value: 'read',
            checked: permission == 'read',
            child: const Text('只读'),
          ),
          CheckedPopupMenuItem(
            value: 'text',
            checked: permission == 'text',
            child: const Text('可追问（纯文字）'),
          ),
          const PopupMenuItem(value: 'rename', child: Text('本机改名')),
          const PopupMenuItem(value: 'legacy', child: Text('高级权限…')),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'remove', child: Text('解除配对…')),
        ],
      ),
    );
  }

  Future<void> managePhone(
    BuildContext context,
    String id,
    String name,
    Object? permission,
    String op,
  ) async {
    final phone = {'phoneId': id};
    switch (op) {
      case 'read':
      case 'text':
        await action('setPhonePermission', {...phone, 'permission': op});
      case 'rename':
        final renamed = await showDialog<String>(
          context: context,
          builder: (_) => _RenamePhoneDialog(name),
        );
        if (renamed != null)
          await action('renamePhone', {...phone, 'name': renamed});
      case 'remove':
        if (await confirm(
          context,
          '解除 $name 的配对？',
          '这份绑定将失去读取和追问权限。再次连接时需要重新配对。',
          accept: '解除配对',
        )) {
          await action('removePhone', phone);
        }
      case 'legacy':
        if (permission == 'legacy') {
          announce('这台手机可通过同一网络或 USB 提交 Codex 任务。切换为只读或纯文字可撤销高级权限。');
          return;
        }
        if (permission == 'text') {
          announce('请先把这台手机切换为只读，再在此生成六位授权码。');
          return;
        }
        await showDialog<void>(
          context: context,
          builder: (_) =>
              _FollowupPairingDialog(bridge: bridge, phoneId: id, name: name),
        );
    }
  }
}

class _RenamePhoneDialog extends StatefulWidget {
  const _RenamePhoneDialog(this.name);
  final String name;
  @override
  State<_RenamePhoneDialog> createState() => _RenamePhoneDialogState();
}

class _RenamePhoneDialogState extends State<_RenamePhoneDialog> {
  late final input = TextEditingController(text: widget.name);

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void save() {
    final name = input.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('在本机重命名'),
    content: TextField(
      controller: input,
      autofocus: true,
      maxLength: 64,
      decoration: const InputDecoration(labelText: '手机名称'),
      onSubmitted: (_) => save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: save, child: const Text('保存')),
    ],
  );
}
