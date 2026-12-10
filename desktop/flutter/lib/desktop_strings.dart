import 'dart:ui' show Locale;
import 'package:intl/intl.dart';

class DesktopStrings {
  const DesktopStrings(this.locale);
  final Locale locale;
  String _pick(String zh, String en, String ja) =>
      switch (locale.languageCode) {
        'zh' => zh,
        'ja' => ja,
        _ => en,
      };

  String generatedPhone(Object? suffix) =>
      _pick('手机 · $suffix', 'Phone · $suffix', '端末 · $suffix');

  String get overviewIntro => _pick(
    '在手机上查看这台电脑共享的会话。',
    'See sessions shared by this computer on your phone.',
    'この PC で共有したセッションをスマートフォンで確認できます。',
  );
  String get toolsIntro => _pick(
    '选择要共享的工具、来源和项目。',
    'Choose the tools, sources and projects to share.',
    '共有するツール、ソース、プロジェクトを選択します。',
  );
  String get phonesIntro => _pick(
    '查看配对及每台手机的连接权限。',
    'Review paired phones and their connection permissions.',
    'ペアリング済み端末と接続権限を確認します。',
  );
  String get settingsIntro => _pick(
    '设置外观、语言和这台电脑的连接。',
    'Set the appearance, language and connections for this computer.',
    'この PC の外観、言語、接続を設定します。',
  );
  String get manageSharing => _pick('管理共享', 'Manage sharing', '共有を管理');
  String get manageDevices => _pick('管理手机', 'Manage phones', '端末を管理');
  String get online => _pick('在线', 'Online', 'オンライン');
  String get offline => _pick('离线', 'Offline', 'オフライン');
  String get xiaoye => _pick('小叶报信', 'Xiaoye', '小葉');
  String get palette => _pick('色调', 'Palette', '配色');
  String paletteName(String id) => switch (id) {
    'apricot' => _pick('暖杏绿', 'Apricot', 'アプリコット'),
    'mist' => _pick('雾白蓝', 'Blue mist', 'ブルーミスト'),
    'lilac' => _pick('柔雾紫', 'Lilac', 'ライラック'),
    _ => _pick('手机萌主题', 'Mobile playful', 'モバイルのテーマ'),
  };
  String get colorMode => _pick('明暗模式', 'Color mode', '明るさ');
  String brightnessName(String id) => switch (id) {
    'light' => _pick('浅色', 'Light', 'ライト'),
    'dark' => _pick('深色', 'Dark', 'ダーク'),
    _ => system,
  };
  String get reduceMotion => _pick('减少动态效果', 'Reduce motion', '動きを減らす');
  String get motionHint => _pick(
    '停用角色回应与界面过渡。系统的减少动态效果偏好也会生效。',
    'Disables character responses and transitions. Your system preference also applies.',
    'キャラクターの反応や画面の動きを無効にします。システム設定も反映されます。',
  );
  String get refreshed => _pick('已刷新', 'Refreshed', '更新しました');
  String get startRequested =>
      _pick('已请求启动服务', 'Service startup requested', 'サービスの起動を要求しました');
  String get previousPhones =>
      _pick('上次读取的配对记录', 'Last known paired phones', '前回取得したペアリング情報');
  String get overview => _pick("概览", "Overview", "概要");

  String get tools => _pick("本机工具", "Local tools", "ローカルツール");

  String get settings => _pick("设置", "Settings", "設定");

  String get localComputer => _pick("本机", "This computer", "この PC");

  String get refresh => _pick("刷新", "Refresh", "更新");

  String get hideToTray => _pick("收起到托盘", "Hide to tray", "トレイに格納");

  String get remoteReady => _pick("Iroh 已就绪", "Iroh is ready", "Iroh 接続準備完了");

  String get remoteStarting =>
      _pick("Iroh 正在连接", "Connecting to Iroh", "Iroh に接続中");

  String get remoteStopped =>
      _pick("远程已停止", "Remote access stopped", "リモート接続は停止中");

  String get remoteUnavailable =>
      _pick("远程暂不可用", "Remote access unavailable", "リモート接続は利用できません");

  String get portBusy =>
      _pick("端口被其他程序占用", "Another app is using the port", "他のアプリがポートを使用しています");

  String get checkingService =>
      _pick("正在确认电脑服务", "Checking the service…", "サービスを確認中…");

  String get checkFailed =>
      _pick("无法确认电脑服务", "Couldn’t check the service", "サービスを確認できません");

  String get serviceRunning =>
      _pick("电脑服务运行中", "Service running", "サービスは実行中です");

  String get serviceStarting =>
      _pick("电脑服务启动中", "Starting the service…", "サービスを起動中…");

  String get serviceStopped =>
      _pick("电脑服务已停止", "Service stopped", "サービスは停止中です");

  String get lanUnavailable =>
      _pick("局域网暂不可用", "LAN unavailable", "LAN は利用できません");

  String get lanReady => _pick("局域网可用", "LAN available", "LAN 接続可能");

