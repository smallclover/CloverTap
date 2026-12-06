part of 'main.dart';

const _appIconChannel = MethodChannel('clovertap/app_icon');

const _appVersion = String.fromEnvironment(
  'CLOVERTAP_VERSION',
  defaultValue: '0.4.30',
);
const _appBuild = String.fromEnvironment(
  'CLOVERTAP_BUILD_NUMBER',
  defaultValue: '41',
);

void _openSettings(BuildContext context, DeviceBook book) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => _SettingsPage(book)));
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage(this.book);
  final DeviceBook book;

  String _languageName(BuildContext context, String preference) => switch (preference) {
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
      await _showFailure(context, book.setLanguage(choice), MobileCopy.couldNotSaveLanguageSettings.of(context));
    }
  }

  String _cacheSize(int bytes) => switch (bytes) {
        < 1024 => '$bytes B',
        < 1048576 => '${(bytes / 1024).toStringAsFixed(1)} KB',
        _ => '${(bytes / 1048576).toStringAsFixed(1)} MB',
      };

  Future<void> _manageCache(BuildContext context) async {
    final usage = SessionCache.instance.usageBytes();
    final clear = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(MobileCopy.localSessionCache.of(context), style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              FutureBuilder<int>(
                future: usage,
                builder: (context, size) => _meta(
                  context,
                  size.hasError
                      ? MobileCopy.storageUsageUnavailable.of(context)
                      : size.hasData
                          ? MobileCopy.storageUsed.of(context, [_cacheSize(size.data!)])
                          : MobileCopy.calculatingStorageUsage.of(context),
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
    if (clear == true && context.mounted) {
      await _showFailure(context, () async {
        await SessionCache.instance.clear();
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar( SnackBar(content: Text(MobileCopy.localSessionCacheCleared.of(context))));
        }
      }(), MobileCopy.couldNotClearLocalSessionCache.of(context));
    }
  }

  Widget _groupTitle(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: _colors(context).muted,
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
    final follows = Theme.of(context).platform == TargetPlatform.android
        ? _FollowScope.of(context)
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(MobileCopy.settings.of(context))),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([follows, book]),
          builder: (context, _) {
            final notificationStatus =
                follows == null ? null : _notificationStatus(follows);
            return ListView(
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                ListTile(
                    leading: const Icon(Icons.language),
                    title: Text(MobileCopy.appLanguage.of(context)),
                    subtitle: Text(_languageName(context, book.language)),
                    onTap: book.loading || book.loadFailed ? null : () => _chooseLanguage(context, book),
                  ),
                if (Theme.of(context).platform == TargetPlatform.android) ...[
                  _groupTitle(context, MobileCopy.appearance.of(context)),
                   AppIconSetting(
                    channel: _appIconChannel,
                    scope: MobileCopy.phoneHomeScreen.of(context),
                    previewAssetPrefix: 'assets/branding/launcher_',
                  ),
                  const Divider(),
                ],
                if (follows != null) ...[
                  _groupTitle(context, MobileCopy.notifications.of(context)),
                  ListTile(
                    title: Text(MobileCopy.systemNotifications.of(context)),
                    subtitle: notificationStatus == null
                        ? null
                        : Text(notificationStatus),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => _showFailure(
                      context,
                      follows.notices.openSettings(),
                      MobileCopy.couldNotOpenNotificationSettings.of(context),
                    ),
                  ),
                  const Divider(),
                ],
                _groupTitle(context, MobileCopy.dataAndVersion.of(context)),
                ListTile(
                  title: Text(MobileCopy.localSessionCache.of(context)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _manageCache(context),
                ),
                ListTile(
                  title: Text(MobileCopy.aboutClovertap.of(context)),
                  subtitle: Text(MobileCopy.buildVersion.of(context, [_appVersion, _appBuild])),
                  trailing: const Icon(Icons.chevron_right),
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
              ],
            );
          },
        ),
      ),
    );
  }
}
