<img src="site/assets/xiaoye.png" alt="三叶窗原创角色小叶报信" width="88" align="right">

# 三叶窗（CloverTap）

在安卓手机上查看 Windows 电脑共享的 AI 编程会话。离开电脑也能读回复、看任务进度和关注完成通知。需要继续 Codex 会话时，可以在电脑授权后从手机发送消息。

[当前公开下载](https://github.com/smallclover/CloverTap/releases/latest) · [三步上手](#三步上手) · [项目展示](https://smallclover.github.io/CloverTap/)

[简体中文](docs/USAGE.md) · [English](docs/QUICKSTART.en.md) · [日本語](docs/QUICKSTART.ja.md)

本分支（`develop`）包含 **Android 0.4.63（74）**、**Windows 管理端 0.4.40（51）** 和配套 Node 服务源码。Android release APK 默认仅包含 ARM64，x86_64 供按需单独构建测试包。GitHub Releases 当前提供 **Android 0.4.56（67）** APK。[源码构建指南](docs/BUILD.md)

## 三步上手

1. **电脑选择共享范围。** 打开 Windows 三叶窗，在「本机工具 → 添加工具」选择已安装的工具，再选择要共享的项目或工作区。在「概览」确认服务已运行。
2. **手机扫码配对。** 在电脑打开「配对手机」。在 Android 的「我的设备」点「配对」，选「扫二维码」并轻触取景框打开相机。每张码五分钟内可绑定一台手机。
3. **打开一条会话。** 在手机点电脑名称，在工具卡上点「查看会话」，再打开一条会话。电脑保持开机联网时，手机优先走局域网，离开后尝试 Iroh。设备页会显示实际连接方式和权限。

电脑端支持 **Codex、OpenCode、DeepSeek Harness** 的会话浏览、活动关注与完成通知，也可读取 **Qoder、WorkBuddy、Google Antigravity** 的本地会话。仅 Codex 支持在获得读写权限后继续已共享的会话。新配对默认局域网读写、远程只读，Iroh 直连与中继均使用远程权限。[共享与权限](docs/USAGE.md)

## Android 0.4.63 源码功能

以下示例使用合成设备和会话，由 Android 0.4.63（74）的 Flutter 组件渲染。卡册展示的是特别款静态预览。

| 我的设备 | 角色图鉴 | 收藏卡册 |
| :---: | :---: | :---: |
| [<img src="site/assets/preview/devices-0463.webp" width="220" alt="我的设备，在线和离线电脑及右上角更多菜单">](site/assets/preview/devices-0463.webp) | [<img src="site/assets/preview/gallery-0463.webp" width="220" alt="千问近景和角色档案入口">](site/assets/preview/gallery-0463.webp) | [<img src="site/assets/preview/album-0463.webp" width="220" alt="Claude 的秋日太阳女神特别款及换款入口">](site/assets/preview/album-0463.webp) |
| 手机回到前台先确认连接。离线电脑显示上次在线时间，仍可从卡片菜单管理配对。 | 在萌主题的「我的设备 → 更多」打开图鉴。选角色、切镜头，点「呼叫」看回应。 | 在同一个菜单打开卡册，浏览 17 位角色的 20 张卡面。拖动看流光，点缩略图换款。 |

立绘和头像由 [ZipZipPipe](https://www.pixiv.net/artworks/148186519) 创作，按作者说明作署名和非商业展示。特别款来自 [holo-card-3d contributors](https://github.com/deepslit/holo-card-3d/tree/694a939665cdba1028ce25bfc714532592a6ff59/docs/pack-opener)（[MIT](site/assets/holo-card-3d-LICENSE.txt)）。[截图与素材出处](site/assets/sources.txt)

[设备状态与卡册使用说明](docs/USAGE.md#查看设备状态) · [构建与测试](docs/BUILD.md)

- 从右上角展开或叠起卡包。叠起时点最前一张卡的「查看会话」就能进入列表。
- 会话列表的项目和模型筛选可与搜索组合。底部面板显示匹配数，取消时保留当前位置。
- 追问回执随原消息显示。会话记录里可以看到受支持的 Codex 卡片、异步追问结果和预览引用。
- 完成通知按会话合并，显示新增轮数。点开后定位到最新完成轮次的最终回复开头。

## Android 0.4.56 界面

以下截图由 Android 0.4.56 的 Flutter 正式组件渲染，使用合成的设备、会话与状态。

| 工具卡包 | 会话历史 | 角色图鉴 |
| :---: | :---: | :---: |
| [<img src="site/assets/preview/wallet-0456.webp" width="220" alt="深色工具卡包叠放，最前方的 Codex 卡显示 GPT-5.2 和 GPT 立绘">](site/assets/preview/wallet-0456.webp) | [<img src="site/assets/preview/history-0456.webp" width="220" alt="示例会话第 21 轮，顶部有目录入口，底栏可追问或返回最新">](site/assets/preview/history-0456.webp) | [<img src="site/assets/preview/gallery-0456.webp" width="220" alt="星夜舞台上的 GPT 角色在呼叫后闭眼回应">](site/assets/preview/gallery-0456.webp) |
| 展开时，视口里的卡片轮流播放。叠放时，最前方的卡片播放。 | 在目录搜索轮次、话题或消息。打开指定轮次后，点「返回最新」继续读新回复。 | 点「呼叫」查看角色回应。17 个图鉴条目都有动态反馈。 |

萌主题的卡包默认每隔 3 秒触发一次角色动作。在「设置 → 外观 → 卡包动效」可调整自动播放间隔，也可单独开关点按播放。[配置与使用](docs/USAGE.md#android-0456-的界面)

截图中的 GPT 立绘和角色头像由 ZipZipPipe 创作，按作者说明作署名及非商业展示。[原作](https://www.pixiv.net/artworks/148186519) · [截图及素材出处](site/assets/sources.txt)

## 开发预览

历史预览展示了 Windows 0.4.37（48）开发版对 **Qoder、WorkBuddy、Google Antigravity** 的只读接入。当前 Windows 服务也可读取本机会话及能够从记录确认的活动状态，图片附件和完成通知暂不支持。Android 0.4.40（51）的模拟器样例展示了 [Qoder 卡包](site/assets/preview/qoder-wallet.webp)、[会话状态](site/assets/preview/session-status.webp)和[首次加载](site/assets/preview/session-loading.webp)。千问立绘由 ZipZipPipe 创作，按作者说明作非商业展示。[原作](https://www.pixiv.net/artworks/148186519) · [截图及素材出处](site/assets/sources.txt)

## 文档与许可

- [配置与使用](docs/USAGE.md) · [Windows 快速入门](server/QUICKSTART-Windows.md) · [源码构建](docs/BUILD.md) · [数据与隐私](docs/PRIVACY.md)
- [Android 源码](mobile/) · [Android 结构与测试](docs/mobile-refactor.md) · [Windows 管理端](desktop/) · [Node 服务](server/) · [Iroh 组件](transport/iroh/)
- CloverTap 的原创源码、文档与原创资源采用 [MIT 许可证](LICENSE)。上游依赖和随附素材见[第三方许可与素材](THIRD_PARTY_NOTICES.md)。