  String get pair => _pick("配对手机", "Pair a phone", "スマートフォンをペアリング");

  String get stopService => _pick("停止服务", "Stop service", "サービスを停止");

  String get startService => _pick("启动服务", "Start service", "サービスを起動");

  String get pairedDevices => _pick("配对设备", "Paired devices", "ペアリング済み端末");
  String get manageAllPhones =>
      _pick("管理所有设备", "Manage all devices", "すべての端末を管理");
  String get permissionUnknown => _pick("未知", "Unknown", "不明");
  String get connectionUnknown =>
      _pick("最近连接时间未知", "Last connection time unknown", "前回の接続日時は不明");

  String get pairedPhones => _pick("已配对手机", "Paired phones", "ペアリング済みの端末");

  String get manageTools => _pick("管理工具", "Manage tools", "ツールを管理");

  String get revokedAll => _pick(
    "已撤销全部手机授权",
    "Access revoked for all phones",
    "すべての端末のアクセス権を取り消しました",
  );

  String get unboundAll => _pick(
    "已解除全部手机配对，待用二维码已失效",
    "All phones unpaired. Pending QR codes have expired.",
    "すべての端末のペアリングを解除しました。発行済みの QR コードは無効です。",
  );

  String get httpsDomain => _pick(
    "请输入 HTTPS 域名，可带端口",
    "Enter an HTTPS domain, optionally with a port",
    "HTTPS のドメインを入力してください（ポート指定可）",
  );

  String get relayFailed => _pick(
    "未收到 Iroh 中继握手响应，请检查网络、HTTPS 证书和中继配置。",
    "No handshake response from the Iroh relay. Check the network, HTTPS certificate and relay settings.",
    "Iroh リレーから応答がありません。ネットワーク、HTTPS 証明書、リレー設定を確認してください。",
  );

  String get relayTestFailed => _pick(
    "无法运行中继测试，请确认本机发行文件完整。",
    "Couldn’t test the relay. Check that all application files are installed.",
    "リレーをテストできません。アプリのファイルがすべて揃っているか確認してください。",
  );

  String get relayTitle => _pick("远程中继", "Remote relay", "リモートリレー");

  String get officialIroh => _pick("Iroh 官方", "Official Iroh", "Iroh 公式");

  String get customIroh => _pick("自建 Iroh", "Self-hosted Iroh", "自前の Iroh");

  String get relayAddress =>
      _pick("Iroh 中继地址", "Iroh relay address", "Iroh リレーのアドレス");

  String get relayReconnect => _pick(
    "保存后会重新连接。已绑定手机可在下一次联机时更新地址。",
    "Saving reconnects the service. Paired phones can update the address the next time they connect.",
    "保存するとサービスが再接続します。ペアリング済みの端末は次の接続時にアドレスを更新できます。",
  );

  String get cancel => _pick("取消", "Cancel", "キャンセル");

  String get testing => _pick("正在测试…", "Testing…", "テスト中…");

  String get testConnection => _pick("测试连接", "Test connection", "接続をテスト");

  String get save => _pick("保存", "Save", "保存");

  String get unknownTool => _pick("未知工具", "Unknown tool", "不明なツール");

  String get ready => _pick("可用", "Available", "利用可能");

  String get empty => _pick("暂无会话", "No sessions yet", "セッションはまだありません");

  String get unavailable => _pick("暂不可用", "Unavailable", "利用できません");

  String get authFailed => _pick("认证失败", "Authentication failed", "認証失敗");

  String get indexing => _pick("读取中", "Loading…", "読み込み中…");

  String get disabled => _pick("已停用", "Disabled", "無効");

  String get pending => _pick("等待检测", "Awaiting check", "確認待ち");

  String get localOpenCode =>
      _pick("本机 OpenCode API", "Local OpenCode API", "ローカルの OpenCode API");

  String get localDeepSeek => _pick(
    "本机 DeepSeek Harness 数据目录",
    "Local DeepSeek Harness data folder",
    "この PC の DeepSeek Harness データフォルダー",
  );

  String get localCodex => _pick(
    "本机 Codex 数据目录",
    "Local Codex data folder",
    "この PC の Codex データフォルダー",
  );

  String get localSource => _pick("本机数据源", "Local data source", "ローカルのデータソース");

  String get inheritScope =>
      _pick("沿用共享项目范围", "Uses the existing shared projects", "既存の共有範囲を使用");

  String get noTools =>
      _pick("尚未添加工具。", "No tools added yet.", "ツールはまだ追加されていません。");

  String get configure => _pick("配置", "Configure", "設定する");

  String get addTool => _pick("添加工具", "Add tool", "ツールを追加");

  String get afterAdd => _pick(
    "添加工具后，可以选择要共享的项目或工作区。",
    "Add a tool to choose which projects or workspaces to share.",
    "ツールを追加すると、共有するプロジェクトやワークスペースを選べます。",
  );

