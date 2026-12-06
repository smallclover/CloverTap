part of 'main.dart';

extension PhoneManagement on _Desk {
  List<Widget> phoneSettings(BuildContext context) => [
    group(l.pairedPhones),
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
                    ? l.startToManage
                    : (phonesError == null
                              ? null
                              : l.diagnostic(phonesError!)) ??
                          (phones == null ? l.loadingPhones : l.noPhones),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.qr_code_2),
            title: Text(l.pair),
            subtitle: Text(l.pairHint),
            onTap: canEdit ? requestPair : null,
          ),
        ],
      ),
    ),
    if (running && phones != null)
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.block),
              title: Text(l.revokeAll),
              subtitle: Text(l.revokeAllHint),
              onTap: canEdit && phones!.isNotEmpty
                  ? () async {
                      if (await confirm(
                        context,
                        (l) => l.revokeAllQuestion,
                        (l) => l.revokeAllBody,
                        accept: (l) => l.revoke,
                      ))
                        await action('revokePhones');
                    }
                  : null,
            ),
            ListTile(
              leading: const Icon(Icons.link_off),
              title: Text(l.unpairAll),
              subtitle: Text(l.unpairAllHint),
              onTap: canEdit
                  ? () async {
                      if (await confirm(
                        context,
                        (l) => l.unpairAllQuestion,
                        (l) => l.unpairAllBody,
                        accept: (l) => l.unpair,
                      ))
                        await action('unbindPhones');
                    }
                  : null,
            ),
          ],
        ),
      ),
  ];

  String permissionLabel(Object? permission) => switch (permission) {
    'readWrite' => l.readWrite,
    'read' => l.readOnly,
    _ => l.revoked,
  };

  Widget phoneTile(BuildContext context, Json phone) {
    final id = phone['id'] as String;
    final suffix =
        phone['shortId'] ?? id.substring(id.length - 4).toUpperCase();
    final name = phone['nameKind'] == 'generated'
        ? l.generatedPhone(suffix)
        : phone['name'] as String;
    final permissions = phone['permissions'] as Json? ?? const {};
    final connection = phone['lastConnection'] as Json?;
    final date = DateTime.tryParse(
      connection?['at']?.toString() ?? '',
    )?.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final last = date == null
        ? l.neverConnected
        : l.lastConnection(
            connection?['channel'] == 'remote' ? l.remote : l.lan,
            localizations.formatCompactDate(date),
            localizations.formatTimeOfDay(
              TimeOfDay.fromDateTime(date),
              alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
                context,
              ),
            ),
          );
    return ListTile(
      key: ValueKey(id),
      leading: const Icon(Icons.smartphone),
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        l.phoneDetail(
          suffix,
          last,
          permissionLabel(permissions['lan']),
          permissionLabel(permissions['remote']),
        ),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: l.managePhone(name),
        enabled: canEdit && running,
        onSelected: (op) => managePhone(context, id, name, permissions, op),
        itemBuilder: (_) => [
          PopupMenuItem(value: 'lan', child: Text(l.lanPermissions)),
          PopupMenuItem(value: 'remote', child: Text(l.remotePermissions)),
          PopupMenuItem(value: 'rename', child: Text(l.renameLocally)),
          PopupMenuDivider(),
          PopupMenuItem(value: 'revoke', child: Text(l.revokeMenu)),
          PopupMenuItem(value: 'remove', child: Text(l.unpairMenu)),
        ],
      ),
    );
  }

  Future<void> managePhone(
    BuildContext context,
    String id,
    String name,
    Json permissions,
    String op,
  ) async {
    final phone = {'phoneId': id};
    switch (op) {
      case 'lan':
      case 'remote':
        final permission = await showDialog<String>(
          context: context,
          builder: (ctx) {
            final l = DesktopStrings(Localizations.localeOf(ctx));
            return SimpleDialog(
              title: Text(
                l.channelPermission(name, op == 'lan' ? l.lan : l.remote),
              ),
              children: [
                for (final value in const ['none', 'read', 'readWrite'])
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, value),
                    child: Text(
                      permissions[op] == value
                          ? l.current(permissionLabel(value))
                          : permissionLabel(value),
                    ),
                  ),
              ],
            );
          },
        );
        if (permission == null ||
            permission == permissions[op] ||
            !context.mounted)
          return;
        if (permission == 'readWrite' &&
            !await confirm(
              context,
              (l) => l.grantQuestion(name, op == 'lan' ? l.lan : l.remote),
              (l) => l.allowWritesBody,
              accept: (l) => l.allowWrites,
            ))
          return;
        await action('setPhonePermission', {
          ...phone,
          'channel': op,
          'permission': permission,
        });
      case 'rename':
        final renamed = await showDialog<String>(
          context: context,
          builder: (_) => _RenamePhoneDialog(name),
        );
        if (renamed != null)
          await action('renamePhone', {...phone, 'name': renamed});
      case 'revoke':
        if (await confirm(
          context,
          (l) => l.revokeQuestion(name),
          (l) => l.revokeBody,
          accept: (l) => l.revoke,
        ))
          await action('revokePhone', phone);
      case 'remove':
        if (await confirm(
          context,
          (l) => l.unpairQuestion(name),
          (l) => l.unpairBody,
          accept: (l) => l.unpair,
        ))
          await action('removePhone', phone);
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
    title: Text(l.renameTitle),
    content: TextField(
      controller: input,
      autofocus: true,
      maxLength: 64,
      decoration: InputDecoration(labelText: l.phoneName),
      onSubmitted: (_) => save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(l.cancel),
      ),
      FilledButton(onPressed: save, child: Text(l.save)),
    ],
  );
}
