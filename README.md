# 三叶窗（CloverTap）

三叶窗让你在安卓上查看 Windows 电脑主动共享的 Codex、OpenCode 和 DeepSeek Harness 会话。Windows 管理端用于配置本机来源、圈定共享范围和逐台管理手机。安卓支持查看已共享的会话、部分附件和任务状态，也可以关注会话并在符合系统后台条件时收到完成通知。

- **Codex** 从本地会话记录读取。电脑可额外授权指定手机，在共享且空闲的 Codex 会话中纯文字追问。纯文字模式禁用命令和工具。直接写入可用时，问答进入 Codex 历史。会话仍被桌面持有写入锁时，三叶窗可另存问答，并标记「仅三叶窗」。
- **OpenCode** 从本机回环 HTTP 接口读取已共享项目。**DeepSeek Harness** 从本地记录读取所选工作区或目录。两者均提供只读会话访问。
- **连接** 支持同一局域网、USB 的 ADB 反向转发，以及 Iroh 跨网络直连或中继。电脑需要运行服务。安卓可离线打开已缓存的正文和缩略图。

## 从源码开始

1. 按 [构建指南](docs/BUILD.md) 安装工具链，从源码构建 Windows 管理端或运行 Node 服务，再构建安卓应用。
2. 在 Windows 管理端添加本机工具，只选要共享的项目或工作区。使用命令行时可通过 `-ProjectRoot` 指定目录。
3. 在电脑生成配对码，在安卓「我的设备 → 配对电脑」扫码。默认只读。需要 Codex 追问时，在电脑为对应手机选择「可追问（纯文字）」。
4. 在手机选择电脑和工具，打开会话。网络设置、连接测试与撤销方法见 [使用指南](docs/USAGE.md)。

## 仓库目录

| 目录 | 内容 |
| --- | --- |
| `server/` | Node.js 24 服务、会话读取、配对与授权 |
| `desktop/` | Windows Flutter 管理端、C# 服务桥及回归测试 |
| `mobile/` | Android Flutter 界面、Kotlin 平台集成 |
| `transport/iroh/` | Rust Iroh Windows 进程与 Android JNI |
| `shared/clovertap_about/` | 共享设置组件、关于页及第三方许可资料 |

查看 [数据与隐私](docs/PRIVACY.md) 了解状态目录、配对数据和手机缓存。CloverTap 原创代码、文档和随附原创图示采用 [MIT 许可证](LICENSE)，版权归 2026 CloverTap contributors。依赖和发行工具按各自条款使用，详见 [第三方许可与素材](THIRD_PARTY_NOTICES.md)。
