part of 'main.dart';

extension PhoneManagement on _Desk {
  String get phoneListStatus {
    if (phonesError != null && phonesError != error) {
      return l.diagnostic(phonesError!);
    }
    if (!started) return error == null ? l.loadingPhones : l.startToManage;
    if (error != null) return l.permissionUnknown;
    if (!running) return l.startToManage;
    return phones == null ? l.loadingPhones : l.noPhones;
  }

  bool get canManagePhones => canEdit && running && phones != null;

  List<Json>? get shownPhones => running ? phones : lastKnownPhones;

  List<Widget> phonesPage(BuildContext context, {required bool iconsOnly}) => [
    if (!running && shownPhones?.isNotEmpty == true)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: boxText('${l.previousPhones} · ${l.startToManage}'),
      ),
    if (shownPhones == null || shownPhones!.isEmpty)
      Card(
        child: ListTile(
          leading: const Icon(Icons.smartphone),
          title: Text(phoneListStatus),
        ),
      ),
    for (final phone in shownPhones ?? const <Json>[])
      phoneTile(context, phone, iconsOnly: iconsOnly),
    if (running && phones != null) ...[
      const SizedBox(height: 16),
      Card(
        child: ExpansionTile(
          key: const PageStorageKey('manage-all-phones'),
          leading: const Icon(Icons.devices),
          title: Text(l.manageAllPhones),
          children: [
            ListTile(
              leading: const Icon(Icons.block),
              title: Text(l.revokeAll),
              subtitle: Text(l.revokeAllHint),
              enabled: canManagePhones && phones!.isNotEmpty,
              onTap: () => manageAllPhones(context, unpair: false),
            ),
            ListTile(
              leading: const Icon(Icons.link_off),
              title: Text(l.unpairAll),
              subtitle: Text(l.unpairAllHint),
              enabled: canManagePhones,
              onTap: () => manageAllPhones(context, unpair: true),
            ),
          ],
        ),
      ),
    ],
  ];

  String permissionLabel(Object? permission) => switch (permission) {
    'readWrite' => l.readWrite,
    'read' => l.readOnly,
    'none' => l.noAccess,
    _ => l.permissionUnknown,
  };

  String channelLabel(String channel) => channel == 'lan' ? l.lan : l.remote;

  String lastConnection(BuildContext context, Object? value) {
    if (value == null) return l.neverConnected;
    final connection = value is Json ? value : const <String, dynamic>{};
    final date = DateTime.tryParse(
      connection['at']?.toString() ?? '',
    )?.toLocal();
    if (date == null) return l.connectionUnknown;
    final localizations = MaterialLocalizations.of(context);
    return l.lastConnection(
      switch (connection['channel']) {
        'lan' => l.lan,
        'remote' => l.remote,
        _ => l.permissionUnknown,
      },
      localizations.formatCompactDate(date),
      localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(date),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
    );
  }

  String _phoneSuffix(Json phone) {
    final id = phone['id'] as String;
    return phone['shortId']?.toString() ??
        (id.length > 4 ? id.substring(id.length - 4) : id).toUpperCase();
  }

  String _phoneName(Json phone) => phone['nameKind'] == 'generated'
      ? l.generatedPhone(_phoneSuffix(phone))
      : phone['name']?.toString() ?? l.permissionUnknown;

  Widget overviewPhone(BuildContext context, Json phone) {
    final permissions = phone['permissions'] as Json? ?? const {};
    return InkWell(
      onTap: () => go(_Section.pairedDevices),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
        child: Row(
          children: [
            const _RowMark(Icon(Icons.smartphone, size: 17)),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _phoneName(phone),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${l.lan} ${permissionLabel(permissions['lan'])}  ·  ${l.remote} ${permissionLabel(permissions['remote'])}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 17),
          ],
        ),
      ),
    );
  }

  Widget phoneTile(
    BuildContext context,
    Json phone, {
    required bool iconsOnly,
  }) {
    final id = phone['id'] as String;
    final number = l.phoneNumber(_phoneSuffix(phone));
    final name = _phoneName(phone);
    final target = '$name · $number';
    final permissions = phone['permissions'] as Json? ?? const {};
    final theme = Theme.of(context);
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            _managedCardInset,
            12,
            _managedCardInset,
            14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _RowMark(
                    Icon(Icons.smartphone, size: 18),
                    key: ValueKey('desktop-managed-mark'),
                  ),
                  const SizedBox(width: _managedMarkGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(name, style: theme.textTheme.titleMedium),
                        ),
                        Text(number, style: theme.textTheme.bodySmall),
                        Text(
                          lastConnection(context, phone['lastConnection']),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: l.managePhone(target),
                    enabled: canManagePhones,
                    onSelected: (op) =>
                        managePhone(context, id, name, target, op),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(l.renameLocally),
                      ),
                      PopupMenuDivider(),
                      PopupMenuItem(value: 'revoke', child: Text(l.revokeMenu)),
                      PopupMenuItem(value: 'remove', child: Text(l.unpairMenu)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: iconsOnly ? 0 : _RowMark.size + _managedMarkGap,
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final stacked =
                        MediaQuery.textScalerOf(context).scale(460) >
                        box.maxWidth;
                    const gap = 10.0;
                    return Wrap(
                      spacing: gap,
                      runSpacing: 6,
                      children: [
                        for (final channel in const ['lan', 'remote'])
                          SizedBox(
                            width: stacked
                                ? box.maxWidth
                                : (box.maxWidth - gap) / 2,
                            child: permissionMenu(
                              context,
                              id,
                              target,
                              channel,
                              permissions[channel],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget permissionMenu(
    BuildContext context,
    String id,
    String target,
    String channel,
    Object? permission,
  ) {
    const choices = ['none', 'read', 'readWrite'];
    final label = channelLabel(channel);
    final value = permissionLabel(permission);
    final theme = Theme.of(context);
    final accessibleLabel = '${l.channelPermission(target, label)} · $value';
    return Tooltip(
      message: accessibleLabel,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: canManagePhones,
        label: accessibleLabel,
        child: PopupMenuButton<String>(
          key: ValueKey((id, channel)),
          enabled: canManagePhones,
          tooltip: '',
          borderRadius: BorderRadius.circular(8),
          initialValue: choices.contains(permission)
              ? permission as String
              : null,
          position: PopupMenuPosition.under,
          onSelected: (value) =>
              setPhonePermission(context, id, target, channel, value),
          itemBuilder: (_) => [
            for (final choice in choices)
              PopupMenuItem(
                value: choice,
                child: Text(
                  choice == permission
                      ? l.current(permissionLabel(choice))
                      : permissionLabel(choice),
                ),
              ),
          ],
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    channel == 'lan' ? Icons.lan_outlined : Icons.alt_route,
                    size: 17,
                  ),
                  const SizedBox(width: 7),
                  Expanded(flex: 2, child: Text(label)),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  if (canManagePhones)
                    const Icon(Icons.arrow_drop_down, size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Json? currentPhone(String id) =>
      phones?.where((phone) => phone['id'] == id).firstOrNull;

  Future<void> setPhonePermission(
    BuildContext context,
    String id,
    String target,
    String channel,
    String permission,
  ) async {
    final phone = currentPhone(id);
    if (!context.mounted ||
        !canManagePhones ||
        phone == null ||
        (phone['permissions'] as Json?)?[channel] == permission) {
      return;
    }
    if (permission == 'readWrite' &&
        !await confirm(
          context,
          (strings) => strings.grantQuestion(
            target,
            channel == 'lan' ? strings.lan : strings.remote,
          ),
          (l) => l.allowWritesBody,
          accept: (l) => l.allowWrites,
        )) {
      return;
    }
    if (!mounted || !canManagePhones || currentPhone(id) == null) return;
    await action('setPhonePermission', {
      'phoneId': id,
      'channel': channel,
      'permission': permission,
    });
  }

  Future<void> managePhone(
    BuildContext context,
    String id,
    String name,
    String target,
    String op,
  ) async {
    if (!context.mounted || !canManagePhones || currentPhone(id) == null)
      return;
    final phone = {'phoneId': id};
    switch (op) {
      case 'rename':
        final renamed = await showDialog<String>(
          context: context,
          animationStyle: dialogAnimation,
          builder: (_) => _RenamePhoneDialog(name),
        );
        if (renamed != null &&
            mounted &&
            canManagePhones &&
            currentPhone(id) != null) {
          await action('renamePhone', {...phone, 'name': renamed});
        }
      case 'revoke':
      case 'remove':
        final revoke = op == 'revoke';
        if (await confirm(
              context,
              (l) =>
                  revoke ? l.revokeQuestion(target) : l.unpairQuestion(target),
              (l) => revoke ? l.revokeBody : l.unpairBody,
              accept: (l) => revoke ? l.revoke : l.unpair,
            ) &&
            mounted &&
            canManagePhones &&
            currentPhone(id) != null) {
          await action(revoke ? 'revokePhone' : 'removePhone', phone);
        }
    }
  }

  Future<void> manageAllPhones(
    BuildContext context, {
    required bool unpair,
  }) async {
    if (!canManagePhones || (!unpair && phones!.isEmpty)) return;
    if (await confirm(
          context,
          (l) => unpair ? l.unpairAllQuestion : l.revokeAllQuestion,
          (l) => unpair ? l.unpairAllBody : l.revokeAllBody,
          accept: (l) => unpair ? l.unpair : l.revoke,
        ) &&
        mounted &&
        canManagePhones) {
      await action(unpair ? 'unbindPhones' : 'revokePhones');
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
