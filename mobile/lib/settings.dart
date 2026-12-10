part of 'main.dart';

const _appIconChannel = MethodChannel('clovertap/app_icon');

const _appVersion = String.fromEnvironment(
  'CLOVERTAP_VERSION',
  defaultValue: '0.4.58',
);
const _appBuild = String.fromEnvironment(
  'CLOVERTAP_BUILD_NUMBER',
  defaultValue: '69',
);

void _openSettings(BuildContext context, DeviceBook book) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => _SettingsPage(book)));
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage(this.book, {this.embedded = false});
  final DeviceBook book;
  final bool embedded;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  DeviceBook get book => widget.book;
  late Future<int> _cacheUsage = book.sessionCacheUsage();

  @override
  void didUpdateWidget(covariant _SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book != book) _cacheUsage = book.sessionCacheUsage();
  }

  String _languageName(BuildContext context, String preference) =>
      switch (preference) {
        'zh' => '简体中文',
        'en' => 'English',
        'ja' => '日本語',
        _ => MobileCopy.followSystem.of(context),
      };

  Future<void> _chooseLanguage(BuildContext context, DeviceBook book) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(MobileCopy.appLanguage.of(context)),
        children: [
          for (final value in const ['system', 'zh', 'en', 'ja'])
            ListTile(
              title: Text(_languageName(context, value)),
              selected: value == book.language,
              trailing: value == book.language ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, value),
            ),
        ],
      ),
    );
    if (choice != null && context.mounted) {
      await _showFailure(context, book.setLanguage(choice),
          MobileCopy.couldNotSaveLanguageSettings.of(context));
    }
  }

  String _cacheSize(int bytes) => switch (bytes) {
        < 1024 => '$bytes B',
        < 1048576 => '${(bytes / 1024).toStringAsFixed(1)} KB',
        _ => '${(bytes / 1048576).toStringAsFixed(1)} MB',
      };

  Future<void> _manageCache() async {
    final usage = book.sessionCacheUsage();
    final clear = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  MobileCopy.localSessionCache.of(context),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder<int>(
                future: usage,
                builder: (context, size) => Semantics(
                  liveRegion: true,
                  child: Text(
                    size.hasError
                        ? MobileCopy.storageUsageUnavailable.of(context)
                        : size.hasData
                            ? MobileCopy.storageUsed
                                .of(context, [_cacheSize(size.data!)])
                            : MobileCopy.calculatingStorageUsage.of(context),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(MobileCopy.cacheHelp.of(context)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(MobileCopy.clearLocalSessionCache.of(context)),
              ),
            ],
          ),
        ),
      ),
    );
    if (clear != true || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(MobileCopy.clearLocalSessionCache.of(context)),
        content: Text(MobileCopy.clearLocalSessionCacheHelp.of(context)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MobileCopy.cancel.of(context)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(MobileCopy.clearCacheAction.of(context)),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _showFailure(context, () async {
        await book.clearSessionCache();
        if (mounted) {
          final usage = book.sessionCacheUsage();
          setState(() {
            _cacheUsage = usage;
          });
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(MobileCopy.localSessionCacheCleared.of(context)),
          ));
        }
      }(), MobileCopy.couldNotClearLocalSessionCache.of(context));
    }
  }

  Widget _groupTitle(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              color: _colors(context).muted,
              fontSize: 13,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );

  String? _notificationStatus(SessionFollows follows) {
    if (!follows.ready) return null;
    final status = follows.capabilities;
    if (!status.enabled) return MobileCopy.off.current;
    return status.runningEnabled && status.completedEnabled
        ? MobileCopy.allowed.current
        : MobileCopy.allowedSomeCategoriesOff.current;
  }

  @override
  Widget build(BuildContext context) {
    final embedded = widget.embedded;
    final android = Theme.of(context).platform == TargetPlatform.android;
    final follows = android ? SessionFollowsScope.of(context) : null;
    final title = MobileCopy.settings.of(context);
    final content = SafeArea(
      top: embedded,
      bottom: !embedded,
      child: ListenableBuilder(
        listenable: Listenable.merge([follows, book]),
        builder: (context, _) {
          final notificationStatus =
              follows == null ? null : _notificationStatus(follows);
          return ListView(
            padding: EdgeInsets.fromLTRB(cloverPageInset(context),
                embedded ? 28 : 0, cloverPageInset(context), 20),
            children: [
              if (embedded)
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: cloverHeading(32).copyWith(
                      color: _colors(context).ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              _groupTitle(context, MobileCopy.appearance.of(context)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final appearance in CloverAppearance.values) ...[
                    if (appearance == CloverAppearance.dark)
                      const SizedBox(width: 5),
                    Expanded(
                      child: _AppearanceChoice(
                        appearance: appearance,
                        moe: book.theme == CloverTheme.moe,
                        selected: book.appearance == appearance,
                        onPressed: book.loading || book.loadFailed
                            ? null
                            : () => _showFailure(
                                  context,
                                  book.setAppearance(appearance),
                                  MobileCopy.couldNotSaveAppearance.of(context),
                                ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              _PreferencePanel(hasAppearanceChoices: true, children: [
                _SettingsRow(
                  icon: Icons.auto_awesome_outlined,
                  title: MobileCopy.cardMotion.of(context),
                  value: book.portraitMotionSeconds == 0
                      ? MobileCopy.off.of(context)
                      : _portraitMotionLabel(
                          context, book.portraitMotionSeconds),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _CardDeckSettingsPage(book),
                    ),
                  ),
                ),
                if (android)
                  AppIconSetting(
                    channel: _appIconChannel,
                    previewAssetPrefix: 'assets/branding/launcher_',
                    scope: MobileCopy.phoneHomeScreen.of(context),
                    pickerPage: true,
                    rowBuilder: (title, dark, status, onTap) => _SettingsRow(
                      icon: Icons.grid_view_outlined,
                      title: title,
                      value: switch (dark) {
                        true => MobileCopy.darkAppearance.of(context),
                        false => MobileCopy.lightAppearance.of(context),
                        null => status,
                      },
                      onTap: onTap,
                    ),
                  ),
              ]),
              _groupTitle(context, MobileCopy.generalSettings.of(context)),
              _PreferencePanel(children: [
                _SettingsRow(
                  icon: Icons.translate_outlined,
                  title: MobileCopy.appLanguage.of(context),
                  value: _languageName(context, book.language),
                  onTap: book.loading || book.loadFailed
                      ? null
                      : () => _chooseLanguage(context, book),
                ),
              ]),
              if (android) ...[
                _groupTitle(context, MobileCopy.notifications.of(context)),
                _PreferencePanel(children: [
                  _SettingsRow(
                    icon: Icons.notifications_none,
                    title: MobileCopy.systemNotifications.of(context),
                    value: notificationStatus,
                    onTap: () => _showFailure(
                      context,
                      (follows?.notices ?? const AndroidFollowNotices())
                          .openSettings(),
                      MobileCopy.couldNotOpenNotificationSettings.of(context),
                    ),
                  ),
                  _SettingsRow(
                    icon: Icons.sensors_outlined,
                    title: MobileCopy.backgroundConnectionAndNotifications
                        .of(context),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                          builder: (_) => const _BackgroundConnectionPage()),
                    ),
                  ),
                ]),
              ],
              _groupTitle(context, MobileCopy.dataAndVersion.of(context)),
              _PreferencePanel(children: [
                FutureBuilder<int>(
                  future: _cacheUsage,
                  builder: (context, snapshot) => _SettingsRow(
                    icon: Icons.storage_outlined,
                    title: MobileCopy.localSessionCache.of(context),
                    value: snapshot.hasData ? _cacheSize(snapshot.data!) : null,
                    onTap: _manageCache,
                  ),
                ),
                _SettingsRow(
                  icon: Icons.info_outline,
                  title: MobileCopy.aboutClovertap.of(context),
                  value: _appVersion,
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => CloverAboutPage(
                        version: _appVersion,
                        buildNumber: _appBuild,
                        onOpenExternal: (url) => launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              _PreferencePanel(children: [
                SwitchListTile(
                  secondary: const _SettingsIcon(Icons.view_agenda_outlined),
                  title: Text(MobileCopy.simpleLayout.of(context)),
                  value: book.theme == CloverTheme.minimal,
                  onChanged: book.loading || book.loadFailed
                      ? null
                      : (enabled) => _showFailure(
                            context,
                            book.setTheme(enabled
                                ? CloverTheme.minimal
                                : CloverTheme.moe),
                            MobileCopy.couldNotSaveTheme.of(context),
                          ),
                ),
              ]),
            ],
          );
        },
      ),
    );
    if (embedded) return content;
    return Scaffold(appBar: AppBar(title: Text(title)), body: content);
  }
}

class _PreferencePanel extends StatelessWidget {
  const _PreferencePanel({
    required this.children,
    this.hasAppearanceChoices = false,
  });

  final List<Widget> children;
  final bool hasAppearanceChoices;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    return ListTileTheme.merge(
      contentPadding: const EdgeInsets.symmetric(horizontal: 13),
      minLeadingWidth: 25,
      minTileHeight: 49,
      minVerticalPadding: 4,
      horizontalTitleGap: 9,
      iconColor: colors.muted,
      titleTextStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colors.ink,
            fontSize: 14,
            height: 1.45,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            Material(
              color: colors.surface,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(
                    index == 0 && !hasAppearanceChoices ? 18 : 6),
                bottom: Radius.circular(index == children.length - 1 ? 18 : 6),
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
            const SizedBox(height: 3),
          ],
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    this.value,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    return ListTile(
      leading: _SettingsIcon(icon),
      title: Row(
        children: [
          Expanded(flex: 3, child: Text(title)),
          if (value case final text?) ...[
            const SizedBox(width: 9),
            Expanded(
              flex: 2,
              child: Text(
                text,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
          const SizedBox(width: 9),
          Icon(Icons.chevron_right, size: 13, color: colors.muted),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _SettingsIcon extends StatelessWidget {
  const _SettingsIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    return SizedBox.square(
      dimension: 25,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.group,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 16, color: colors.muted),
      ),
    );
  }
}

class _AppearanceChoice extends StatelessWidget {
  const _AppearanceChoice({
    required this.appearance,
    required this.moe,
    required this.selected,
    required this.onPressed,
  });

  final CloverAppearance appearance;
  final bool moe;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = appearance == CloverAppearance.dark;
    final colors = _colors(context);
    final previewBackground = Color(dark ? 0xff292a2f : 0xfff1f1f4);
    final previewInk = Color(dark ? 0xffb4b6bd : 0xff7b7e85);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        key: ValueKey('appearance-${appearance.name}'),
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.all(9),
          backgroundColor: selected ? colors.tint : colors.surface,
          foregroundColor: colors.ink,
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
          side: BorderSide(
              color: selected ? colors.accent : colors.line,
              width: selected ? 2 : 1),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: previewBackground,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: Row(
                      children: [
                        if (moe)
                          Image.asset(
                            'assets/character_art/xiaoye-${appearance.name}.webp',
                            width: 29,
                            height: 29,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                          )
                        else
                          Icon(
                            Icons.desktop_windows_outlined,
                            size: 29,
                            color: previewInk,
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: SizedBox(
                            width: (constraints.maxWidth - 16) * .34,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AppearanceSampleLine(
                                    ink: previewInk, height: 3),
                                const SizedBox(height: 3.4),
                                _AppearanceSampleLine(
                                    ink: previewInk, height: 2.2),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text((dark
                          ? MobileCopy.darkAppearance
                          : MobileCopy.lightAppearance)
                      .of(context)),
                ),
                if (selected) const Icon(Icons.check, size: 16),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AppearanceSampleLine extends StatelessWidget {
  const _AppearanceSampleLine({required this.ink, required this.height});

  final Color ink;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(3),
        ),
      );
}

String _portraitMotionLabel(BuildContext context, int seconds) => seconds == 0
    ? MobileCopy.portraitMotionAutoOff.of(context)
    : MobileCopy.portraitMotionSeconds.of(context, [seconds]);

class _CardDeckSettingsPage extends StatelessWidget {
  const _CardDeckSettingsPage(this.book);

  final DeviceBook book;

  Future<void> _choosePortraitMotion(BuildContext context) async {
    final seconds = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(MobileCopy.portraitMotionInterval.of(context)),
        children: [
          for (final value in DeviceBook.portraitMotionOptions)
            ListTile(
              title: Text(_portraitMotionLabel(context, value)),
              selected: value == book.portraitMotionSeconds,
              trailing: value == book.portraitMotionSeconds
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, value),
            ),
        ],
      ),
    );
    if (seconds != null && context.mounted) {
      await _showFailure(
        context,
        book.setPortraitMotionSeconds(seconds),
        MobileCopy.couldNotSavePortraitMotion.of(context),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(MobileCopy.cardMotion.of(context))),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: book,
            builder: (context, _) {
              final enabled = !book.loading && !book.loadFailed;
              return ListView(
                padding: const EdgeInsets.only(bottom: 20),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: CloverPanel(
                      child: SizedBox(
                        height: 112,
                        child: CloverToolBackdrop(
                          toolId: 'codex',
                          alignment: Alignment.center,
                          animateCodex: true,
                          portraitMotion: book.portraitMotion,
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.animation),
                    title: Text(MobileCopy.portraitMotionInterval.of(context)),
                    subtitle: Text(
                      _portraitMotionLabel(context, book.portraitMotionSeconds),
                    ),
                    enabled: enabled,
                    onTap:
                        enabled ? () => _choosePortraitMotion(context) : null,
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.touch_app_outlined),
                    title: Text(MobileCopy.portraitMotionTap.of(context)),
                    value: book.portraitMotionOnTap,
                    onChanged: enabled
                        ? (value) => _showFailure(
                              context,
                              book.setPortraitMotionOnTap(value),
                              MobileCopy.couldNotSavePortraitMotion.of(context),
                            )
                        : null,
                  ),
                ],
              );
            },
          ),
        ),
      );
}

class _BackgroundConnectionPage extends StatefulWidget {
  const _BackgroundConnectionPage();

  @override
  State<_BackgroundConnectionPage> createState() =>
      _BackgroundConnectionPageState();
}

class _BackgroundConnectionPageState extends State<_BackgroundConnectionPage>
    with WidgetsBindingObserver {
  late Future<BackgroundConnectionStatus> _status;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _status = AndroidFollowNotices.backgroundStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {
        _status = AndroidFollowNotices.backgroundStatus();
      });
    }
  }

  Future<void> _openBatterySettings() async {
    setState(() => _opening = true);
    final opened = await AndroidFollowNotices.openBatterySettings();
    if (!mounted) return;
    setState(() => _opening = false);
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(MobileCopy.batterySettingsManual.of(context))),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(
                MobileCopy.backgroundConnectionAndNotifications.of(context))),
        body: SafeArea(
          child: FutureBuilder<BackgroundConnectionStatus>(
            future: _status,
            builder: (context, snapshot) {
              final status = snapshot.data;
              final watch = switch (status) {
                BackgroundConnectionStatus(watching: true) =>
                  MobileCopy.backgroundWatchActive,
                BackgroundConnectionStatus(paused: true) =>
                  MobileCopy.backgroundMonitoringPaused,
                BackgroundConnectionStatus(watching: false) =>
                  MobileCopy.backgroundWatchInactive,
                _ => MobileCopy.statusUnconfirmed,
              };
              final battery = switch (status?.batteryExempt) {
                true => MobileCopy.batteryOptimizationExempt,
                false => MobileCopy.batteryOptimizationApplies,
                null => MobileCopy.statusUnconfirmed,
              };
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(MobileCopy.backgroundWatchStatus.of(context)),
                    subtitle: Text(watch.of(context)),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(MobileCopy.batteryOptimization.of(context)),
                    subtitle: Text(battery.of(context)),
                  ),
                  OutlinedButton.icon(
                    onPressed: _opening ? null : _openBatterySettings,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(MobileCopy.openBatterySettings.of(context)),
                  ),
                  const SizedBox(height: 16),
                  Text(MobileCopy.backgroundConnectionHelp.of(context)),
                ],
              );
            },
          ),
        ),
      );
}
