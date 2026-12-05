# Windows Node.js 服务

使用 Node.js 24+，运行 `npm.cmd ci --prefix server` 安装依赖。Windows 服务默认使用 TCP 47831 和 `%LOCALAPPDATA%\AgentMonitor`。从仓库根目录运行 `.\start-windows.ps1 -ChooseProjects`，或通过 `-ProjectRoot` 传入已经存在的本机目录。可用 `-StateDirectory` 指定独立本机状态目录，`-CodexHome` 指定 Codex 数据来源。

本机终端命令包括 `pair`（局域网）、`usb`（ADB 反向转发）、`pair-window`（远程配对窗口）、`revoke`（撤销全部手机和待用配对码）和 `quit`（停止）。`pair` 与 `usb` 可增加 `write` 参数授予纯文字追问权限。启用 Iroh 需要源码编译生成的 `dist/clover-iroh.exe`，启动参数为 `-Iroh`。配置局域网时向 `-LanAddress` 传入本机网卡地址。

有本机 OpenCode API 时可通过 `-OpenCodeUrl 'http://127.0.0.1:4096'` 启用。若状态目录存在 `tools.json`，工具配置以它为准，建议通过 Windows 管理端保存。OpenCode 认证通过 `CLOVERTAP_OPENCODE_USERNAME` 和 `CLOVERTAP_OPENCODE_PASSWORD` 提供。状态文件随本机授权管理。

启动时缺少本机 TLS 证书会调用 OpenSSL。若自动探测失败，将 `CLOVERTAP_OPENSSL` 指向已安装的可执行文件。测试命令是 `npm.cmd test --prefix server`，涵盖授权、项目隔离、附件、增量读取及追问等。详见 [构建](../docs/BUILD.md)、[使用](../docs/USAGE.md) 和 [数据与隐私](../docs/PRIVACY.md)。