  String get disable => _pick("停用", "Disable", "無効にする");

  String get enable => _pick("启用", "Enable", "有効にする");

  String get removeToolBody => _pick(
    "手机将停止显示这个工具。",
    "This tool will disappear from paired phones.",
    "このツールは端末に表示されなくなります。",
  );

  String get sharedProjects => _pick("共享项目", "Shared projects", "共有プロジェクト");

  String get addFolder => _pick("添加目录", "Add folder", "フォルダーを追加");

  String get noFolders => _pick(
    "还没有共享目录。选择项目后，手机可以查看其中的会话。",
    "No shared folders yet. Choose a project to make its sessions visible on your phone.",
    "共有フォルダーはまだありません。プロジェクトを選ぶと、端末でセッションを閲覧できます。",
  );

  String get removeFolder =>
      _pick("移除共享目录", "Remove shared folder", "共有フォルダーを削除");

  String get stopSharing =>
      _pick("停止共享这个目录？", "Stop sharing this folder?", "このフォルダーの共有を停止しますか？");

  String get confirm => _pick("确认", "Confirm", "確認");

  String get appearance => _pick("外观", "Appearance", "外観");

  String get theme => _pick("界面主题", "Theme", "テーマ");

  String get playful => _pick("萌主题", "Playful", "かわいいテーマ");

  String get minimal => _pick("极简黑白", "Minimal monochrome", "シンプルな白黒");

  String get iconScope => _pick(
    "窗口、系统托盘和品牌区",
    "Window, system tray and app header",
    "ウィンドウ、システムトレイ、アプリのロゴ",
  );

  String get connections =>
      _pick("连接与服务", "Connections and service", "接続とサービス");

  String get lan => _pick("局域网", "LAN", "LAN");

  String get noLanAddress =>
      _pick("暂无可用的局域网地址", "No LAN address available", "利用可能な LAN アドレスはありません");

  String get remote => _pick("远程", "Remote", "リモート");

  String get relaySettings =>
      _pick("Iroh 中继设置", "Iroh relay settings", "Iroh リレー設定");

  String get defaultRelay =>
      _pick("Iroh 官方中继（默认）", "Official Iroh relay (default)", "Iroh 公式リレー（既定）");

  String get relayExplanation => _pick(
    "Iroh 会尝试直连，也可经中继传输，两种路径均使用手机的远程权限。",
    "Iroh tries a direct connection and can also use a relay. Both use the phone’s remote access permissions.",
    "Iroh は直接接続を試みます。リレー経由でも接続できます。どちらにも端末のリモートアクセス権が適用されます。",
  );

  String get about => _pick("关于", "About", "このアプリについて");

  String get aboutApp => _pick("关于三叶窗", "About CloverTap", "CloverTap について");

  String get exitApp => _pick("退出三叶窗", "Quit CloverTap", "CloverTap を終了");

  String get exitQuestion =>
      _pick("退出三叶窗？", "Quit CloverTap?", "CloverTap を終了しますか？");

  String get exitBody => _pick(
    "此电脑的监控服务会停止。",
    "The monitoring service on this computer will stop.",
    "この PC のモニタリングサービスが停止します。",
  );

  String get notices => _pick(
    "Windows 第三方许可",
    "Windows third-party licenses",
    "Windows 版のサードパーティライセンス",
  );

  String get dependencies => _pick(
    "Flutter 与 Dart 依赖",
    "Flutter and Dart dependencies",
    "Flutter と Dart の依存パッケージ",
  );

  String get licenseFailed => _pick(
    "无法读取该许可文件。",
    "Couldn’t read this license file.",
    "ライセンスファイルを読み込めません。",
  );

  String get loading => _pick("正在读取…", "Loading…", "読み込み中…");

  String get startToManage => _pick(
    "启动本机服务后可管理手机",
    "Start the service to manage paired phones",
    "端末を管理するにはサービスを起動してください",
  );

  String get loadingPhones =>
      _pick("正在读取绑定", "Loading paired phones…", "ペアリング情報を読み込み中…");

  String get noPhones =>
      _pick("还没有配对手机", "No paired phones yet", "ペアリング済みの端末はありません");

  String get revokeAll =>
      _pick("撤销全部手机授权", "Revoke access for all phones", "すべての端末のアクセス権を取り消す");

  String get revokeAllHint => _pick(
    "保留绑定，关闭两条通道的读取和发送权限。可随时恢复。",
    "Keep phones paired and turn off reading and sending on both connections. You can restore access anytime.",
    "ペアリングを維持したまま、LAN とリモート両方の読み取り・送信権限を無効にします。権限はいつでも戻せます。",
  );

  String get revokeAllQuestion => _pick(
    "撤销全部手机授权？",
    "Revoke access for all phones?",
    "すべての端末のアクセス権を取り消しますか？",
  );

  String get revokeAllBody => _pick(
    "所有已配对手机将失去读取和发送权限。手机可以离线查看此前缓存的内容。",
    "All paired phones will lose permission to read and send. Previously cached content will remain available offline.",
    "すべての端末で読み取りと送信ができなくなります。保存済みの内容はオフラインで閲覧できます。",
  );

