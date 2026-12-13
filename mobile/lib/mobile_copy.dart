import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/widgets.dart';
import 'package:clovertap_about/clover_locale.dart';

/// Application-owned mobile copy. Arguments are inserted once, so braces in
/// user names, file paths, model output and other arguments remain literal.
enum MobileCopy {
  backgroundConnectionAndNotifications(
      '后台连接与通知', 'Background connection and notifications', 'バックグラウンド接続と通知'),
  backgroundWatchStatus('后台监看', 'Background monitoring', 'バックグラウンド監視'),
  backgroundWatchActive('正在监看', 'Monitoring is active', '監視中'),
  backgroundMonitoringPaused('监看已暂停', 'Monitoring is paused', '監視は一時停止中'),
  backgroundWatchInactive('当前未监看', 'Monitoring is inactive', '監視は停止中'),
  batteryOptimization('电池优化', 'Battery optimization', 'バッテリー最適化'),
  batteryOptimizationExempt('应用已获豁免', 'App is exempt', 'アプリは最適化の対象外です'),
  batteryOptimizationApplies(
      '系统优化生效中', 'System optimization applies', 'システムの最適化が有効です'),
  openBatterySettings('打开系统电池设置', 'Open battery settings', 'バッテリー設定を開く'),
  batterySettingsManual(
      '请在系统设置中打开三叶窗的应用信息，查找电池或后台用量选项。',
      'Open CloverTap’s app info in Android Settings and look for battery or background usage.',
      'Android の設定から CloverTap のアプリ情報を開き、バッテリーやバックグラウンド使用の項目を確認してください。'),
  backgroundConnectionHelp(
      '后台监看用于已开启监看的关注会话，日常浏览无需调整电池设置。划掉最近任务后，部分手机可能停止监看。强行停止会结束监看，需要重新打开三叶窗。系统的后台限制仍可能中断连接或延迟通知。',
      'Background monitoring is for followed sessions with monitoring enabled. Browsing needs no battery setting changes. Some phones stop monitoring when you swipe the app away from Recents. Force stop ends monitoring until you reopen CloverTap. System background limits can still interrupt connections or delay notifications.',
      'バックグラウンド監視は、監視を有効にしたフォロー中のセッションに使われます。閲覧だけならバッテリー設定の変更は不要です。履歴からアプリをスワイプして閉じると、一部の端末では監視が止まります。強制停止した場合は CloverTap を開き直してください。システムのバックグラウンド制限で接続の中断や通知の遅延が起こる場合があります。'),
  // Codex approvals and requests
  needsAttention('待你处理', 'Needs your attention', '対応が必要です'),
  pendingRequestCount('有 {0} 项待你处理', '{0} requests need your attention',
      '要対応のリクエストが {0} 件あります'),
  codexCommandApproval('Codex 命令审批', 'Codex command approval', 'Codex コマンドの承認'),
  codexFileChangeApproval(
      'Codex 文件变更审批', 'Codex file change approval', 'Codex ファイル変更の承認'),
  codexPermissionRequest(
      'Codex 权限请求', 'Codex permission request', 'Codex の権限リクエスト'),
  codexNeedsMoreInformation(
      'Codex 等待补充输入', 'Codex needs more information', 'Codex が追加の入力を待っています'),
  requestClosed(
      'Codex 已关闭这项请求。请查看原轮次。',
      'Codex closed this request. Check the original turn.',
      'Codex がリクエストを閉じました。元のターンを確認してください。'),
  responseNotReceived(
      'Codex 尚未收到答复，可以重新确认。',
      'Codex has not received your response. You can confirm it again.',
      'Codex に回答が届いていません。もう一度確認できます。'),
  responseSubmitted(
      '答复已提交，等待 Codex 确认。',
      'Response sent. Waiting for Codex to confirm.',
      '回答を送信しました。Codex の確認を待っています。'),
  fileReviewUpdated(
      '文件变更内容已更新。可拒绝后重新发起审核。',
      'The file changes were updated. Decline and request a new review.',
      '変更内容が更新されました。いったん拒否して再度レビューを依頼してください。'),
  responseMismatch(
      '提交的内容与当前请求不符。请核对选项。',
      'Your response does not match this request. Check the options.',
      '回答が現在のリクエストと一致しません。選択肢を確認してください。'),
  fileApprovalOutdated(
      'Codex 已更新文件变更，原审批内容不再适用。请拒绝这项请求，然后重新发起审核。',
      'Codex updated the file changes. Decline this outdated request and start a new review.',
      'Codex がファイルの変更内容を更新しました。この古いリクエストを拒否し、再度レビューを依頼してください。'),
  requestExpired(
      '这项请求已经关闭或超时。请查看原轮次。',
      'This request closed or expired. Check the original turn.',
      'リクエストは終了したか期限切れです。元のターンを確認してください。'),
  approvalChannelUnavailable(
      '当前通道无法提交审批。请在电脑的「已配对手机」中核对权限。',
      'Approvals are unavailable on this connection. Check Paired phones on your computer.',
      'この接続では承認できません。パソコンの「ペアリング済みの端末」で権限を確認してください。'),
  pairingExpired(
      '绑定已失效，请重新扫描电脑生成的配对码。',
      'Pairing expired. Scan a new code from your computer.',
      'ペア設定が失効しました。パソコンで新しいコードを表示して読み取ってください。'),
  interactionStateChanged(
      '连接或权限已变化，请刷新会话后再试。',
      'The connection or permissions changed. Refresh the session and try again.',
      '接続または権限が変わりました。セッションを更新して再試行してください。'),
  responseConnectionLost(
      '连接中断。请查询答复状态。',
      'Connection interrupted. Check the response status.',
      '接続が切れました。回答の状態を確認してください。'),
  chooseAnOptionOrEnterAnAnswer('请选择一个选项或输入答案',
      'Choose an option or enter an answer', '選択肢を選ぶか、回答を入力してください'),
  yourOwnAnswer('自填答案', 'Your own answer', '自由記入'),
  enterAnAnswer('请输入答案', 'Enter an answer', '回答を入力してください'),
  reviewCodexCommand('审批 Codex 命令', 'Review Codex command', 'Codex コマンドの承認'),
  reviewCodexFileChanges(
      '审批 Codex 文件变更', 'Review Codex file changes', 'Codex ファイル変更の承認'),
  reviewCodexPermissions(
      '查看 Codex 权限请求', 'Review Codex permissions', 'Codex の権限を確認'),
  provideInformationToCodex(
      '补充给 Codex 的信息', 'Provide information to Codex', 'Codex に追加情報を送る'),
  workingDirectory('工作目录：{0}', 'Working directory: {0}', '作業ディレクトリ：{0}'),
  reason('原因：{0}', 'Reason: {0}', '理由：{0}'),
  permissions('权限：{0}', 'Permissions: {0}', '権限：{0}'),
  declineOnlyOnPhone(
      '本机 Codex 当前只允许手机拒绝这项请求。需要同意时，请在支持审批的 Codex 客户端重新发起。',
      'This Codex instance only allows you to decline on your phone. To accept, start a new request in a Codex client that supports approvals.',
      'この Codex ではスマートフォンからは拒否のみ可能です。同意するには、承認に対応した Codex クライアントで再度リクエストしてください。'),
  decliningWillAlsoStopThisTurnIn(
      'Codex 提供的拒绝操作会同时中止本轮。',
      'Declining will also stop this turn in Codex.',
      '拒否すると Codex のこのターンも中止されます。'),
  persistentWriteDirectory(
      '请求持续写入目录：{0}',
      'Directory requested for persistent writes: {0}',
      '継続的な書き込みを要求するディレクトリ：{0}'),
  incompleteFileChanges(
      'Codex 未提供完整的文件变更，手机仅可拒绝。',
      'Codex did not provide the full changes. You can only decline on your phone.',
      '変更の全容が Codex から届いていないため、スマートフォンでは拒否のみ可能です。'),
  fileReviewOnPhone(
      '这项文件变更目前可在手机查看和拒绝。',
      'You can review and decline this change on your phone.',
      'この変更はスマートフォンで確認・拒否できます。'),
  addFile('新增文件', 'Add file', 'ファイルの追加'),
  deleteFile('删除文件', 'Delete file', 'ファイルの削除'),
  modifyFile('修改文件', 'Modify file', 'ファイルの変更'),
  moveTo('移动到 {0}', 'Move to {0}', '{0} へ移動'),
  permissionDeclineOnly(
      '这项权限只能在手机拒绝。如需授予，请通过能处理该权限的 Codex 客户端重新发起。',
      'You can only decline this permission on your phone. To grant it, start a new request in a Codex client that supports it.',
      'スマートフォンではこの権限を拒否することだけができます。付与するには、対応する Codex クライアントで再度リクエストしてください。'),
  questionMayClose(
      'Codex 可以继续工作。这项提问可能随原轮次结束。',
      'Codex can continue working. This question may close when its turn ends.',
      'Codex は作業を続けられます。ターンが終わると質問が閉じる場合があります。'),
  questionClosesAt(
      'Codex 预计在 {0} 自动关闭此提问。',
      'Codex expects to close this question automatically at {0}.',
      'Codex は {0} にこの質問を自動で閉じる予定です。'),
  checkApprovalPermission(
      '请在电脑的「已配对手机」中核对当前通道的审批权限。',
      'Check approval permissions for this connection under Paired phones on your computer.',
      'パソコンの「ペアリング済みの端末」でこの接続の承認権限を確認してください。'),
  close('关闭', 'Close', '閉じる'),
  checkResponseStatus('查询答复状态', 'Check response status', '回答の状態を確認'),
  declineAndStopTurn('拒绝并中止本轮', 'Decline and stop turn', '拒否してターンを中止'),
  decline('拒绝', 'Decline', '拒否'),
  allowThisTime('本次同意', 'Allow this time', '今回のみ許可'),
  submitAnswer('提交答案', 'Submit answer', '回答を送信'),
  // Conversation reader and follow settings
  sessionAccessLost('当前已无权查看这条会话', 'You no longer have access to this session',
      'このセッションを表示する権限がありません'),
  turnNotFound('电脑上已找不到指定轮次', 'This turn is no longer on the computer',
      '指定したターンがパソコンに見つかりません'),
  turnUnavailable('电脑无法提供指定轮次', 'The computer cannot provide this turn',
      'パソコンから指定したターンを取得できません'),
  followingAndNotifications('关注与通知', 'Following and notifications', 'フォローと通知'),
  followingVia('已随 {0} 关注', 'Following via {0}', '{0} の設定でフォロー中'),
  toolFollowExplanation(
      '此工具的新会话也会自动加入。下方可另外关注当前会话，关闭工具铃铛后仍然有效。',
      'New sessions from this tool are included. You can also follow this session separately below to keep following it if you turn off the tool bell.',
      'このツールの新しいセッションも対象です。下でこのセッションを個別にフォローすると、ツールのベルをオフにしてもフォローが続きます。'),
  liveUpdates('实时关注', 'Live updates', 'ライブ更新'),
  systemLiveUpdates('系统实时更新中', 'System live update active', 'システムのライブ更新中'),
  standardWatchNotification(
      '系统标准通知关注中', 'Following via standard notification', '標準通知でフォロー中'),
  syncingInApp('当前在应用内同步', 'Syncing in app', 'アプリ内で同期中'),
  silentWatchStatus('在通知栏安静显示关注状态',
      'Show follow status silently in notifications', 'フォロー状況を通知欄にサイレント表示'),
  couldNotSaveFollowSettings(
      '关注设置保存失败', 'Could not save follow settings', 'フォロー設定を保存できませんでした'),
  notifyMeWhenThisTurnFinishes(
      '本轮完成时通知我', 'Notify me when this turn finishes', 'このターンの完了を通知'),
  notifyAfterConfirmed(
      '关注期间，电脑确认轮次完成后提醒一次',
      'Notify once when the computer confirms completion while following',
      'フォロー中にパソコンが完了を確認したら一度だけ通知します'),
  waitingForFirstTurn(
      '等待首次从电脑同步轮次，随后开始提醒',
      'Waiting for the first turn sync before sending alerts',
      '最初のターン同期後に通知を開始します'),
  backgroundCompletionEnabled(
      '后台已开启，电脑确认完成后提醒',
      'Background updates on. You will be notified when the computer confirms completion.',
      'バックグラウンド更新中です。パソコンが完了を確認すると通知します。'),
  backgroundWatchPaused(
      '仅在应用内同步，后台关注已暂停',
      'Syncing in app only. Background updates are paused.',
      'アプリ内でのみ同期中です。バックグラウンド更新は一時停止中です。'),
  couldNotSaveAlertSettings(
      '提醒设置保存失败', 'Could not save alert settings', '通知設定を保存できませんでした'),
  followSettingsReadError(
      '关注设置暂时无法读取，会话仍可查看。',
      'Follow settings are unavailable. You can still read the session.',
      'フォロー設定を読み込めません。セッションは引き続き閲覧できます。'),
  backgroundWatchCardHelp(
      '开启后，通知栏会显示一张可暂停的后台关注卡。',
      'Turn this on to add a background update card to your notifications. You can pause it there.',
      'オンにすると通知欄に更新状況が表示されます。通知から一時停止できます。'),
  backgroundWatchBatteryLimits(
      '锁屏或回到桌面仍会继续同步。系统省电或后台时限可能暂停关注，再次打开时会补查。',
      'Sync continues on the lock screen or home screen. If battery or background limits pause it, the app checks for missed updates when reopened.',
      'ロック中やホーム画面でも同期します。省電力設定や時間制限で停止した場合は、次にアプリを開いたときに更新を確認します。'),
  backgroundWatchStopped(
      '后台关注未运行。打开应用仍会检查已关注会话的新结果。',
      'Background updates are paused. Opening the app checks followed sessions for new results.',
      'バックグラウンド更新は停止中です。アプリを開くとフォロー中のセッションの結果を確認します。'),
  notificationSettings('通知设置', 'Notification settings', '通知設定'),
  notificationCategoryDisabled(
      '系统通知权限或对应通知类别已关闭，会话仍可查看。',
      'Notifications or this category are disabled. You can still read the session.',
      '通知権限またはこの通知カテゴリがオフです。セッションは引き続き閲覧できます。'),
  couldNotOpenNotificationSettings(
      '系统通知设置无法打开', 'Could not open notification settings', '通知設定を開けませんでした'),
  resumeBackgroundUpdates(
      '恢复后台关注', 'Resume background updates', 'バックグラウンド更新を再開'),
  projectNoLongerShared(
      '电脑已停止为此工具共享该项目',
      'The computer stopped sharing this project for this tool',
      'このツールでのプロジェクト共有は終了しました'),
  toolHistoryUnavailable('此工具暂不提供会话正文',
      'This tool does not provide session content', 'このツールはセッション本文を提供していません'),
  checkChannelPermission(
      '请在电脑的「已配对手机」中设置当前通道的权限',
      'Set this connection\'s permissions under Paired phones on your computer',
      'パソコンの「ペアリング済みの端末」でこの接続の権限を設定してください'),
  pairingExpiredRescan(
      '绑定已失效，请重新扫描电脑生成的配对码',
      'Pairing expired. Scan a new code from the computer',
      'ペア設定が失効しました。パソコンで新しいコードを表示して読み取ってください'),
  cannotReadThisSession(
      '无法读取这条会话', 'Cannot read this session', 'セッションを読み取れません'),
  sessionUnavailable('电脑当前无法提供这条会话',
      'This session is unavailable on the computer', '現在パソコンからこのセッションを取得できません'),
  indexingHistory('电脑正在索引会话记录', 'The computer is indexing session history',
      'パソコンがセッション履歴を索引付けしています'),
  sessionSourceUnavailable(
      '电脑暂时无法读取会话来源',
      'The computer cannot read the session source right now',
      '現在パソコンがセッションの保存元を読み取れません'),
  noConnectionToTheComputer(
      '暂未连接到电脑', 'No connection to the computer', 'パソコンに接続していません'),
  connectingToTheComputer('正在连接电脑', 'Connecting to the computer', 'パソコンに接続中'),
  loadingSession('正在读取会话', 'Loading session', 'セッションを読み込み中'),
  noPublicMessagesYet('暂无公开消息', 'No public messages yet', '公開メッセージはまだありません'),
  noSessionContentAvailableYet(
      '暂时未读到会话', 'No session content available yet', 'セッション本文をまだ取得できていません'),
  tryAgain('重试读取', 'Try again', '再読み込み'),
  showingReadHistory(
      '刷新未完成，正在显示已读记录',
      'Refresh incomplete. Showing previously read content',
      '更新できなかったため、読み込み済みの記録を表示しています'),
  computer('电脑 · {0}', 'Computer · {0}', 'パソコン · {0}'),
  offlineCache('离线缓存', 'Offline cache', 'オフラインキャッシュ'),
  cachedHistory('已读缓存', 'Cached history', '読み込み済みの履歴'),
  cachedHistoryMessage('已读缓存 · {0}', 'Cached history · {0}', '読み込み済みの履歴 · {0}'),
  modelToolDefault('{0}（工具默认）', '{0} (tool default)', '{0}（ツールの既定）'),
  back('返回', 'Back', '戻る'),
  sessionActions('会话操作', 'Session actions', 'セッション操作'),
  couldNotSaveTheme('主题保存失败', 'Could not save theme', 'テーマを保存できませんでした'),
  sessionInformation('会话信息', 'Session information', 'セッション情報'),
  turnIndex('轮次目录', 'Turn index', 'ターン一覧'),
  sessionDirectory('会话目录', 'Conversation index', 'セッションの目次'),
  searchTurns('找轮次、话题或消息', 'Find a turn, topic, or message', 'ターン・話題・メッセージを検索'),
  readingTurn('{0} · {1}', '{0} · {1}', '{0} · {1}'),
  readingTurnNumber('第 {0} / {1} 轮', 'Turn {0} of {1}', 'ターン {0} / {1}'),
  returnToConversation('返回会话正文', 'Back to conversation', 'セッション本文に戻る'),
  currentlyReading('在读', 'Here', '現在地'),
  newestFirst('从新到旧', 'Newest first', '新しい順'),
  totalTurns('共 {0} 轮', '{0} turns', '全 {0} ターン'),
  matchingTurns('找到 {0} 轮', '{0} matches', '{0} ターンが一致'),
  noMatchingTurns('没有找到符合条件的轮次', 'No matching turns', '該当するターンがありません'),
  sessionTurnCount('{0} 轮会话', '{0} turns', '{0} ターンのセッション'),
  sessionDevice('设备', 'Device', 'デバイス'),
  sessionStatusLabel('状态', 'Status', '状態'),
  alreadyFollowing('已关注', 'Following', 'フォロー中'),
  syncNow('立即同步', 'Sync now', '今すぐ同期'),
  devices('设备', 'Devices', 'デバイス'),
  gallery('角色图鉴', 'Gallery', 'キャラクター図鑑'),
  switchToMinimal('切换到极简', 'Switch to Minimal', 'シンプルに切り替え'),
  switchToMoe('切换到萌主题', 'Switch to Moe', '萌えテーマに切り替え'),
  settings('设置', 'Settings', '設定'),
  jumpToLatest('返回最新', 'Jump to latest', '最新へ'),
  newReaderReply('有新回复', 'New reply', '新しい返信'),
  locatingTheRequestedTurn(
      '正在定位指定轮次', 'Locating the requested turn', '指定したターンを検索中'),
  waitingToReconnectAndLocateTheTurn('等待连接恢复后自动定位轮次',
      'Waiting to reconnect and locate the turn', '再接続後にターンを自動検索します'),
  viewLatest('查看最新', 'View latest', '最新を表示'),
  loadedTurns(
      '已加载 {0} 轮 · {1}', 'Turns loaded: {0} · {1}', '{0} ターン読み込み済み · {1}'),
  loadingEarlierTurns('正在读取更早轮次', 'Loading earlier turns', '以前のターンを読み込み中'),
  loadEarlierTurns('加载更早的轮次', 'Load earlier turns', '以前のターンを読み込む'),
  stoppedTurnHelp(
      '本轮已停止。请在电脑上的 Codex 原会话查看原因。',
      'This turn stopped. Check the original Codex session on your computer for the reason.',
      'このターンは停止しました。パソコンの元の Codex セッションで理由を確認してください。'),
  desktopInteractionHelp(
      '需要确认或输入时，请在电脑上的 Codex 原会话处理。',
      'Handle confirmations or input requests in the original Codex session on your computer.',
      '確認や入力はパソコンの元の Codex セッションで行ってください。'),
  turnWithPreview('第 {0} 轮{1}', 'Turn {0}{1}', 'ターン {0}{1}'),
  hideProgressUpdates('收起过程更新', 'Hide progress updates', '進捗を折りたたむ'),
  showProgressUpdates(
      '查看 {0} 条过程更新', 'Show progress updates ({0})', '進捗を表示（{0} 件）'),
  turnUpdated('本轮更新 · {0}', 'Turn updated · {0}', 'ターン更新 · {0}'),
  turnIndexEntry('第 {0} 轮 · {1}', 'Turn {0} · {1}', 'ターン {0} · {1}'),
  couldNotLoadRetry('读取失败，重试', 'Could not load. Retry', '読み込み失敗、再試行'),
  loadEarlierEntries('加载更早的目录', 'Load earlier entries', '以前の項目を読み込む'),
  noTurnsYet('暂无轮次', 'No turns yet', 'ターンはまだありません'),
  copied('已复制', 'Copied', 'コピーしました'),
  youClovertapOnly('你 · 仅三叶窗', 'You · CloverTap only', 'あなた · CloverTap 限定'),
  you('你', 'You', 'あなた'),
  toolProgress('{0} · 进度', '{0} · Progress', '{0} · 進捗'),
  toolCloverOnly('{0} · 仅三叶窗', '{0} · CloverTap only', '{0} · CloverTap 限定'),
  cloverOnlyConversationHelp(
      '这组问答保存在三叶窗，Codex 原窗口中不可见。',
      'This exchange is saved in CloverTap and is only visible here.',
      'このやり取りは CloverTap に保存され、元の Codex ウィンドウには表示されません。'),
  copyFullText('复制全文', 'Copy full text', '全文をコピー'),
  collapseOriginal('收起原文', 'Collapse original', '原文を折りたたむ'),
  expandOriginal('展开原文', 'Expand original', '原文を展開'),
  originalImageUnavailable(
      '原图不可用', 'Original image unavailable', '元の画像を表示できません'),
  imageThumbnailTapToViewOriginal('图片缩略图，点击查看原图',
      'Image thumbnail. Tap to view original', 'サムネイル画像。タップして原寸表示'),
  imagePosition('图片 {0} / {1}', 'Image {0} / {1}', '画像 {0} / {1}'),
  previousImage('上一张', 'Previous image', '前の画像'),
  nextImage('下一张', 'Next image', '次の画像'),
  // Devices and follow-up composer
  reloadDevicesAndSettings(
      '重新读取设备与设置', 'Reload devices and settings', 'デバイスと設定を再読み込み'),
  myDevices('我的设备', 'My devices', 'マイデバイス'),
  refreshDevices('刷新设备', 'Refresh devices', 'デバイスを更新'),
  pairAction('配对', 'Pair', 'ペア設定'),
  pairPhone('配对手机', 'Pair a phone', 'スマートフォンをペアリング'),
  deviceStatusFilter('按设备状态筛选', 'Filter by device status', '端末の状態で絞り込む'),
  allDevices('全部设备', 'All devices', 'すべてのデバイス'),
  noPairedComputersYet(
      '还没有配对的电脑', 'No paired computers yet', 'ペア設定済みのパソコンはまだありません'),
  onlineDevices('在线设备', 'Online devices', 'オンラインのデバイス'),
  onlineAndChecking('在线与确认中', 'Online and checking', 'オンライン・確認中'),
  noDevicesOnline('暂无在线设备', 'No devices online', 'オンラインのデバイスはありません'),
  checking('正在确认', 'Checking', '確認中'),
  offlineDevices('离线设备', 'Offline devices', 'オフラインのデバイス'),
  noOfflineDevices('暂无离线设备', 'No offline devices', 'オフラインのデバイスはありません'),
  noAccessOnThisConnection(
      '当前通道无权限', 'No access on this connection', 'この接続の権限がありません'),
  pairAgain('需要重新配对', 'Pair again', '再ペア設定が必要'),
  deviceGroupCount('{0}，{1} 台', '{0}: {1}', '{0}、{1} 台'),
  deviceMetricUnit('台', '', '台'),
  onlineCheckingCount('在线设备，{0} 台，正在确认 {1} 台', 'Online: {0}, checking: {1}',
      'オンライン {0} 台、確認中 {1} 台'),
  onlineCheckingShort(
      '在线 {0} · 确认 {1}', 'Online {0} · Checking {1}', 'オンライン {0} · 確認中 {1}'),
  standInTerminal('代班终端', 'Stand-in terminal', '代役端末'),
  toolDefault('{0} · 工具默认', '{0} · Tool default', '{0} · ツールの既定'),
  checkingConnection('正在确认连接', 'Checking connection', '接続を確認中'),
  phoneOffline('手机当前无网络', 'This phone is offline', 'スマートフォンはオフラインです'),
  manageDevice('管理 {0}', 'Manage {0}', '{0}を管理'),
  checkingLastOnline(
      '正在确认 · 上次在线 {0}', 'Checking · Last online {0}', '確認中 · 最終オンライン {0}'),
  lastOnline('上次在线 {0}', 'Last online {0}', '最終オンライン {0}'),
  waitingForFirstSync('等待首次同步', 'Waiting for first sync', '初回同期待ち'),
  waitingForComputerSync('等待电脑同步', 'Waiting for computer sync', 'パソコンの同期待ち'),
  checkingQueueStatus('正在查询排队状态', 'Checking queue status', 'キューの状態を確認中'),
  queuedForExecution('已排队，等待执行', 'Queued for execution', 'キューで実行待ち'),
  waitingForCodexToReply(
      '等待 Codex 回复…', 'Waiting for Codex to reply…', 'Codex の回答を待機中…'),
  checkingDelivery('正在查询送达状态', 'Checking delivery', '到達状況を確認中'),
  sending('正在发送', 'Sending', '送信中'),
  followupTurnSending('发送中', 'Sending', '送信中'),
  followupTurnQueued('已排队', 'Queued', 'キューで待機中'),
  followupTurnUnconfirmed('待确认', 'Unconfirmed', '未確認'),
  followupTurnFailed('发送失败', 'Send failed', '送信失敗'),
  followupDraftOffline('设备离线 · 草稿已保留', 'Device offline · Draft saved',
      'デバイスはオフライン · 下書きを保存しました'),
  followupOfflineWaiting('设备离线 · 等待连接',
      'Device offline · Waiting for connection', 'デバイスはオフライン · 接続待ち'),
  followupReadOnlyHelp(
      '电脑端未授予发送权限。',
      'This computer has not granted permission to send.',
      'このパソコンで送信が許可されていません。'),
  followupDraftTooLong('草稿最多 2000 字。',
      'Drafts can contain up to 2,000 characters.', '下書きは 2,000 文字まで入力できます。'),
  followupBusyHint('Codex 正在运行，结束后可发送。',
      'Codex is running. Send after it finishes.', 'Codex が実行中です。完了後に送信できます。'),
  draftAvailableToRestore('可恢复草稿', 'Draft available to restore', '下書きを復元できます'),
  waitingForConnection('等待连接', 'Waiting for connection', '接続待ち'),
  draftSaved('草稿已保留', 'Draft saved', '下書きを保存しました'),
  remoteReadOnly('远程只读', 'Remote · Read only', 'リモート・読み取り専用'),
  deliveryUnconfirmed('送达待确认', 'Delivery unconfirmed', '到達未確認'),
  readOnly('只读', 'Read only', '読み取り専用'),
  cannotReadDraft('无法读取草稿', 'Cannot read draft', '下書きを読み取れません'),
  draftRestored('草稿已恢复', 'Draft restored', '下書きを復元しました'),
  receivedByComputer('电脑已接收', 'Received by computer', 'パソコンで受信済み'),
  codexIsWorking('Codex 正在处理', 'Codex is working', 'Codex が処理中'),
  readyForFollowUp('可追问', 'Ready for follow-up', '追加質問が可能'),
  checkingSessionStatus('正在确认会话状态', 'Checking session status', 'セッションの状態を確認中'),
  stopWaiting('结束等待？', 'Stop waiting?', '待機を終了しますか？'),
  stopWaitingSubmittedHelp(
      '这条追问已交给 Codex，仍可能执行。结束等待会清除手机上的这条记录。',
      'Codex has received this follow-up and may still run it. Stopping the wait clears its record from your phone.',
      'この質問は Codex に送信済みで、実行される可能性があります。待機を終了するとスマートフォン上の記録が消去されます。'),
  stopWaitingUnconfirmedHelp(
      '追问可能已经到达电脑。请先核对当前会话记录。结束等待会移除手机上的待确认草稿。',
      'The follow-up may have reached the computer. Check the session history first. Stopping the wait removes the unconfirmed draft from your phone.',
      '追加質問はパソコンに届いている可能性があります。先に履歴を確認してください。待機を終了するとスマートフォン上の未確認の下書きが削除されます。'),
  keepWaiting('继续等待', 'Keep waiting', '待機を続ける'),
  stopWaitingMessage('结束等待', 'Stop waiting', '待機を終了'),
  phonePermissionHelp(
      '请在电脑的「已配对手机」中为这台手机设置权限。',
      'Set permissions for this phone under Paired phones on your computer.',
      'パソコンの「ペアリング済みの端末」でこの端末の権限を設定してください。'),
  restoreDraft('恢复草稿', 'Restore draft', '下書きを復元'),
  continueDraft('继续草稿', 'Continue draft', '下書きを続ける'),
  followUp('追问', 'Follow-up', '追加質問'),
  askAFollowUpInThisSession('追问这次会话…', 'Write a follow-up…', 'このセッションに追加質問…'),
  checkStatus('查状态', 'Check status', '状態を確認'),
  send('发送', 'Send', '送信'),
  standardCodexTask('普通 Codex 任务', 'Standard Codex task', '通常の Codex タスク'),
  phoneInteraction('手机互动', 'Phone interaction', 'スマートフォンで対話'),
  phoneInteractionPlanMode(
      '手机互动 · 规划模式', 'Phone interaction · Plan mode', 'スマートフォンで対話・プランモード'),
  phoneInteractionMessage('手机互动 ▾', 'Phone interaction ▾', 'スマートフォンで対話 ▾'),
  phoneInteractionPlanModeMessage('手机互动 · 规划模式 ▾',
      'Phone interaction · Plan mode ▾', 'スマートフォンで対話・プランモード ▾'),
  standardCodexTaskMessage(
      '普通 Codex 任务 ▾', 'Standard Codex task ▾', '通常の Codex タスク ▾'),
  lanPermissionHelp(
      '连接电脑的局域网后可查看追问权限。',
      'Connect to the computer\'s local network to see follow-up permissions.',
      'パソコンと同じ LAN に接続すると追加質問の権限を確認できます。'),
  retryLoadingDraft('重试读取草稿', 'Retry loading draft', '下書きを再読み込み'),
  // Device management
  notificationDeviceUnavailable(
      '这条通知关联的电脑已不可用',
      'The computer linked to this notification is unavailable',
      'この通知に関連付けられたパソコンは利用できません'),
  toolCards('工具卡包', 'Tool cards', 'ツールカード'),
  online('在线', 'Online', 'オンライン'),
  offline('离线', 'Offline', 'オフライン'),
  pairingExpiredScanAgain(
      '绑定已失效，请重新扫码', 'Pairing expired. Scan again', 'ペア設定が失効しました。再度読み取ってください'),
  certificateVerificationFailed(
      '证书校验未通过', 'Certificate verification failed', '証明書を検証できませんでした'),
  connecting('正在连接', 'Connecting', '接続中'),
  modelNotReported('模型未报告', 'Model not reported', 'モデル情報なし'),
  followStatusChangedTryAgain('关注状态已变化，请再试一次。',
      'Follow status changed. Try again.', 'フォロー状況が変わりました。再試行してください。'),
  toolUnfollowed(
      '已取消 {0} 的工具关注，单独关注的会话设置已保留。',
      'Unfollowed {0}. Individually followed sessions are still followed.',
      '{0} のフォローを解除しました。個別にフォローしたセッションは引き続き対象です。'),
  toolFollowed(
      '已关注 {0} 现有及后续新增的会话。',
      'Following existing and future sessions in {0}.',
      '{0} の既存のセッションと今後追加されるセッションをフォローします。'),
  checkNotificationPermissions(
      '{0}请检查系统通知权限和通知类别。',
      '{0} Check notification permissions and categories.',
      '{0}通知権限と通知カテゴリを確認してください。'),
  toolWatchSaveError(
      '工具关注设置保存失败，请重试。',
      'Could not save tool follow settings. Try again.',
      'ツールのフォロー設定を保存できませんでした。再試行してください。'),
  watchAllToolSessions(
      '{0}{1}的全部会话', '{0} all sessions in {1}', '{1} の全セッションを{0}'),
  unfollow('取消关注', 'Unfollow', 'フォロー解除'),
  follow('关注', 'Follow', 'フォロー'),
  followSettingsUnavailable(
      '关注设置暂时无法读取', 'Follow settings unavailable', 'フォロー設定を読み込めません'),
  preparingToolUpdates('正在准备工具关注', 'Preparing tool updates', 'ツールのフォローを準備中'),
  waitingForDeviceAndTool(
      '等待设备和工具就绪', 'Waiting for device and tool', 'デバイスとツールの準備待ち'),
  removeFromThisPhoneOnly(
      '仅从此手机移除', 'Remove from this phone only', 'このスマートフォンからのみ削除'),
  unpair('解除绑定', 'Unpair', 'ペア設定を解除'),
  removeLocalPairingHelp(
      '本机配对、固定项和会话缓存会被清除。要撤销电脑上的授权，请在局域网连接时解除绑定，也可以在电脑服务窗口输入 revoke。',
      'Pairing, pins and cached sessions will be cleared from this phone. To revoke access on the computer, unpair while connected over LAN or enter revoke in the desktop service window.',
      '端末のペア設定、固定項目、セッションキャッシュを消去します。パソコン側の権限も取り消すには、LAN 接続中に解除するか、パソコンのサービス画面で revoke を実行してください。'),
  unpairHelp(
      '电脑会先撤销这部手机的授权，随后清除本机配对、固定项和会话缓存。',
      'The computer will revoke this phone\'s access, then pairing, pins and cached sessions will be cleared from this phone.',
      'パソコンがこの端末の権限を取り消した後、端末のペア設定、固定項目、セッションキャッシュを消去します。'),
  cancel('取消', 'Cancel', 'キャンセル'),
  remove('移除', 'Remove', '削除'),
  unpairFailed(
      '解绑未完成，请检查这台电脑的连接',
      'Could not unpair. Check the computer\'s connection.',
      'ペア設定を解除できませんでした。パソコンの接続を確認してください。'),
  sharingAndPairing('共享范围与绑定', 'Sharing and pairing', '共有範囲とペア設定'),
  pairingStatus('绑定状态', 'Pairing status', 'ペア設定の状態'),
  pairingRequired('需重新配对', 'Pairing required', '再ペア設定が必要'),
  paired('已绑定', 'Paired', 'ペア設定済み'),
  lastSync('最近同步', 'Last sync', '最終同期'),
  connection('连接通道', 'Connection', '接続経路'),
  currentPermissions('当前权限', 'Current permissions', '現在の権限'),
  setDesktopPermissions(
      '请在电脑的「已配对手机」中设置权限。',
      'Set permissions under Paired phones on your computer.',
      'パソコンの「ペアリング済みの端末」で権限を設定してください。'),
  deviceActions('设备操作', 'Device actions', 'デバイス操作'),
  pairedMessage('已绑定 · {0}', 'Paired · {0}', 'ペア設定済み · {0}'),
  phoneChannelPermissionHelp(
      '请在电脑的「已配对手机」中为这台手机设置当前通道的权限。',
      'Set this phone\'s permissions for this connection under Paired phones on the computer.',
      'パソコンの「ペアリング済みの端末」でこの接続に対する端末の権限を設定してください。'),
  statusLastSync('{0}。最近同步于 {1}。', '{0}. Last synced {1}.', '{0}。最終同期 {1}。'),
  cardCountShort('{0} 张', 'Cards: {0}', '{0} 枚'),
  noToolsSharedYet('暂无已共享的工具', 'No tools shared yet', '共有ツールはまだありません'),
  noCachedTools('暂无缓存工具', 'No cached tools', 'キャッシュ済みのツールはありません'),
  // Pairing
  clovertap('三叶窗', 'CloverTap', 'CloverTap'),
  yearPrefix('{0}年', '{0}/', '{0}年'),
  dateAndTime('{0}{1}月{2}日 {3}', '{0}{1}/{2} {3}', '{0}{1}月{2}日 {3}'),
  pairingKeyUnavailable(
      '手机暂时无法使用配对密钥。请解锁手机、重新打开三叶窗，再扫描电脑生成的新码。',
      'The pairing key is unavailable. Unlock your phone, reopen CloverTap and scan a new code from your computer.',
      'ペア設定キーを利用できません。端末のロックを解除し、CloverTap を開き直してパソコンで生成した新しいコードを読み取ってください。'),
  pairingEndpointUnavailable(
      '电脑的配对入口不可用，请更新电脑端并重新生成配对码。',
      'The pairing endpoint is unavailable. Update the desktop app and generate a new code.',
      'ペア設定の接続先を利用できません。パソコン側を更新し、新しいコードを生成してください。'),
  pairingIdentityMissing(
      '配对码中缺少电脑连接信息，请在电脑重新打开「配对手机」。',
      'The code lacks connection information. Open Pair a phone again on your computer.',
      'コードに接続情報がありません。パソコンで「スマートフォンをペアリング」を開き直してください。'),
  generateNewPairingCode(
      '配对码已失效，请在电脑重新打开「配对手机」。',
      'The code expired. Open Pair a phone again on your computer.',
      'コードの有効期限が切れました。パソコンで「スマートフォンをペアリング」を開き直してください。'),
  pairingCertificateMismatch(
      '电脑证书校验未通过，请确认二维码来自那台电脑。',
      'Computer certificate verification failed. Make sure the QR code came from that computer.',
      '証明書を検証できませんでした。QR コードがそのパソコンのものか確認してください。'),
  pairingRetrySameCode(
      '配对未完成。请检查电脑和手机是否联网，再用同一个码重试。',
      'Pairing did not finish. Check that both devices are online and retry with the same code.',
      'ペア設定が完了しませんでした。両方の端末のネットワーク接続を確認し、同じコードで再試行してください。'),
  pasteNewPairingCode(
      '配对码格式不正确，请从电脑重新复制。',
      'Invalid pairing code. Copy it again from the computer.',
      'ペア設定コードが正しくありません。パソコンからコピーし直してください。'),
  expiredPairingCode(
      '配对码已失效，请在电脑重新生成。',
      'The code expired. Generate a new code on the computer.',
      'コードの有効期限が切れました。パソコンで新しいコードを生成してください。'),
  computerUnreachable(
      '暂时连不上电脑。请确认三叶窗正在运行、手机已联网，再重试。',
      'Cannot connect. Make sure CloverTap is running on the computer and your phone is online, then try again.',
      '接続できません。パソコンで CloverTap が起動していることとスマートフォンの接続を確認し、再試行してください。'),
  pairComputer('配对电脑', 'Pair a computer', 'パソコンをペア設定'),
  pairingMethod('配对方式', 'Pairing method', 'ペア設定の方法'),
  pairOnDesktopHelp(
      '在电脑端打开「配对手机」，生成二维码或配对码。',
      'Open Pair a phone on the computer to generate a QR code or pairing code.',
      'パソコンの CloverTap で「スマートフォンをペアリング」を開き、QR コードまたはペア設定コードを生成します。'),
  scanQrCode('扫二维码', 'Scan QR code', 'QR コードをスキャン'),
  pastePairingCode('粘贴配对码', 'Paste pairing code', 'ペア設定コードを貼り付け'),
  desktopPairingCode('电脑端配对码', 'Computer pairing code', 'パソコンのペア設定コード'),
  pairingCodeHint(
      '粘贴电脑端生成的配对码', 'Paste the code from your computer', 'パソコンで生成したコードを貼り付ける'),
  openPairingCamera('打开相机', 'Open camera', 'カメラを開く'),
  tapToScanPairingQr(
      '轻触取景框打开相机，对准电脑上的配对二维码',
      'Tap the frame to open the camera and scan your computer’s pairing QR code.',
      '枠をタップしてカメラを開き、パソコンのペア設定用 QR コードを読み取ります。'),
  aimAtPairingQr(
      '将电脑上的二维码对准取景框',
      'Place the computer’s QR code inside the frame',
      'パソコンの QR コードを枠内に合わせてください'),
  connect('连接', 'Connect', '接続'),
  scanPairingCode('扫描配对码', 'Scan pairing code', 'ペア設定コードをスキャン'),
  // Model artwork and gallery
  cardAlbum('收藏卡册', 'Card album', 'カードアルバム'),
  cardAlbumTotals(
      '{0} 位角色 · {1} 张卡面', '{0} characters · {1} cards', '{0} キャラクター · {1} 枚'),
  cardAlbumAll('全部角色', 'All characters', 'すべて'),
  cardAlbumSpecialCount('特别款 {0}', 'Special editions {0}', '特別版 {0}'),
  cardAlbumTwoEditions('2 款', '2 editions', '2 種'),
  cardAlbumPreview('赏卡', 'Card preview', 'カード鑑賞'),
  cardAlbumRegular('普通款', 'Regular edition', '通常版'),
  cardAlbumSpecial('特别款', 'Special edition', '特別版'),
  cardAlbumGalleryArt('图鉴立绘', 'Gallery portrait', '図鑑の立ち絵'),
  cardAlbumDragRegular('拖动卡面查看流光，松手回正',
      'Drag to see the foil, then release to reset', 'ドラッグで輝きを見る。離すと元に戻ります'),
  cardAlbumDragSpecial(
      '按住拖动卡面，松手回弹',
      'Drag the card and release to let it spring back',
      'カードをドラッグして離すと、元に戻ります'),
  cardAlbumStatic('已按系统偏好显示静态卡面', 'Showing a still card to reduce motion',
      '動きを減らす設定に合わせて静止画を表示しています'),
  cardAlbumCredits('插画与出处', 'Illustration and sources', 'イラストと出典'),
  cardAlbumSpecialCredit(
      '特别款卡面与渲染 · holo-card-3d contributors',
      'Special-edition art and rendering · holo-card-3d contributors',
      '特別版のイラストと描画 · holo-card-3d contributors'),
  cardAlbumSpecialLicense(
      '收藏卡册沿用上游分层卡面与 MIT 许可。',
      'The layered cards and renderer retain the upstream MIT license.',
      '原作のレイヤー付きカードと描画コードは MIT ライセンスを継承しています。'),
  cardAlbumTerminalCredit('项目原创角色立绘。',
      'Original character artwork by CloverTap.', 'CloverTap オリジナルキャラクターの立ち絵。'),
  cardAlbumOpenCodeCredit(
      '同人形象，作者说明开放分享与再创作。',
      'Fan art. The artist welcomes sharing and adaptations.',
      'ファンアート。作者は共有と二次創作を認めています。'),
  cardAlbumSolaris('秋日太阳女神', 'Solaris Muse', '秋の太陽の女神'),
  cardAlbumNeon('电波星芒滑手 · 霓虹猫娘', 'Neon Neko Y2K', '電波星のスケーター · ネオン猫娘'),
  cardAlbumWhale('深海星海圣女', 'Abyssal Saintess', '深海の星の聖女'),
  avatar('{0}头像', '{0} avatar', '{0} のアバター'),
  imageUnavailable('图片暂不可用', 'Image unavailable', '画像を表示できません'),
  standInTerminalMessage('{0} · 代班终端', '{0} · Stand-in terminal', '{0} · 代役端末'),
  portraitLabel('{0}立绘', '{0} portrait', '{0} の立ち絵'),
  fullLengthPortrait('全身立绘', 'Full-length portrait', '全身立ち絵'),
  officialAvatar('官方头像', 'Official avatar', '公式アバター'),
  viewFullImage('查看大图', 'View full image', '拡大表示'),
  atlasTransparentArtwork('透明立绘', 'Transparent art', '透過イラスト'),
  atlasPaperArtwork('原画', 'Original art', '原画'),
  galleryPersonalProfile('个人资料', 'Personal profile', 'プロフィール'),
  galleryArtistLabel('画师', 'Artist', 'イラストレーター'),
  galleryUsageLabel('使用说明', 'Usage', '利用条件'),
  galleryViewOriginal('查看原作', 'View original', '原作を見る'),
  galleryFullscreen('全屏', 'Full screen', '全画面'),
  galleryExitFullscreen('退出全屏', 'Exit full screen', '全画面を終了'),
  loadingArtwork('正在读取形象…', 'Loading artwork…', '画像を読み込み中…'),
  retryImage('重试图片', 'Retry image', '画像を再読み込み'),
  standInDescription(
      '为暂未收录形象的模型代班。',
      'Stands in for models without artwork in the gallery.',
      '図鑑に姿が登録されていないモデルを代わりに担当します。'),
  standInProfile(
      '以字符屏和标准化机械组件构成的值班机体。',
      'A duty robot built from a character display and standard mechanical parts.',
      '文字表示の画面と規格部品で組み上げた当番ロボットです。'),
  standInTrivia(
      '不管替哪个模型值班，屏幕上亮起的都是同一个命令提示符 >_。',
      'Whichever model it stands in for, its screen lights up with the same prompt: >_.',
      'どのモデルの代役でも画面に点灯するのは同じプロンプト、>_ です。'),
  loadingCharacterInformation(
      '正在读取角色资料…', 'Loading character information…', 'キャラクター情報を読み込み中…'),
  characterInformationUnavailable(
      '角色资料暂不可用', 'Character information unavailable', 'キャラクター情報を取得できません'),
  characterIndex('角色目录', 'Character index', 'キャラクター目録'),
  defaultLabel('默认', 'Default', '既定'),
  commonModels('常见模型', 'Common models', '主なモデル'),
  otherAndDefault('其他与默认', 'Other and default', 'その他・既定'),
  closeIndex('关闭目录', 'Close index', '目録を閉じる'),
  usedForUnlistedModels('未收录时使用', 'Used for unlisted models', '未登録モデルに使用'),
  artist('作者 · {0}', 'Artist · {0}', '作者 · {0}'),
  referenceAvatar('参考头像', 'Reference avatar', '参考アバター'),
  originalWork('原作', 'Original work', '原作'),
  licenseTerms('许可条款', 'License terms', 'ライセンス条件'),
  artistStatement('作者声明', 'Artist\'s statement', '作者の声明'),
  viewSource('  查看出处 ↗', '  View source ↗', '  出典を見る ↗'),
  imageUnavailableMessage(
      '{0} · 图片暂不可用', '{0} · Image unavailable', '{0} · 画像を表示できません'),
  unlistedModel('未收录模型', 'Unlisted model', '未登録モデル'),
  noArtworkInGallery('未收录形象', 'No artwork in gallery', '画像未登録'),
  communityPortrait('社区立绘', 'Community portrait', 'コミュニティの立ち絵'),
  couldNotOpenLink('无法打开链接', 'Could not open link', 'リンクを開けません'),
  copyLink('复制链接', 'Copy link', 'リンクをコピー'),
  opencodeCharacter('OpenCode 拟人', 'OpenCode character', 'OpenCode の擬人化'),
  fullLengthOpencodeCharacterPortrait('OpenCode 拟人全身立绘',
      'Full-length OpenCode character portrait', 'OpenCode 擬人化の全身立ち絵'),
  artistZipzippipe('作者 · ZipZipPipe', 'Artist · ZipZipPipe', '作者 · ZipZipPipe'),
  openCodeArtCredit(
      '同人形象 · 作者说明开放分享与再创作 · 小卡为上半身裁切',
      'Fan art · The artist welcomes sharing and adaptations · Cards use an upper-body crop',
      'ファンアート · 作者は共有と二次創作を認めています · カードには上半身を使用'),
  originalPost('原帖', 'Original post', '元の投稿'),
  toolTerminal('工具终端', 'Tool terminal', 'ツール端末'),
  characterProfile('人物设定', 'Character profile', 'キャラクター設定'),
  trivia('趣闻', 'Trivia', '豆知識'),
  artworkDetails('作品资料', 'Artwork details', '作品情報'),
  fullSize('{0}大图', 'Full-size {0}', '{0} の拡大画像'),
  showArtworkInformation('显示作品信息', 'Show artwork information', '作品情報を表示'),
  imageOnly('只看原图', 'Image only', '原画のみ'),
  // Session and connection status
  available('可用', 'Available', '利用可能'),
  indexing('正在索引', 'Indexing', '索引作成中'),
  noSessionsYet('暂无会话', 'No sessions yet', 'セッションはまだありません'),
  sourceUnavailable('来源不可用', 'Source unavailable', '保存元を利用できません'),
  turnModel('本轮模型', 'Turn model', 'このターンのモデル'),
  turnSelectedModel('本轮选中模型', 'Selected for this turn', 'このターンで選択したモデル'),
  sessionSelectedModel('会话选中模型', 'Session selection', 'セッションで選択したモデル'),
  actualReplyModel('实际回复模型', 'Actual reply model', '実際の応答モデル'),
  modelWithActualReply('{0}（实际回复 {1}）', '{0} (reply: {1})', '{0}（応答: {1}）'),
  actualModelNotReported('实际模型未报告', 'Actual model not reported', '実際のモデル情報なし'),
  latestSessionModel('会话最近模型', 'Latest session model', 'セッションの直近モデル'),
  toolDefaultMessage('工具默认', 'Tool default', 'ツールの既定'),
  lan('局域网', 'LAN', 'LAN'),
  remote('远程', 'Remote', 'リモート'),
  noAccess('无权限', 'No access', '権限なし'),
  readAndWrite('读写', 'Read and write', '読み書き'),
  statusUnconfirmed('状态待确认', 'Status unconfirmed', '状態未確認'),
  running('运行中', 'Running', '実行中'),
  completed('已完成', 'Completed', '完了'),
  failed('失败', 'Failed', '失敗'),
  interrupted('已中断', 'Interrupted', '中断'),
  codexExecutionFailed(
      'Codex 执行失败。请在电脑上的 Codex 原会话查看错误，再决定如何继续。',
      'Codex could not complete the task. Check the error in the original Codex session on your computer before continuing.',
      'Codex の実行に失敗しました。パソコンの元のセッションでエラーを確認してから続けてください。'),
  backgroundInteractionRequired(
      '后台 Codex 收到了确认或输入请求，当前没有可操作的客户端。请在电脑上的 Codex 原会话继续。',
      'Background Codex needs confirmation or input, and no client is available to respond. Continue in the original Codex session on your computer.',
      'バックグラウンドの Codex に確認または入力が必要ですが、応答できるクライアントがありません。パソコンの元のセッションで続けてください。'),
  followupInteractionClosed(
      '本次追问请求了确认或输入，当前请求已关闭。请在电脑上的 Codex 原会话继续。',
      'This follow-up needed confirmation or input and the request has closed. Continue in the original Codex session on your computer.',
      '追加質問に確認または入力が必要でしたが、リクエストは終了しました。パソコンの元のセッションで続けてください。'),
  turnOutcomeUnknown(
      '连接中断后未能确认结果。请在原会话查看本轮记录。',
      'The result could not be confirmed after disconnecting. Check this turn in the original session.',
      '切断後に結果を確認できませんでした。元のセッションでこのターンの記録を確認してください。'),
  noQuestionPreview('无提问摘要', 'No question preview', '質問の概要なし'),
  images('图片 × {0}', 'Images × {0}', '画像 × {0}'),
  windowsPc('Windows 电脑', 'Windows PC', 'Windows パソコン'),
  sharedProject('共享项目', 'Shared project', '共有プロジェクト'),
  followedSession('关注的会话', 'Followed session', 'フォロー中のセッション'),
  connectingRemotely('正在连接远程', 'Connecting remotely', 'リモート接続中'),
  remoteDirect('远程直连', 'Remote direct', 'リモート直接接続'),
  remoteRelay('远程中继', 'Remote relay', 'リモート中継'),
  disconnected('未连上', 'Disconnected', '未接続'),
  // Follow-up delivery and service errors
  computerDidNotReceiveTheTask(
      '电脑未收到任务', 'Computer did not receive the task', 'パソコンはタスクを受信していません'),
  receivedButNoReplyGenerated(
      '电脑已收到，未生成回复', 'Received, but no reply generated', '受信済み・返信なし'),
  receivedWaitingForSync(
      '电脑已接收，等待同步', 'Received, waiting for sync', 'パソコンで受信済み・同期待ち'),
  codexTask('Codex 任务', 'Codex task', 'Codex タスク'),
  textOnlyFollowUp('纯文字追问', 'Text-only follow-up', 'テキストのみの追加質問'),
  lanFollowUp('局域网追问', 'LAN follow-up', 'LAN で追加質問'),
  missingReceiptRetry(
      '尚未收到电脑回执。连接恢复后点「查看状态」。',
      'No receipt from the computer yet. Check status after reconnecting.',
      '受領確認が届いていません。再接続後に「状態を確認」を押してください。'),
  restoreRejectedDraft(
      '电脑未接收这条追问。可恢复草稿，核对连接和权限后再发送。',
      'The computer did not receive this follow-up. Restore the draft, check the connection and permissions, then send it again.',
      'パソコンはこの追加質問を受信していません。下書きを復元し、接続と権限を確認してから再送してください。'),
  draftSaveFailed('无法保存草稿，请重试', 'Could not save draft. Try again.',
      '下書きを保存できませんでした。再試行してください'),
  queueStateSaveFailed(
      '无法保存排队状态，已保留原请求编号',
      'Could not save queue status. The original request ID was kept.',
      'キューの状態を保存できませんでした。元のリクエスト ID は保持されています'),
  queueUnsupported(
      '这台电脑的三叶窗暂不支持查看排队状态。请在电脑上的 Codex 原会话核对任务。{0}',
      'This desktop version cannot check the queue. Check the task in the original Codex session on your computer.{0}',
      'このデスクトップ版ではキューの状態を確認できません。パソコンの元の Codex セッションでタスクを確認してください。{0}'),
  queueUnconfirmed(
      '暂时无法确认排队进度。连接恢复后点「查看状态」。{0}',
      'Queue progress is unavailable. Check status after reconnecting.{0}',
      'キューの進行状況が不明です。再接続後に「状態を確認」を押してください。{0}'),
  deliveryNotConfirmed(
      '尚未确认电脑是否收到。', 'Delivery has not been confirmed.', 'パソコンへの到達を確認できていません。'),
  checkOriginalOrStatus(
      '请核对原会话，或在连接恢复后点「查看状态」。{0}',
      'Check the original session or check status after reconnecting.{0}',
      '元のセッションを確認するか、再接続後に「状態を確認」を押してください。{0}'),
  recoverableDraftSaveFailed(
      '草稿仍可恢复，暂时无法保存到手机',
      'Your draft can still be restored, but could not be saved to the phone',
      '下書きは復元できますが、端末に保存できません'),
  couldNotStopWaitingTryAgain('无法结束等待，请重试',
      'Could not stop waiting. Try again.', '待機を終了できませんでした。再試行してください'),
  threadBusy(
      '原会话仍在运行，完成后可重试',
      'The original session is running. Try again when it finishes.',
      '元のセッションは実行中です。完了後に再試行してください'),
  queueDesktopOwned(
      '桌面仍占用原会话，暂时无法排队，请在电脑上发送',
      'The desktop is using this session and it cannot be queued. Send from the computer.',
      'デスクトップがセッションを使用中でキューに追加できません。パソコンから送信してください'),
  interactionDesktopOwned(
      'Codex 桌面仍持有此会话。请在原窗口处理，或关闭电脑上的该会话后再发起手机互动。',
      'Codex desktop still holds this session. Use its original window, or close the session there before starting a phone interaction.',
      'Codex デスクトップがセッションを使用中です。元の画面で対応するか、パソコンでセッションを閉じてからスマートフォンで対話してください。'),
  interactionNotAuthorized(
      '请在电脑「已配对手机」中为此手机选择「可发起手机互动」。',
      'Allow phone interactions for this phone under Paired phones on your computer.',
      'パソコンの「ペアリング済みの端末」でこの端末にスマートフォンでの対話を許可してください。'),
  resumeOnDesktop(
      '请在电脑端继续或释放该会话，再发送追问',
      'Continue or release this session on the computer before sending a follow-up',
      'パソコンでセッションを再開するか解放してから追加質問を送信してください'),
  remoteSessionUnavailable(
      '电脑上的 Codex 暂不支持这条远程纯文字追问。请更新 Codex，或在电脑上继续。',
      'Desktop Codex does not support this remote text-only follow-up. Update Codex or continue on the computer.',
      'パソコンの Codex はこのリモートのテキスト質問に未対応です。Codex を更新するかパソコンで続けてください。'),
  remoteProviderUnavailable(
      '电脑上的 Codex 未能生成回答。请在电脑上检查模型连接、登录状态或额度后重试。',
      'Codex could not generate a reply. Check the model connection, sign-in and quota on your computer.',
      'Codex が回答を生成できませんでした。パソコンでモデルの接続、ログイン状態、利用枠を確認してください。'),
  remoteTextOnly(
      'Codex 没有给出纯文字回答。请恢复草稿，在电脑「概览 → 已配对手机」为本机开启「可发送 Codex 任务」，或换个问法。',
      'Codex did not return a text reply. Restore the draft and enable Codex tasks for this phone under Overview → Paired phones, or rephrase the question.',
      'Codex からテキスト回答がありませんでした。下書きを復元し、パソコンの「概要 → ペアリング済みの端末」で Codex タスクの送信を許可するか、質問を言い換えてください。'),
  sessionStateUnknown(
      '电脑尚未确认原会话已空闲',
      'The computer has not confirmed the session is idle',
      'パソコンでセッションの待機状態を確認できていません'),
  handleDesktopConfirmation(
      '请先在电脑上处理原会话中的确认',
      'Handle the pending confirmation in the original session on your computer first',
      '先にパソコンの元のセッションで確認操作を行ってください'),
  workingDirectoryUnavailable(
      '请在电脑上确认原会话的工作目录可用',
      'Check that the original working directory is available on the computer',
      'パソコンで元の作業ディレクトリを利用できるか確認してください'),
  accessRevoked(
      '当前通道未获授权。请在电脑「已配对手机」中为这台手机设置权限。',
      'This connection is not authorized. Set permissions for this phone under Paired phones on the computer.',
      'この接続には権限がありません。パソコンの「ペアリング済みの端末」で端末の権限を設定してください。'),
  followupNotAuthorized(
      '请在电脑的「已配对手机」中为当前通道开启读写权限，再恢复草稿。',
      'Enable read and write for this connection under Paired phones on the computer, then restore the draft.',
      'パソコンの「ペアリング済みの端末」でこの接続に読み書きを許可し、下書きを復元してください。'),
  followupUnavailable(
      '电脑暂时无法处理追问，请稍后重试',
      'The computer cannot handle this follow-up right now. Try again later.',
      '今はパソコンで追加質問を処理できません。しばらくしてから再試行してください'),
  followupStateChanged(
      '发送权限或会话状态已变化。请刷新会话后恢复草稿。',
      'Permissions or session status changed. Refresh the session before restoring the draft.',
      '権限またはセッションの状態が変わりました。セッションを更新してから下書きを復元してください。'),
  followupConflict(
      '电脑上的请求与本条草稿不一致。请核对会话记录后再发送。',
      'The request on the computer differs from this draft. Check the session history before sending again.',
      'パソコンのリクエストがこの下書きと一致しません。再送前にセッション履歴を確認してください。'),
  enterCharacters(
      '请输入 1–2000 个字符', 'Enter 1–2000 characters', '1～2000 文字で入力してください'),
  sessionNotShared(
      '电脑上无法打开原会话。请在电脑确认它仍在已共享的项目里。',
      'Cannot open the original session. Check that its project is still shared on the computer.',
      '元のセッションを開けません。パソコン側でプロジェクトが現在も共有されているか確認してください。'),
  followupRequiresLan(
      '请连接电脑的局域网后发送',
      'Connect to the computer\'s LAN before sending',
      'パソコンと同じ LAN に接続してから送信してください'),
  renewPairingOnDesktop(
      '配对已失效。请在电脑生成新二维码并重新扫码。',
      'Pairing expired. Generate a new QR code on the computer and scan it.',
      'ペア設定が失効しました。パソコンで新しい QR コードを生成して読み取ってください。'),
  // Android notification content
  clovertapLiveUpdates(
      '三叶窗 · 实时关注', 'CloverTap · Live updates', 'CloverTap · ライブ更新'),
  noticeTurnRunning(
      '电脑刚确认本轮仍在运行，点按查看。',
      'The computer just confirmed this turn is running. Tap to view.',
      'パソコンでターンの実行中を確認しました。タップして表示。'),
  noticeTurnCompleted('最近同步的轮次已完成，点按查看。',
      'The last synced turn completed. Tap to view.', '直近のターンが完了しました。タップして表示。'),
  noticeTurnFailed('最近同步的轮次失败，点按查看。',
      'The last synced turn failed. Tap to view.', '直近のターンが失敗しました。タップして表示。'),
  noticeTurnInterrupted(
      '最近同步的轮次已中断，点按查看。',
      'The last synced turn was interrupted. Tap to view.',
      '直近のターンが中断されました。タップして表示。'),
  noticeTurnUnconfirmed(
      '正在关注 · 等待电脑确认本轮结果',
      'Following · Waiting for the computer to confirm the result',
      'フォロー中 · パソコンの結果確認待ち'),
  fromCompletionNotice('来自通知', 'From notification', '通知から'),
  finalReply('最终回复', 'Final reply', '最終回答'),
  desktopPreview('请在电脑端查看此预览。', 'View this preview on your computer.',
      'このプレビューはパソコンでご覧ください。'),
  notificationReplyUnavailable(
    '这轮已完成，暂时无法读取最终回复',
    'This turn completed, but its final reply is unavailable',
    'このターンは完了しましたが、最終回答を取得できません',
  ),
  // Settings
  followSystem('跟随系统', 'Follow system', 'システムに合わせる'),
  appLanguage('应用语言', 'App language', 'アプリの言語'),
  couldNotSaveLanguageSettings(
      '语言设置保存失败', 'Could not save language settings', '言語設定を保存できませんでした'),
  localSessionCache('本机会话缓存', 'Local session cache', '端末のセッションキャッシュ'),
  storageUsageUnavailable(
      '暂时无法统计占用', 'Storage usage unavailable', '使用量を取得できません'),
  storageUsed('已占用 {0}', '{0} used', '{0} 使用中'),
  calculatingStorageUsage('正在统计占用', 'Calculating storage usage', '使用量を計算中'),
  cacheHelp(
      '缓存用于离线查看已经读到的会话内容。',
      'Read previously opened sessions offline using this cache.',
      'このキャッシュで、読み込み済みのセッションをオフラインでも閲覧できます。'),
  clearLocalSessionCache(
      '清除本机会话缓存', 'Clear local session cache', '端末のセッションキャッシュを消去'),
  clearCacheAction('清除缓存', 'Clear cache', 'キャッシュを消去'),
  clearLocalSessionCacheHelp(
      '清除后，已缓存的会话内容将无法离线查看。联网后可以重新读取。',
      'Clearing removes offline copies of sessions. You can reopen them when connected.',
      '消去すると、キャッシュ済みのセッションをオフラインで閲覧できなくなります。接続後に再度開けます。'),
  localSessionCacheCleared(
      '本机会话缓存已清除', 'Local session cache cleared', '端末のセッションキャッシュを消去しました'),
  couldNotClearLocalSessionCache('本机会话缓存清除失败',
      'Could not clear local session cache', '端末のセッションキャッシュを消去できませんでした'),
  off('已关闭', 'Off', 'オフ'),
  allowed('已允许', 'Allowed', '許可'),
  allowedSomeCategoriesOff(
      '已允许 · 有类别关闭', 'Allowed · Some categories off', '許可・一部カテゴリがオフ'),
  appearance('外观', 'Appearance', '外観'),
  lightAppearance('白色', 'Light', 'ライト'),
  darkAppearance('黑色', 'Dark', 'ダーク'),
  couldNotSaveAppearance(
      '外观保存失败', 'Could not save appearance', '外観を保存できませんでした'),
  generalSettings('通用', 'General', '一般'),
  simpleLayout('极简布局', 'Minimal layout', 'シンプルなレイアウト'),
  cardMotion('卡包动效', 'Card motion', 'カードの動き'),
  moreActions('更多', 'More', 'その他'),
  onlineDeviceCount('{0} 台在线', '{0} online', '{0} 台オンライン'),
  sharedToolCount('{0} 个工具', '{0} tools', 'ツール {0} 件'),
  stackToolCards('叠起卡包', 'Stack cards', 'カードを重ねる'),
  expandToolCards('展开卡包', 'Spread cards', 'カードを広げる'),
  sessionProgressUnavailable(
      '暂无进展摘要', 'No progress summary yet', '進捗の概要はまだありません'),
  atlasCloseUp('近景', 'Close-up', '近景'),
  atlasFullBody('全身', 'Full body', '全身'),
  atlasCall('呼叫', 'Call', '呼びかける'),
  atlasGreeting('在呢。', 'I’m here.', 'ここにいるよ。'),
  atlasGptGreeting(
    '在呢。今晚也一起值班吧。',
    'I’m here. Let’s keep watch together tonight.',
    'ここにいるよ。今夜も一緒に見守ろう。',
  ),
  atlasClaudeGreeting(
    '书签夹好了，我们从哪一页开始？',
    'I’ve marked the page. Where shall we start?',
    'しおりを挟んだよ。どのページから始めようか？',
  ),
  atlasQwenGreeting(
    '来啦！今天也有新消息吗？',
    'I’m here! Any news today?',
    '来たよ！今日も新しい知らせはある？',
  ),
  atlasProfile('角色档案', 'Character profile', 'キャラクタープロフィール'),
  portraitMotionInterval('自动播放间隔', 'Auto-play interval', '自動再生間隔'),
  portraitMotionSeconds('{0} 秒', '{0} s', '{0} 秒'),
  portraitMotionAutoOff('关闭自动播放', 'Auto-play off', '自動再生オフ'),
  portraitMotionTap(
      '点击角色播放', 'Play when tapping a character', 'キャラクターをタップして再生'),
  playPortraitMotion('播放角色动作', 'Animate character', 'キャラクターを動かす'),
  couldNotSavePortraitMotion('角色动作设置保存失败',
      'Could not save character animation settings', 'キャラクターの動きの設定を保存できませんでした'),
  phoneHomeScreen('手机桌面', 'Phone home screen', 'ホーム画面'),
  notifications('通知', 'Notifications', '通知'),
  systemNotifications('系统通知', 'System notifications', 'システム通知'),
  dataAndVersion('数据与版本', 'Data and version', 'データとバージョン'),
  aboutClovertap('关于 CloverTap', 'About CloverTap', 'CloverTap について'),
  buildVersion('{0} · 版本号 {1}', '{0} · Build {1}', '{0} · ビルド {1}'),
  moe('萌主题', 'Moe', '萌え'),
  minimal('极简', 'Minimal', 'シンプル'),
  // Tool cards and filters
  lastRunning('上次运行中', 'Last seen running', '最終同期時に実行中'),
  lastRunningHelp(
      '最近一次记录为运行中，本轮结果待确认。',
      'The last record showed this turn running. Its result is unconfirmed.',
      '最後の記録では実行中です。このターンの結果は未確認です。'),
  lastRunningSemantics('运行中，上次同步记录，本轮结果待确认',
      'Running at last sync, result unconfirmed', '最終同期時は実行中、結果は未確認'),
  filterCount('筛选 · {0}', 'Filters · {0}', '絞り込み · {0}'),
  sessionList('会话列表', 'Session list', 'セッション一覧'),
  searchSessions('搜索标题或项目', 'Search titles or projects', 'タイトル・プロジェクトを検索'),
  clearSessionSearch('清除搜索', 'Clear search', '検索をクリア'),
  readerDirectory('目录', 'Index', '目次'),
  progressRecords('进展记录 · {0} 条', 'Progress · {0}', '進捗記録 · {0} 件'),
  filters('筛选', 'Filters', '絞り込み'),
  lastSyncPrefix('{0} · 最近同步于 ', '{0} · Last sync ', '{0} · 最終同期 '),
  sessions('会话', 'Sessions', 'セッション'),
  sessionCount('{0} 个会话', 'Sessions: {0}', '{0} 件のセッション'),
  noSessionsMatchTheseFilters(
      '此筛选下暂无会话', 'No sessions match these filters', '条件に一致するセッションはありません'),
  noSyncedSessionsYet(
      '暂无已同步会话', 'No synced sessions yet', '同期済みのセッションはまだありません'),
  noCachedSessions('暂无缓存会话', 'No cached sessions', 'キャッシュ済みのセッションはありません'),
  unknownDate('日期未知', 'Unknown date', '日付不明'),
  today('今天', 'Today', '今日'),
  yesterday('昨天', 'Yesterday', '昨日'),
  monthDay('{0}{1}月{2}日', '{0}{1}/{2}', '{0}{1}月{2}日'),
  filteredModel('筛选模型', 'Filtered model', '絞り込み中のモデル'),
  lastActiveModel('最近活跃模型', 'Last active model', '直近のモデル'),
  artworkAndCredits('立绘与出处', 'Artwork and credits', '立ち絵と出典'),
  backToTool('返回 {0}', 'Back to {0}', '{0} に戻る'),
  clearFilter('清除 {0} 筛选', 'Clear {0} filter', '{0} の絞り込みを解除'),
  filterSessions('筛选会话', 'Filter sessions', 'セッションを絞り込む'),
  closeFilters('关闭筛选', 'Close filters', '絞り込みを閉じる'),
  model('模型', 'Model', 'モデル'),
  allModels('所有模型', 'All models', 'すべてのモデル'),
  project('项目', 'Project', 'プロジェクト'),
  allProjects('所有项目', 'All projects', 'すべてのプロジェクト'),
  reset('重置', 'Reset', 'リセット'),
  viewSessions('查看会话', 'View sessions', 'セッションを表示'),
  viewSessionsCount('查看 {0} 个会话', 'View sessions ({0})', '{0} 件のセッションを表示'),
  viewToolSessions('查看 {0} 的会话', 'View {0} sessions', '{0} のセッションを表示'),
  toolCardsLabel('工具卡片', 'Tool cards', 'ツールカード'),
  sharedLabel('已共享', 'Shared', '共有済み'),
  cached('缓存', 'Cached', 'キャッシュ'),
  lastUsedModel('最近使用模型', 'Last used model', '最後に使用したモデル'),
  walletRecentUsedModel('最近使用的模型', 'Recently used model', '最近使用したモデル'),
  walletRecentSelectedModel(
      '最近会话所选模型', 'Recent session selection', '最近のセッションで選択したモデル'),
  walletReplyModelNotReported(
      '实际回复模型未报告', 'Reply model not reported', '実際の応答モデルは未報告'),
  cachedModelEvidence(
      '缓存会话 · {0}', 'Cached session · {0}', 'キャッシュ済みのセッション · {0}'),
  recentSessionModelEvidence('最近会话记录', 'Recent session record', '最近のセッション記録'),
  activeSessionModelEvidence('活动会话记录', 'Active session record', '実行中セッションの記録'),
  noSharedSessionsYet('暂无共享会话', 'No shared sessions yet', '共有セッションなし'),
  selectedInActiveSession(
      '活动会话选中', 'Selected in active session', '実行中のセッションで選択'),
  usedInActiveSession(
      '进行中会话使用的模型', 'Model used in the active session', '実行中のセッションで使用中のモデル'),
  selectedInRecentSession(
      '最近会话选中', 'Selected in recent session', '最近のセッションで選択'),
  toolConfigurationModel('新会话默认', 'Default for new sessions', '新規セッションの既定モデル'),
  openTool('进入工具', 'Open tool', 'ツールを開く'),
  portraits('角色立绘', 'Portraits', 'キャラクター立ち絵'),
  cardDeck('动态卡包', 'Card deck', 'カードデッキ'),
  browseOtherCharacters('浏览其他角色', 'Browse other characters', '他のキャラクターを見る'),
  deckCount('{0} 张卡片', 'Cards in deck: {0}', '{0} 枚のカード'),
  collapse('收起', 'Collapse', '折りたたむ'),
  expand('展开', 'Expand', '展開'),
  expandAllCards(
      '{0}，展开全部 {1} 张卡片', '{0}, expand all {1} cards', '{0}、全 {1} 枚のカードを展開'),
  expandAll('展开全部', 'Expand all', 'すべて展開'),
  cameraPermissionHelp(
      '相机权限已关闭。请在系统设置中允许使用相机，或返回粘贴配对码。',
      'Camera access is off. Allow camera access in system settings, or go back and paste the pairing code.',
      'カメラの権限がオフです。システム設定で許可するか、戻ってペア設定コードを貼り付けてください。'),
  cameraUnavailableHelp(
      '相机暂不可用，请返回粘贴配对码。',
      'Camera unavailable. Go back and paste the pairing code.',
      'カメラを使用できません。戻ってペア設定コードを貼り付けてください。'),
  untitledSession('未命名会话', 'Untitled session', '無題のセッション'),
  newSession('新会话', 'New session', '新しいセッション'),
  ungrouped('未分组', 'Ungrouped', '未グループ化'),
  modelArtLabel('{0}{1}', '{0} · {1}', '{0}の{1}');

  const MobileCopy(this.zh, this.en, this.ja);
  final String zh, en, ja;

  // Non-widget presentation (including background notifications) uses the same
  // resolved language as the foreground app.
  static Locale activeLocale =
      resolveCloverLocale(null, PlatformDispatcher.instance.locales);
  static final _argument = RegExp(r'\{(\d+)\}');
  String get current => render(activeLocale);
  String format(List<Object?> arguments) => render(activeLocale, arguments);

  String of(BuildContext context, [List<Object?> arguments = const []]) =>
      render(Localizations.localeOf(context), arguments);

  String render(Locale locale, [List<Object?> arguments = const []]) {
    final template = switch (locale.languageCode) {
      'zh' => zh,
      'ja' => ja,
      _ => en,
    };
    if (arguments.isEmpty) return template;
    return template.replaceAllMapped(
        _argument, (m) => arguments[int.parse(m[1]!)].toString());
  }
}
