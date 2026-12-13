# Android 0.4.63 源码结构

| 功能 | 源码入口 | 回归入口 |
| --- | --- | --- |
| 设备状态 | [monitor.dart](../mobile/lib/monitor.dart) 在回到前台和网络恢复时检查设备。[device_groups.dart](../mobile/lib/features/devices/device_groups.dart) 单独统计正在确认的设备。[home.dart](../mobile/lib/home.dart) 根据当前页面控制会话同步。[服务端协议](../server/README.md#设备在线状态) | [monitor_transport_test.dart](../mobile/test/monitor_transport_test.dart)、[device_book_test.dart](../mobile/test/device_book_test.dart)、[iroh.test.ts](../server/test/iroh.test.ts) |
| 工具卡包 | [tool_wallet.dart](../mobile/lib/tool_wallet.dart) 维护 187 dp 卡高、静态卡头、34 dp 叠放间距和「查看会话」入口。[home.dart](../mobile/lib/home.dart) 保存各设备展开状态。 | [device_home_test.dart](../mobile/test/device_home_test.dart) |
| 会话列表与筛选 | [tool_sessions.dart](../mobile/lib/tool_sessions.dart) 组合现有搜索、项目与模型筛选，保留取消后的阅读位置。 | [message_composer_parity_test.dart](../mobile/test/message_composer_parity_test.dart)、[device_home_test.dart](../mobile/test/device_home_test.dart) |
| 会话详情、回执与预览 | [conversation.dart](../mobile/lib/conversation.dart) 负责阅读位置，[monitor_followups.dart](../mobile/lib/monitor_followups.dart) 保存草稿和回执，[desktop_preview_text.dart](../mobile/lib/desktop_preview_text.dart) 本地化桌面预览提示。[codex-log.ts](../server/codex-log.ts) 提取正文、受支持的桌面卡片与预览引用。 | [monitor_followups_test.dart](../mobile/test/monitor_followups_test.dart)、[conversation_order_test.dart](../mobile/test/conversation_order_test.dart)、[codex-log.test.ts](../server/test/codex-log.test.ts) |
| 完成通知 | [follows.dart](../mobile/lib/follows.dart) 处理关注与完成轮次，[CompletionNotifications.kt](../mobile/android/app/src/main/kotlin/cn/agentmonitor/agent_monitor/CompletionNotifications.kt) 按会话合并并记录系统通知的轮次快照。点击后，阅读页从授权历史定位到该轮最终回复的开头。 | [session_follows_test.dart](../mobile/test/session_follows_test.dart)、[notification_turn_test.dart](../mobile/test/notification_turn_test.dart) |
| 角色图鉴与动效 | [character_art.dart](../mobile/lib/model_art/character_art.dart) 为工具卡和图鉴提供立绘、镜头与眼帧。[资源与署名](../mobile/assets/character_art/README.md) | [图鉴与卡面测试](../mobile/test/model_art/) |
| 竖屏图鉴和赏卡 | [portrait_stage_layout.dart](../mobile/lib/model_art/portrait_stage_layout.dart) 先测量顶栏和底部内容，再分配剩余高度。短屏或大字号下可滚动，展开出处时保持卡面位置。 | [model_art_test.dart](../mobile/test/model_art/model_art_test.dart)、[work_viewer_test.dart](../mobile/test/model_art/work_viewer_test.dart) |
| 收藏卡册 | [device_overview.dart](../mobile/lib/device_overview.dart) 提供独立入口。[card_album.dart](../mobile/lib/model_art/card_album.dart) 维护筛选、卡款和返回位置。[CardAlbumStage.kt](../mobile/android/app/src/main/kotlin/cn/agentmonitor/agent_monitor/CardAlbumStage.kt) 加载本地特别款。 | [device_home_test.dart](../mobile/test/device_home_test.dart) 中的 `home album keeps` 覆盖 390 dp 浅色和 320 dp 深色双倍字号。 |

从新检出运行 [源码构建指南](BUILD.md) 的 Flutter 静态分析、Flutter 测试与 Node 服务测试。工具卡和会话测试使用合成设备及会话，覆盖浅色、深色、窄屏、减少动态效果和真实页面路由。

## 复现 0.4.63 界面截图

在 Windows 上装好 [Flutter 和项目依赖](BUILD.md#android-和-rust-jni) 后，从仓库根目录运行以下命令。截图中的设备、会话和配对均由测试生成。默认使用 Windows 的 Segoe UI、Noto Sans SC、Georgia 和宋体，字体路径可在[截图入口](../mobile/test/preview/capture.dart)中查看。

```powershell
Push-Location mobile
$env:CLOVER_PREVIEW_OUTPUT = Join-Path $env:TEMP 'clovertap-album-preview'
$env:CLOVER_PREVIEW_ALBUM_LAYOUT = '1'
flutter test --no-pub test/preview/capture.dart
Pop-Location
```

测试输出 390 × 844 逻辑像素、2 倍像素密度的深浅色 PNG，涵盖更多菜单、图鉴、呼叫、卡墙、拖动和换款。组件截图显示特别款的静态素材。在 Android 上可分别打开 Claude、Gemini、DeepSeek 的特别款，验证拖动、松手回弹、切换卡款及系统减少动态效果。

[卡面素材和脚本](../mobile/assets/card_album/)已随源码提供，正常构建无需重新导入。[导入工具](../mobile/tool/import-card-album.cjs)仅供重新制作资源时使用，需要另备定稿 HTML、纸纹脚本和上游分层素材，具体输入路径见脚本开头。[来源与许可](../THIRD_PARTY_NOTICES.md#收藏卡册)