  String get revoke => _pick("撤销授权", "Revoke access", "権限を取り消す");

  String get unpairAll =>
      _pick("解除全部手机配对", "Unpair all phones", "すべての端末のペアリングを解除");

  String get unpairAllHint => _pick(
    "删除所有绑定并取消待用二维码。再次连接需要扫码。",
    "Remove all pairings and cancel pending QR codes. Phones will need to scan a new code to reconnect.",
    "すべてのペアリングを解除し、発行済みの QR コードを無効にします。再接続にはスキャンが必要です。",
  );

  String get unpairAllQuestion =>
      _pick("解除全部手机配对？", "Unpair all phones?", "すべての端末のペアリングを解除しますか？");

  String get unpairAllBody => _pick(
    "所有已配对手机都需要重新扫码。已生成的待用二维码将立即失效。",
    "All paired phones will need to scan a new code. Pending QR codes will expire immediately.",
    "すべての端末で再スキャンが必要です。発行済みの QR コードはすぐに無効になります。",
  );

  String get unpair => _pick("解除配对", "Unpair", "ペアリングを解除");

  String get readWrite => _pick("读写", "Read and write", "読み書き");

  String get readOnly => _pick("只读", "Read only", "読み取り専用");

  String get noAccess => _pick("无权限", "No access", "権限なし");

  String get neverConnected =>
      _pick("尚无成功连接", "No successful connections yet", "接続履歴はありません");

  String get renameLocally =>
      _pick("本机改名", "Rename on this computer", "この PC で名前を変更");

  String get revokeMenu => _pick("撤销授权…", "Revoke access…", "権限を取り消す…");

  String get unpairMenu => _pick("解除配对…", "Unpair…", "ペアリングを解除…");

  String get allowWrites =>
      _pick("允许读写", "Allow reading and writing", "読み書きを許可");

  String get allowWritesBody => _pick(
    "手机可以在已共享的 Codex 原会话发送任务和答复本人发起的互动。工具可能修改文件。审批沿用本机限制，需要桌面处理的审批仍由本人在桌面确认。",
    "The phone can send tasks in shared Codex sessions and respond to interactions it initiated. Tools may change files. Local approval rules still apply. Requests that require desktop approval must be confirmed on this computer.",
    "端末から共有中の Codex セッションにタスクを送り、その端末で開始したやり取りに応答できます。ツールがファイルを変更する場合があります。この PC の承認設定が適用され、デスクトップでの承認が必要な操作は引き続きこの PC で確認します。",
  );

  String get revokeBody => _pick(
    "这台手机的局域网和远程权限都将关闭。绑定保留，可在电脑重新授权。",
    "This phone will lose LAN and remote access. It stays paired, so you can restore access on this computer.",
    "この端末の LAN とリモートの権限を取り消します。ペアリングは維持され、この PC で再度許可できます。",
  );

  String get unpairBody => _pick(
    "这台手机的凭据立即失效。再次连接时需要重新扫码。",
    "This phone’s credentials will expire immediately. It must scan a new code to reconnect.",
    "この端末の認証情報はすぐに無効になります。再接続には新しい QR コードのスキャンが必要です。",
  );

  String get renameTitle =>
      _pick("在本机重命名", "Rename on this computer", "この PC で名前を変更");

  String get phoneName => _pick("手机名称", "Phone name", "端末名");

  String get discoverFailed => _pick(
    "自动发现暂时不可用，可以手动选择来源。",
    "Automatic discovery is unavailable. Choose a source manually.",
    "自動検出できません。ソースを手動で選択してください。",
  );

  String get absoluteFolder => _pick(
    "请输入本机绝对目录，或留空使用默认位置。",
    "Enter an absolute folder path or leave it blank to use the default.",
    "フォルダーの絶対パスを入力してください。空欄の場合は既定の場所を使用します。",
  );

  String get loopbackAddress => _pick(
    "请输入本机回环 HTTP 地址，例如 http://127.0.0.1:4096。",
    "Enter a loopback HTTP address such as http://127.0.0.1:4096.",
    "http://127.0.0.1:4096 などのループバック HTTP アドレスを入力してください。",
  );

  String get found => _pick("本机已发现", "Found on this computer", "この PC で検出済み");

  String get missing =>
      _pick("默认位置未发现", "Not found in the default location", "既定の場所に見つかりません");

  String get manual => _pick("可手动配置", "Manual setup available", "手動で設定可能");

  String get added => _pick("已添加", "Already added", "追加済み");

  String get apiAddress =>
      _pick("本机 API 地址", "Local API address", "ローカル API アドレス");

  String get optionalFolder =>
      _pick("数据目录（可选）", "Data folder (optional)", "データフォルダー（任意）");

  String get defaultFolder =>
      _pick("默认数据目录", "Default data folder", "既定のデータフォルダー");

