part of 'main.dart';

const _appIconChannel = MethodChannel('clovertap/app_icon');

const _appVersion = String.fromEnvironment(
  'CLOVERTAP_VERSION',
  defaultValue: '0.4.16',
);
const _appBuild = String.fromEnvironment(
  'CLOVERTAP_BUILD_NUMBER',
  defaultValue: '27',
);

void _openSettings(BuildContext context) {
  Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const _SettingsPage()));
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage();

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
              Text('本机会话缓存', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              FutureBuilder<int>(
                future: usage,
                builder: (context, size) => _meta(
                  context,
                  size.hasError
                      ? '暂时无法统计占用'
                      : size.hasData
                          ? '已占用 ${_cacheSize(size.data!)}'
                          : '正在统计占用',
                ),
              ),
              const SizedBox(height: 8),
              const Text('缓存用于离线查看已经读到的会话内容。'),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('清除本机会话缓存'),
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
          ).showSnackBar(const SnackBar(content: Text('本机会话缓存已清除')));
        }
      }(), '本机会话缓存清除失败');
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
    if (!status.enabled) return '已关闭';
    return status.runningEnabled && status.completedEnabled
        ? '已允许'
        : '已允许 · 有类别关闭';
  }

  @override
  Widget build(BuildContext context) {
    final follows = Theme.of(context).platform == TargetPlatform.android
        ? _FollowScope.of(context)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([follows]),
          builder: (context, _) {
            final notificationStatus =
                follows == null ? null : _notificationStatus(follows);
            return ListView(
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                if (Theme.of(context).platform == TargetPlatform.android) ...[
                  _groupTitle(context, '外观'),
                  const AppIconSetting(
                    channel: _appIconChannel,
                    scope: '手机桌面',
                  ),
                  const Divider(),
                ],
                if (follows != null) ...[
                  _groupTitle(context, '通知'),
                  ListTile(
                    title: const Text('系统通知'),
                    subtitle: notificationStatus == null
                        ? null
                        : Text(notificationStatus),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => _showFailure(
                      context,
                      follows.notices.openSettings(),
                      '系统通知设置无法打开',
                    ),
                  ),
                  const Divider(),
                ],
                _groupTitle(context, '数据与版本'),
                ListTile(
                  title: const Text('本机会话缓存'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _manageCache(context),
                ),
                ListTile(
                  title: const Text('关于三叶窗'),
                  subtitle: const Text('$_appVersion · 版本号 $_appBuild'),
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
