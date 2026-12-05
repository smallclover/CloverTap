# 三叶窗 Windows 发行包

将 ZIP 完整解压到固定目录，双击 `CloverTap.exe`。打开「本机工具」，选择要共享的来源和项目或工作区，再启动服务。安卓在「我的设备 → 配对电脑」扫描电脑显示的二维码。默认只读，电脑可以额外授权纯文字追问。

同一局域网可选本机 IPv4。使用 USB 时需授权调试并执行 `adb reverse tcp:47831 tcp:47831`。跨网络时可启用 Iroh 并从电脑签发远程配对码。电脑上可逐台撤销，也可撤销全部手机授权。已缓存的内容在安卓设置里清理。

电脑身份及配对默认保存在 `%LOCALAPPDATA%\AgentMonitor`。升级前退出原程序，再打开新包。将同一状态目录用于升级即可沿用授权。

本项目的 MIT 许可随包放在根目录 `LICENSE`。Flutter、Iroh、Node.js、OpenSSL、npm 及 Rust 依赖的发行资料随 `notices/`、组件文件或 Flutter 内置许可页提供。