  String get loopbackHint => _pick(
    "仅连接本机回环 HTTP 地址。",
    "Only loopback HTTP addresses are supported.",
    "ループバック HTTP アドレスにのみ接続します。",
  );

  String get defaultHint => _pick(
    "留空使用工具的默认位置。",
    "Leave blank to use the tool’s default location.",
    "空欄にするとツールの既定の場所を使用します。",
  );

  String get browseFolder =>
      _pick("浏览数据目录", "Browse data folders", "データフォルダーを参照");

  String get authentication =>
      _pick("设置本机认证", "Set up local authentication", "ローカル認証を設定");

  String get username => _pick("用户名", "Username", "ユーザー名");

  String get password => _pick("密码", "Password", "パスワード");

  String get checkSource => _pick("检测来源", "Check source", "ソースを確認");

  String get recheck => _pick("重新检测", "Check again", "再確認");

  String get noProjects => _pick(
    "尚未发现项目。可以先保存工具，稍后添加共享目录并在这里勾选。",
    "No projects found. Save the tool, add a shared folder, then select it here.",
    "プロジェクトが見つかりません。先にツールを保存し、あとで共有フォルダーを追加してここで選択できます。",
  );

  String get ungroupedHelp => _pick(
    "DeepSeek Harness 未归入工作区的会话",
    "DeepSeek Harness sessions outside a workspace",
    "ワークスペースに属していない DeepSeek Harness セッション",
  );

  String get chooseTool => _pick("选择工具", "Choose a tool", "ツールを選択");

  String get bindAndShare =>
      _pick('绑定并共享全部', 'Bind and share all', 'すべて接続して共有');
  String get catalogSelectProjects =>
      _pick('选择项目', 'Select projects', 'プロジェクトを選択');
  String get manageBoundTool => _pick('管理', 'Manage', '管理');
  String get catalogBindingScope => _pick(
    '与有权限的配对手机共享当前和未来项目的会话。',
    'Share sessions from current and future projects with authorized paired phones.',
    '現在と今後のプロジェクトの会話を、権限のあるペアリング済み端末と共有します。',
  );
  String get openCodeBindingPending => _pick(
    '已绑定 OpenCode。请在管理工具中启动或连接本地服务，并按需配置认证。',
    'OpenCode is bound. Start or connect the local service from Manage tools and enter credentials if needed.',
    'OpenCode を接続しました。ツールの管理からローカルサービスを起動または接続し、必要に応じて認証情報を入力してください。',
  );
  String get shareAllProjectOption => _pick(
    '共享当前和未来的全部项目',
    'Share all current and future projects',
    '現在と今後のすべてのプロジェクトを共有する',
  );
  String get chooseInstallOrDataFolder =>
      _pick('手动选择目录', 'Choose folder manually', 'フォルダーを手動で選択');
  String get toolImportFolder => _pick(
    '选择工具的安装目录或数据目录',
    'Choose the tool installation or data folder',
    'ツールのインストール先またはデータフォルダーを選択',
  );
  String get unrecognizedToolFolder => _pick(
    '未能识别所选目录中的工具。请选择其安装目录或数据目录。',
    'No supported tool was identified in this folder. Choose its installation or data folder.',
    'このフォルダーでは対応ツールを識別できませんでした。インストール先またはデータフォルダーを選択してください。',
  );
  String get noInstalledTools => _pick(
    '未发现已安装的受支持工具。',
    'No supported installations were detected.',
    '対応するツールがインストールされていません。',
  );
  String get manualHistory =>
      _pick('手动导入会话', 'Import session history', '会話履歴をインポート');
  String get chooseMatchingTool => _pick(
    '此目录可能属于以下工具。请选择。',
    'Select the tool this folder belongs to.',
    'フォルダーに対応するツールを選択してください。',
  );
  String get changeToolLocation => _pick('更改来源', 'Change source', 'ソースを変更');
  String get openCodeServiceHelp => _pick(
    '请启动 OpenCode 本地服务（例如运行 opencode serve --port 4096）。如果服务需要认证，请填写凭据后重新检测。',
    'Start the local OpenCode service, for example with opencode serve --port 4096. If the service requires authentication, enter the credentials and check again.',
    'OpenCode のローカルサービスを起動してください。例 opencode serve --port 4096。認証が必要な場合は認証情報を入力して再確認してください。',
  );
  String get noBindingProjects => _pick(
    '当前没有可选择的项目。',
    'There are no projects to select yet.',
    '選択できるプロジェクトはまだありません。',
  );
  String get previouslySharedProject =>
      _pick('此前共享的项目', 'Previously shared project', '以前共有したプロジェクト');
  String previouslySharedProjectHint(String id) => _pick(
    '目前无法发现此项目 · $id',
    'This project is currently unavailable · $id',
    'このプロジェクトは現在利用できません · $id',
  );
  String previewModel(String model, bool configured) => configured
      ? _pick(
          '新会话默认模型 · $model',
          'Default for new sessions · $model',
          '新規会話の既定モデル · $model',
        )
      : _pick(
          '最近会话模型 · $model',
          'Latest session model · $model',
          '最近の会話モデル · $model',
        );
  String shareAllToolProjects(String tool) => _pick(
    '共享 $tool 当前及未来项目中的现有和新增会话。仅授予已有对应共享权限的配对手机。',
    'Share existing and new sessions from all current and future $tool projects with paired phones that have the corresponding access.',
    '現在および今後の $tool プロジェクトにある既存・新規会話を、対応する権限のあるペアリング済み端末と共有します。',
  );
  String shareSelectedToolProjects(String tool) => _pick(
    '只共享所选 $tool 项目中的现有和新增会话。其他项目之后需要单独勾选。',
    'Share existing and new sessions in the selected $tool projects. Select other projects separately as needed.',
    '選択した $tool プロジェクト内の既存・新規会話を共有します。他のプロジェクトは個別に選択してください。',
  );

