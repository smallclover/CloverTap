# Android 0.4.60 源码结构

| 功能 | 源码入口 | 回归入口 |
| --- | --- | --- |
| 工具卡包 | [tool_wallet.dart](../mobile/lib/tool_wallet.dart) 维护 187 dp 卡高、静态卡头、34 dp 叠放间距和「查看会话」入口。[home.dart](../mobile/lib/home.dart) 保存各设备展开状态。 | [device_home_test.dart](../mobile/test/device_home_test.dart) |
| 会话列表与筛选 | [tool_sessions.dart](../mobile/lib/tool_sessions.dart) 组合现有搜索、项目与模型筛选，保留取消后的阅读位置。 | [message_composer_parity_test.dart](../mobile/test/message_composer_parity_test.dart)、[device_home_test.dart](../mobile/test/device_home_test.dart) |
| 会话详情、回执与预览 | [conversation.dart](../mobile/lib/conversation.dart) 负责阅读位置，[monitor_followups.dart](../mobile/lib/monitor_followups.dart) 保存草稿和回执，[desktop_preview_text.dart](../mobile/lib/desktop_preview_text.dart) 本地化桌面预览提示。[codex-log.ts](../server/codex-log.ts) 提取正文、受支持的桌面卡片与预览引用。 | [monitor_followups_test.dart](../mobile/test/monitor_followups_test.dart)、[conversation_order_test.dart](../mobile/test/conversation_order_test.dart)、[codex-log.test.ts](../server/test/codex-log.test.ts) |
| 完成通知 | [follows.dart](../mobile/lib/follows.dart) 处理关注与完成轮次，[CompletionNotifications.kt](../mobile/android/app/src/main/kotlin/cn/agentmonitor/agent_monitor/CompletionNotifications.kt) 按会话合并并记录系统通知的轮次快照。点击后，阅读页从授权历史定位到该轮最终回复的开头。 | [session_follows_test.dart](../mobile/test/session_follows_test.dart)、[notification_turn_test.dart](../mobile/test/notification_turn_test.dart) |
| 角色图鉴与动效 | [character_art.dart](../mobile/lib/model_art/character_art.dart) 为工具卡和图鉴提供立绘、镜头与眼帧。[资源与署名](../mobile/assets/character_art/README.md) | [图鉴与卡面测试](../mobile/test/model_art/) |

从新检出运行 [源码构建指南](BUILD.md) 的 Flutter 静态分析、Flutter 测试与 Node 服务测试。工具卡和会话测试使用合成设备及会话，覆盖浅色、深色、窄屏、减少动态效果和真实页面路由。
