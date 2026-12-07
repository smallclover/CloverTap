<img src="site/assets/xiaoye.png" alt="三叶窗原创角色小叶报信" width="88" align="right">

# 三叶窗（CloverTap）

在安卓手机上查看 Windows 电脑共享的 AI 编程会话。离开电脑也能读回复、看任务进度和关注完成通知。需要继续 Codex 会话时，可以在电脑授权后从手机发送消息。

[当前公开下载](https://github.com/smallclover/CloverTap/releases/latest) · [三步上手](#三步上手) · [项目展示](https://smallclover.github.io/CloverTap/)

[简体中文](docs/USAGE.md) · [English](docs/QUICKSTART.en.md) · [日本語](docs/QUICKSTART.ja.md)

GitHub Releases 当前提供 **Android 0.4.30（41）** APK。Windows 管理端可按[公开源码构建指南](docs/BUILD.md)构建。下方另有开发预览。

## 三步上手

1. **电脑选择共享范围。** 打开 Windows 三叶窗，在「工具 → 添加工具」选择已安装的工具，再选择要共享的项目或工作区。在「概览」确认服务已运行。
2. **手机扫码配对。** 安装 Android 应用后，在电脑打开「配对手机」。在安卓选择「我的设备 → 配对手机 → 扫描二维码」。每张码五分钟内可绑定一台手机。
3. **打开一条会话。** 在手机选择电脑、工具卡，再点「进入工具」。电脑保持开机联网时，手机优先走局域网，离开后尝试 Iroh。设备页会显示实际连接方式和权限。

公开版支持 **Codex、OpenCode、DeepSeek Harness** 的会话浏览、活动关注与完成通知。仅 Codex 支持在获得读写权限后继续已共享的会话。新配对默认局域网读写、远程只读，Iroh 直连与中继均使用远程权限。[共享与权限](docs/USAGE.md)

## 开发预览

以下为 **Android 0.4.40（51）** 开发版实拍。Windows 管理端另有 **0.4.37（48）** 开发版。公开下载与公开源码目前为 **0.4.30（41）**。

| 工具卡包 | 会话状态 |
| :---: | :---: |
| [<img src="site/assets/preview/qoder-wallet.webp" width="260" alt="Android 工具卡包，Qoder 卡片显示 Qwen Flash 和 Qwen 立绘">](site/assets/preview/qoder-wallet.webp) | [<img src="site/assets/preview/session-status.webp" width="260" alt="Android 会话界面中黑色的运行中文字旁有绿色运行标志">](site/assets/preview/session-status.webp) |
| Qoder 记录可识别的 Qwen Flash 时，卡片显示模型名和对应角色。 | 电脑确认正在运行时，黑色「运行中」旁显示绿色标志。[首次加载实拍](site/assets/preview/session-loading.webp) |

截图拍摄于 Android 模拟器。设备、项目和会话均使用合成演示数据。Qwen 立绘由 ZipZipPipe 创作，按作者说明作非商业展示。[原作](https://www.pixiv.net/artworks/148186519) · [截图及素材出处](site/assets/sources.txt)

预览版支持 **Qoder、WorkBuddy、Google Antigravity** 的只读会话和可识别的活动状态。图片附件和完成通知暂不支持。

萌主题的卡包角色默认在一次动作结束后等待 **3 秒** 再播放。也可在「设置 → 外观」关闭自动播放、只保留点按。公开版与预览版均可在顶栏切换萌主题和极简，并在「角色图鉴」查看立绘、作者和原作。[角色素材与授权](mobile/assets/models/README.md)

## 文档与许可

- [配置与使用](docs/USAGE.md) · [Windows 快速入门](server/QUICKSTART-Windows.md) · [源码构建](docs/BUILD.md) · [数据与隐私](docs/PRIVACY.md)
- [Android](mobile/) · [Windows 管理端](desktop/) · [Node 服务](server/) · [Iroh 组件](transport/iroh/)
- CloverTap 的原创源码、文档与原创资源采用 [MIT 许可证](LICENSE)。上游依赖和随附素材见[第三方许可与素材](THIRD_PARTY_NOTICES.md)。