  String get previewSource => _pick("预览来源", "Preview source", "ソースのプレビュー");

  String get back => _pick("上一步", "Back", "戻る");

  String get rediscover => _pick("重新发现", "Search again", "再検索");

  String get chooseProjects =>
      _pick("选择共享项目", "Choose projects to share", "共有するプロジェクトを選択");

  String get language => _pick("语言", "Language", "言語");

  String get system => _pick("跟随系统", "Follow system", "システム設定に従う");

  String get ungrouped => _pick("未分组", "Ungrouped", "未分類");

  String get saveLanguageFailed => _pick(
    "无法保存语言设置，请重试。",
    "Couldn’t save the language setting. Try again.",
    "言語設定を保存できません。もう一度お試しください。",
  );

  String get toolFolderTitle =>
      _pick("选择工具的数据目录", "Choose the tool’s data folder", "ツールのデータフォルダーを選択");

  String get sharedFolderTitle => _pick(
    "选择要与已配对手机共享的目录",
    "Choose a folder to share with paired phones",
    "ペアリング済みの端末と共有するフォルダーを選択",
  );

  String get openApp => _pick("打开三叶窗", "Open CloverTap", "CloverTap を開く");

  String get brand => _pick("三叶窗", "CloverTap", "CloverTap");

  String get windowTitle => _pick("三叶窗 · CloverTap", "CloverTap", "CloverTap");

  String pairedCount(int count) {
    final n = NumberFormat.decimalPattern(locale.toString()).format(count);
    return _pick(
      "已配对 $n 台",
      "$n paired ${count == 1 ? 'phone' : 'phones'}",
      "ペアリング済み $n 台",
    );
  }

  String scopeCount(int count) {
    final n = NumberFormat.decimalPattern(locale.toString()).format(count);
    return _pick(
      "共享 $n 个项目或工作区",
      "Sharing $n ${count == 1 ? 'project or workspace' : 'projects or workspaces'}",
      "プロジェクトまたはワークスペース $n 件を共有",
    );
  }

  String enabledStatus(String status) =>
      _pick("已启用 · $status", "Enabled · $status", "有効 · $status");

  String relayResponse(Object? host) => _pick(
    "已收到 Iroh 中继握手响应 · $host",
    "Iroh relay handshake received · $host",
    "Iroh リレーから応答がありました · $host",
  );

  String removeTool(String name) =>
      _pick("移除 $name", "Remove $name", "$name を削除");

  String removeToolQuestion(String name) =>
      _pick("移除 $name？", "Remove $name?", "$name を削除しますか？");

  String aboutVersion(String version) => _pick(
    "版本 $version · 作者、版权与开源许可",
    "Version $version · Author, copyright and licenses",
    "バージョン $version · 作者、著作権、ライセンス",
  );

  String lastConnection(String channel, String date, String time) => _pick(
    "最近连接 $channel · $date $time",
    "Last connected via $channel · $date $time",
    "前回の接続 · $channel · $date $time",
  );

  String phoneNumber(String suffix) =>
      _pick("编号 $suffix", "ID $suffix", "ID $suffix");

  String managePhone(String name) =>
      _pick("管理 $name", "Manage $name", "$name を管理");

  String channelPermission(String name, String channel) => _pick(
    "$name · ${channel}权限",
    "$name · $channel permissions",
    "$name · $channel の権限",
  );

  String current(String value) =>
      _pick("当前 · $value", "Current · $value", "現在 · $value");

  String grantQuestion(String name, String channel) => _pick(
    "允许 $name 通过${channel}读写？",
    "Allow $name to read and write via $channel?",
    "${name}に${channel}経由の読み書きを許可しますか？",
  );

  String revokeQuestion(String name) =>
      _pick("撤销 $name 的授权？", "Revoke access for $name?", "$name の権限を取り消しますか？");

  String unpairQuestion(String name) =>
      _pick("解除 $name 的配对？", "Unpair $name?", "$name のペアリングを解除しますか？");

