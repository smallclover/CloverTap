# 配置与使用

## 配置 Windows 来源

在「本机工具」打开添加或编辑工具，确认检测出的本机来源，再选择要共享的项目。Codex 使用 `CODEX_HOME`（常见默认位置为 `%USERPROFILE%\.codex`）。DeepSeek Harness 使用 `DSH_HOME` 或 `%USERPROFILE%\.dsh`，可按 Harness 工作区或目录选择。可在管理端预览后保存。

OpenCode 提供本机 HTTP 服务时，使用回环地址 `http://127.0.0.1:4096`。可用 `opencode serve --hostname 127.0.0.1 --port 4096` 启动。配置了认证时，让 Windows 服务读取对应的 `CLOVERTAP_OPENCODE_PASSWORD` 与可选的 `CLOVERTAP_OPENCODE_USERNAME` 环境变量。密码通过本机环境提供。[OpenCode CLI](https://opencode.ai/docs/cli/) · [OpenCode API](https://opencode.ai/docs/api/)

## 配对和连接

配对码五分钟内有效且限用一次。在电脑选择权限后用安卓扫码，把二维码当作临时凭据处理。新增配对会为该手机单独发放授权。

- **局域网**。让安卓与电脑接入同一路由器。在图形管理端选择本机局域网地址，或运行 `.\start-windows.ps1 -LanAddress $lanAddress`，其中 `$lanAddress` 是本机网卡的当前局域网 IPv4。终端输入 `pair`。默认需要在受信任的本地网络放行 TCP 47831。
- **USB**。授权 USB 调试后运行 `adb reverse tcp:47831 tcp:47831`，在 Windows 服务终端输入 `usb`，再扫描配对码。回环地址经 USB 转发。
- **Iroh**。Windows 先完成原生组件构建，再从管理端启用远程连接，或使用 `.\start-windows.ps1 -Iroh -PairWindow`。新手机可以从蜂窝网络扫码。已有手机可在局域网成功连接一次获取远程入口，也可以重新配对。使用手机流量时在设备操作菜单打开「测试远程」，可验证自动选路和仅走中继。图形设置支持 HTTPS 自建中继，手机会通过配对或后续同步获得配置。[Iroh 中继文档](https://docs.iroh.computer/add-a-relay)

## 远程权限与撤销

「只读」允许读取共享会话和支持的附件。「可追问（纯文字）」额外允许在共享的空闲 Codex 会话发文字。OpenCode 与 Harness 会话保持只读。Windows 服务启动后，在「已配对手机」打开单台手机的管理菜单，可修改权限或选择「解除配对…」。同一页面的「撤销全部手机授权」会同时让待用配对码失效。命令行服务也可输入 `revoke` 撤销全部授权。手机在设备菜单经局域网或 USB 选择「解除绑定」时，电脑先撤销该设备授权，再清理手机本机配对和缓存。远程或离线时菜单提供「仅从此手机移除」，清理仅在手机上生效。撤销授权及缓存清理的区别见 [数据与隐私](PRIVACY.md)。
