<p align="center">
  <img src="site/assets/xiaoye.png" alt="小叶报信，三叶窗的公开项目形象" width="100">
</p>

# 三叶窗（CloverTap）

[简体中文](docs/USAGE.md) · [English](docs/QUICKSTART.en.md) · [日本語](docs/QUICKSTART.ja.md)

在安卓上查看 Windows 电脑主动共享的 Codex、OpenCode 和 DeepSeek Harness 会话。离开电脑后也能查任务进度、读回复和附件，关注会话完成通知，也可以在电脑授权后继续共享的 Codex 原会话。

[项目介绍](https://smallclover.github.io/CloverTap/) · [使用指南](docs/USAGE.md) · [源码构建](docs/BUILD.md) · [数据与隐私](docs/PRIVACY.md)

## 萌主题实拍

| 角色图鉴 | 工具卡包 | 设备卡片 |
| :---: | :---: | :---: |
| [<img src="site/assets/preview/gallery.webp" width="240" alt="角色图鉴里的 Claude 全身立绘">](site/assets/preview/gallery.webp) | [<img src="site/assets/preview/tool-wallet.webp" width="240" alt="带 GPT 立绘的 Codex 卡片和叠放的 OpenCode、DeepSeek Harness 卡片">](site/assets/preview/tool-wallet.webp) | [<img src="site/assets/preview/device-cards.webp" width="240" alt="带 GPT 和 Claude 立绘的在线、离线设备卡片">](site/assets/preview/device-cards.webp) |
| 查看完整立绘、设定和出处 | 翻到对应工具，再打开会话 | 看连接状态和最近活跃模型 |

上图来自早期 Android 开发版，设备名称和任务为演示数据。GPT 和 Claude 立绘由 [ZipZipPipe](https://www.pixiv.net/artworks/148186519) 创作，按作者说明作非商业展示。[截图版本与素材出处](site/assets/sources.txt)

## 萌主题

<img src="mobile/assets/models/default-robot.webp" alt="代班终端，一台亮着绿色光标的老式终端机器人" width="152" align="right">

- **小叶报信。** 举着带对勾消息牌的小叶是启动图标。到「设置 → 外观 → 应用图标」可换白底或黑底。
- **代班终端。** 设备横幅没有可辨认的模型形象时，由这台亮着绿色光标的终端代班。
- **模型图鉴。** 萌主题在可识别时按会话实际报告的模型显示形象。打开「角色图鉴」可放大立绘，并在「作品资料」查看作者、出处和使用说明。
- **极简。** 顶栏可切换「萌主题」与「极简」。极简使用黑白图标，保留设备、会话和工具入口。

[角色素材与授权](mobile/assets/models/README.md)

<br clear="all">

<img src="mobile/assets/models/gpt.jpg" alt="本地随包 GPT 图鉴的白发龙娘全身立绘" width="76"> 本地随包图鉴示例 · GPT 白发龙娘，作者 ZipZipPipe。[出处与使用声明](mobile/assets/models/README.md#工具卡与详情插画)

## 三步上手

以下步骤适用于 Windows 源码和 Android 发布版 **0.4.30（41）**。

1. 打开 Windows 三叶窗，在「工具 → 添加工具」选出要共享的项目，再在「概览」确认服务正在运行。Windows 管理端或 Node 服务可按[构建指南](docs/BUILD.md)准备。
2. 安卓安装 [0.4.30（41）APK](https://github.com/smallclover/CloverTap/releases/download/v0.4.30/CloverTap-v0.4.30.apk)。同签名覆盖升级保留原绑定。从电脑打开「配对手机」，在安卓「我的设备 → 配对手机 → 扫描二维码」扫同一张码。
3. 在安卓打开电脑，再选工具和会话。手机优先尝试局域网，外出自动尝试 Iroh，回到局域网后自动切回。设备页会显示实际通道和权限，Iroh 直连与中继均使用远程权限。

## 选择界面语言

在 Windows 和 Android 各自的「设置」中打开「语言」，选择「跟随系统」「简体中文」「English」或「日本語」。手动选择立即生效，重启后保留。比如，可以让电脑显示 English，同时让手机显示日本語。

首次启动或选择「跟随系统」时，应用按本机系统语言列表从前往后查找。遇到任意中文（含繁体中文）就用简体中文，遇到英语或日语就用对应语言。整份列表都不支持或为空时用英语。跟随期间，调整系统语言顺序会同步更新界面。会话正文、模型标识和工具输出保留原文。

## 发任务与处理互动

新绑定默认局域网读写、远程只读。需要从外网发任务时，在电脑「概览 → 已配对手机」只打开这台手机的「远程权限… → 读写」。在共享 Codex 会话的多行输入框中直接发送。空闲且无人持有时优先启动手机互动。桌面持有或已有轮次运行时，会在原生队列允许时排队。发送状态随原消息更新，回执中断时可点「查看状态」查询同一条请求。

互动轮次沿用 Codex 续接时明确返回的规划设置。排队轮次由持有会话的 Codex 执行。在「待你处理」里提交原生补充输入或处理审批。命令只提供取消选项时，手机显示「拒绝并中止本轮」。「本次同意」取决于电脑运行环境的只读沙箱预检和 Codex 是否提供一次性同意选项。用完后将远程权限改回只读，在手机仍用流量时核对。桌面仍持有的会话，其互动在原 Codex 窗口处理。[互动操作步骤](server/QUICKSTART-Windows.md#codex-mobile-interaction)

## 文档与许可

- [源码构建](docs/BUILD.md)和[配置与使用](docs/USAGE.md)覆盖 Android、Windows 服务和 Iroh。
- [数据与隐私](docs/PRIVACY.md)说明共享范围、证书、凭据、缓存及模型请求的数据流。
- 源码分为 [Android](mobile/)、[Windows 管理端](desktop/)、[Node 服务](server/)和 [Iroh 组件](transport/iroh/)。
- CloverTap 的原创源码、文档与随附原创资源采用 [MIT 许可证](LICENSE)。上游依赖、工具说明与素材出处见[第三方许可与素材](THIRD_PARTY_NOTICES.md)。