  String defaultLocation(String path) =>
      _pick("默认位置：$path", "Default location: $path", "既定の場所：$path");

  String projectCount(int count) {
    final n = NumberFormat.decimalPattern(locale.toString()).format(count);
    return _pick(
      "$n 个项目",
      "$n ${count == 1 ? 'project' : 'projects'}",
      "プロジェクト $n 件",
    );
  }

  String sessionCount(int count) {
    final n = NumberFormat.decimalPattern(locale.toString()).format(count);
    return _pick(
      "$n 个会话",
      "$n ${count == 1 ? 'session' : 'sessions'}",
      "セッション $n 件",
    );
  }

  String ungroupedCount(int count) {
    final n = NumberFormat.decimalPattern(locale.toString()).format(count);
    return _pick("（$n 个未分组）", " ($n ungrouped)", "（未分類 $n 件）");
  }

  String chooseScope(String name) => _pick(
    "选择允许 $name 在手机上显示的项目。",
    "Choose which $name projects to show on your phone.",
    "端末で表示する $name のプロジェクトを選択してください。",
  );

  String alreadyShared(Object? root) =>
      _pick("$root · 已共享", "$root · Shared", "$root · 共有済み");

  String selectedCount(int count) {
    final n = NumberFormat.decimalPattern(locale.toString()).format(count);
    return _pick(
      "已选择 $n 个项目",
      "$n ${count == 1 ? 'project' : 'projects'} selected",
      "$n 件のプロジェクトを選択中",
    );
  }

