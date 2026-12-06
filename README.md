<p align="center">
  <img src="site/assets/xiaoye.png" alt="小叶报信，三叶窗的公开项目形象" width="100">
</p>

# 三叶窗（CloverTap）

[简体中文](docs/USAGE.md) · [English](docs/QUICKSTART.en.md) · [日本語](docs/QUICKSTART.ja.md)

在安卓上查看 Windows 电脑主动共享的 Codex、OpenCode 和 DeepSeek Harness 会话。离开电脑后也能查任务进度、读回复和附件，或关注会话完成通知。

[项目介绍](https://smallclover.github.io/CloverTap/) · [使用指南](docs/USAGE.md) · [源码构建](docs/BUILD.md) · [数据与隐私](docs/PRIVACY.md)

## 萌主题实拍

| 角色图鉴 | 工具卡包 | 设备卡片 |
| :---: | :---: | :---: |
| [<img src="site/assets/preview/gallery.webp" width="240" alt="角色图鉴里的 Claude 全身立绘">](site/assets/preview/gallery.webp) | [<img src="site/assets/preview/tool-wallet.webp" width="240" alt="带 GPT 立绘的 Codex 卡片和叠放的 OpenCode、DeepSeek Harness 卡片">](site/assets/preview/tool-wallet.webp) | [<img src="site/assets/preview/device-cards.webp" width="240" alt="带 GPT 和 Claude 立绘的在线、离线设备卡片">](site/assets/preview/device-cards.webp) |
| 查看完整立绘、设定和出处 | 翻到对应工具，再打开会话 | 看连接状态和最近活跃模型 |

上图来自 Android 开发版，设备名称和任务为演示数据。GPT 和 Claude 立绘由 [ZipZipPipe](https://www.pixiv.net/artworks/148186519) 创作，按作者说明作非商业展示。[截图版本与素材出处](site/assets/sources.txt)

## 先认识小叶报信和代班终端

<img src="site/assets/terminal.webp" alt="代班终端，屏幕亮着绿色提示符的机器人" width="148" align="right">

**小叶报信**是三叶窗的项目形象。**代班终端**是模型未识别时的默认形象。公开源码可在「萌主题」和「极简」间切换，角色图鉴与工具卡使用仓库随附的原创终端图示来区分模型，并显示会话实际报告的模型。上方小叶与右侧终端是项目介绍插画。[素材与许可](THIRD_PARTY_NOTICES.md)

<br clear="all">

应用随包的原创终端图示示例

| GPT | Claude | DeepSeek |
| :---: | :---: | :---: |
| <img src="mobile/assets/models/terminal-gpt.png" alt="GPT 的绿色边框终端图示" width="64"> | <img src="mobile/assets/models/terminal-claude.png" alt="Claude 的橙色边框终端图示" width="64"> | <img src="mobile/assets/models/terminal-deepseek.png" alt="DeepSeek 的蓝色边框终端图示" width="64"> |

## 公开源码能做什么

| 你想做的事 | 公开源码提供的能力 |
| --- | --- |
| 查看电脑上的会话 | 电脑按工具选择共享项目。手机可读标题、进度、正文及支持的附件，缓存过的正文和缩略图可离线打开。 |
| 在外查看进度 | 手机可以通过局域网或 Iroh 连回电脑。Iroh 支持直连或中继，电脑需要开机并运行服务。 |
| 继续追问 Codex | 电脑可为指定手机开启「可追问（纯文字）」。共享且空闲的 Codex 会话可以接收文字追问，工具和命令在此模式下关闭。可直接写入时记录进 Codex 历史，桌面仍持有写入锁时可能标记「仅三叶窗」。 |
| 关注任务完成 | 手机可关注会话，并在系统允许后台运行及通知时收到完成提醒。OpenCode 和 DeepSeek Harness 提供只读会话访问。 |

## 三步从源码开始

1. 按[构建指南](docs/BUILD.md)构建安卓应用。电脑可使用从源码构建的 Windows 管理端，也可直接运行 Node 服务。
2. 在 Windows「本机工具」添加来源，选出要共享的项目或工作区。手机在「我的设备 → 配对电脑」扫描对应该连接方式的码，新配对默认只读。
3. 在手机打开电脑和工具查看会话。连接设置、远程配对与撤销操作见[使用指南](docs/USAGE.md)。

## 开发预览

当前公开源码版本为 **0.4.23（34）**。**0.4.28（39）开发预览**包括统一配对码、局域网与 Iroh 自动切换及逐手机的双通道授权。预览的远程连接默认只读，获得读写授权后可处理原生 Codex 补充输入。审批取决于 Codex 提供的决定和 Windows 运行环境。

**0.4.29（40）开发预览**加入简体中文、英语和日语。Windows 与 Android 可分别跟随系统，或在各自设置中选定语言。当前公开源码 0.4.23 的界面为中文。[中文使用说明](docs/USAGE.md) · [English guide](docs/QUICKSTART.en.md) · [日本語ガイド](docs/QUICKSTART.ja.md)

开发预览提供黑白小叶报信图标，模型图鉴与设备卡加入按实际模型选择的更多角色形象。第三方形象按各自的出处和使用声明维护。公开仓库的原创终端图示及项目介绍插画见上文。

## 文档与许可

- [源码构建](docs/BUILD.md)和[配置与使用](docs/USAGE.md)覆盖 Android、Windows 服务和 Iroh。
- [数据与隐私](docs/PRIVACY.md)说明共享范围、证书、凭据、缓存及模型请求的数据流。
- 源码分为 [Android](mobile/)、[Windows 管理端](desktop/)、[Node 服务](server/)和 [Iroh 组件](transport/iroh/)。
- CloverTap 的原创源码、文档与随附原创资源采用 [MIT 许可证](LICENSE)。上游依赖、工具说明与素材出处见[第三方许可与素材](THIRD_PARTY_NOTICES.md)。