  // Only known application diagnostics pass through this mapping.
  String diagnostic(String raw) => switch (raw) {
    "本机管理器启动失败。" => _pick(
      raw,
      "Couldn’t start the local service manager.",
      "ローカルサービス管理機能を起動できません。",
    ),
    "本机服务管理器已断开。" => _pick(
      raw,
      "The local service manager disconnected.",
      "ローカルサービス管理機能との接続が切れました。",
    ),
    "本机服务管理器未启动。" => _pick(
      raw,
      "The local service manager hasn’t started.",
      "ローカルサービス管理機能は起動していません。",
    ),
    "本机服务尚未就绪。" => _pick(
      raw,
      "The local service isn’t ready yet.",
      "ローカルサービスの準備ができていません。",
    ),
    "本机来源探测超时，请重试。" => _pick(
      raw,
      "The source check timed out. Try again.",
      "ソースの確認がタイムアウトしました。再試行してください。",
    ),
    "操作失败，请检查本机设置、文件权限及发行包。" => _pick(
      raw,
      "The operation failed. Check local settings, file permissions and application files.",
      "操作に失敗しました。ローカル設定、ファイルの権限、アプリのファイルを確認してください。",
    ),
    "读取地址无效。" => _pick(
      raw,
      "The requested address is invalid.",
      "読み取り先のアドレスが無効です。",
    ),
    "读取会话超时，请重试。" => _pick(
      raw,
      "Reading sessions timed out. Try again.",
      "セッションの読み取りがタイムアウトしました。再試行してください。",
    ),
    "端口应在 1024 到 65535 之间。" => _pick(
      raw,
      "Use a port between 1024 and 65535.",
      "1024～65535 のポートを指定してください。",
    ),
    "服务已退出，请检查项目设置和发行包后重试。" => _pick(
      raw,
      "The service exited. Check the project settings and application files, then try again.",
      "サービスが終了しました。プロジェクト設定とアプリのファイルを確認して再試行してください。",
    ),
    "工具的工作区授权无效。" => _pick(
      raw,
      "The tool’s workspace permissions are invalid.",
      "ツールのワークスペース権限が無効です。",
    ),
    "工具配置无效。" => _pick(raw, "The tool settings are invalid.", "ツールの設定が無効です。"),
    "工具数据暂不可用，请重新读取预览后设置共享范围。" => _pick(
      raw,
      "Tool data is unavailable. Refresh the preview before choosing what to share.",
      "ツールのデータを利用できません。プレビューを更新してから共有範囲を設定してください。",
    ),
    "来源或共享目录已经变化，请重新预览。" => _pick(
      raw,
      "The source or shared folders changed. Refresh the preview.",
      "ソースまたは共有フォルダーが変更されました。プレビューを更新してください。",
    ),
    "目录已变更，请刷新。" => _pick(
      raw,
      "The folder changed. Refresh to continue.",
      "フォルダーが変更されました。更新してください。",
    ),
    "内容暂时不可用，请刷新。" => _pick(
      raw,
      "This content is unavailable. Refresh to try again.",
      "現在この内容を表示できません。更新してください。",
    ),
    "配置已在其他窗口更改。请刷新后重试。" => _pick(
      raw,
      "Settings changed in another window. Refresh and try again.",
      "別のウィンドウで設定が変更されました。更新して再試行してください。",
    ),
    "启动参数缺少值。" => _pick(
      raw,
      "A startup argument is missing a value.",
      "起動引数の値がありません。",
    ),
    "请输入自建 Iroh 中继的 HTTPS 域名，可带端口。" => _pick(
      raw,
      "Enter the HTTPS domain of your Iroh relay, optionally with a port.",
      "自前の Iroh リレーの HTTPS ドメインを入力してください（ポート指定可）。",
    ),
    "请先启动本机服务。" => _pick(
      raw,
      "Start the local service first.",
      "先にローカルサービスを起動してください。",
    ),
    "请选择本机绝对目录。" => _pick(
      raw,
      "Choose an absolute folder path on this computer.",
      "この PC のフォルダーを絶対パスで指定してください。",
    ),
    "请选择要共享的项目。" => _pick(
      raw,
      "Choose which projects to share.",
      "共有するプロジェクトを選択してください。",
    ),
    "请选择中继。" => _pick(raw, "Select a relay.", "リレーを選択してください。"),
    "认证地址与工具不一致。" => _pick(
      raw,
      "The authentication address doesn’t match the tool’s address.",
      "認証先とツールのアドレスが一致しません。",
    ),
    "认证信息格式无效。" => _pick(
      raw,
      "The credentials are in an invalid format.",
      "認証情報の形式が無効です。",
    ),
    "设置读取失败，请修复后刷新。" => _pick(
      raw,
      "Couldn’t read the settings. Correct them and refresh.",
      "設定を読み込めません。修正して更新してください。",
    ),
    "所选项目目录已移动，请重新预览。" => _pick(
      raw,
      "The selected project folder moved. Refresh the preview.",
      "選択したプロジェクトフォルダーが移動しました。プレビューを更新してください。",
    ),
    "所选项目已变化，请重新预览。" => _pick(
      raw,
      "The selected projects changed. Refresh the preview.",
      "選択したプロジェクトが変更されました。プレビューを更新してください。",
    ),
    "未能完成手机管理操作，请刷新后重试。" => _pick(
      raw,
      "Couldn’t apply the phone management change. Refresh and try again.",
      "端末の管理操作に失敗しました。更新して再試行してください。",
    ),
    "未找到 Node.js 24 或更新版本，请使用完整的 Windows 发行包。" => _pick(
      raw,
      "Node.js 24 or later is missing. Use the complete Windows distribution.",
      "Node.js 24 以降が見つかりません。Windows 版の配布ファイル一式を使用してください。",
    ),
    "未找到 server 文件夹，请完整解压后重新打开。" => _pick(
      raw,
      "The server folder is missing. Extract the entire application and reopen it.",
      "server フォルダーがありません。アプリ全体を展開して再度開いてください。",
    ),
    "未知工具。" => _pick(raw, "Unknown tool.", "不明なツールです。"),
    "无法打开配对窗口。" => _pick(
      raw,
      "Couldn’t open the pairing window.",
      "ペアリング画面を開けません。",
    ),
    "无法读取 tools.json，请检查格式。" => _pick(
      raw,
      "Couldn’t read tools.json. Check its format.",
      "tools.json を読み込めません。形式を確認してください。",
    ),
    "无法管理服务子进程。" => _pick(
      raw,
      "Couldn’t manage the service process.",
      "サービスの子プロセスを管理できません。",
    ),
    "无法识别操作。" => _pick(raw, "Unknown operation.", "不明な操作です。"),
    "无法识别启动参数。" => _pick(raw, "Unknown startup argument.", "不明な起動引数です。"),
    "无法探测来源，请检查目录、地址或本机认证。" => _pick(
      raw,
      "Couldn’t check the source. Check its folder, address or local credentials.",
      "ソースを確認できません。フォルダー、アドレス、ローカル認証を確認してください。",
    ),
    "无法预览来源，请检查输入后重试。" => _pick(
      raw,
      "Couldn’t preview the source. Check your input and try again.",
      "ソースをプレビューできません。入力内容を確認して再試行してください。",
    ),
    "项目设置已被其他进程更改，请重新打开窗口。" => _pick(
      raw,
      "Another process changed the project settings. Reopen this window.",
      "別のプロセスがプロジェクト設定を変更しました。ウィンドウを開き直してください。",
    ),
    "项目授权列表无效。" => _pick(
      raw,
      "The project permissions list is invalid.",
      "プロジェクトの権限一覧が無効です。",
    ),
    "预览未返回项目授权范围。" => _pick(
      raw,
      "The preview did not return the project sharing scope.",
      "プレビューにプロジェクトの共有範囲が含まれていません。",
    ),
    "暂时无法读取本机端口状态。" => _pick(
      raw,
      "Couldn’t read the status of local ports.",
      "ローカルポートの状態を確認できません。",
    ),
    "只接受本机回环 HTTP 地址，例如 http://127.0.0.1:4096。" => _pick(
      raw,
      "Use a loopback HTTP address such as http://127.0.0.1:4096.",
      "http://127.0.0.1:4096 などのループバック HTTP アドレスを使用してください。",
    ),
    _ => raw,
  };
}
