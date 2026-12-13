# 三叶窗 Windows 服务

需要 Node.js 24 或更新版本。首次安装依赖时，从项目根目录执行 `npm.cmd ci --prefix server`。

## 启动和升级

仅接入 Codex 时，从项目根目录在 PowerShell 运行：

```powershell
.\start-windows.ps1
```

升级时沿用原来启动命令的端口和状态目录。局域网地址自动发现，命令行可用 `-LanAddress` 指定诊断地址。默认端口是 `47831`，默认状态目录是 `%LOCALAPPDATA%\AgentMonitor`。同一个状态目录会复用设备证书和项目选择。当前源码沿用 0.4.27 起使用的签名绑定、凭据、两路权限和旧回执。发现未知绑定文件格式时会保留文件并停止启动。首次启动可用 `-ChooseProjects` 从 Codex 已发现的项目中选择，或用 `-ProjectRoot` 明确指定共享目录。显式指定会保存这份共享列表。只在 OpenCode 中使用的项目可用 `-ProjectRoot` 添加。

发行包的启动脚本优先使用 `runtime/node.exe`，并通过 `AGENT_MONITOR_OPENSSL` 和 `OPENSSL_CONF` 指向 `runtime/openssl` 内的程序与配置。源码目录可使用系统 Node.js，并用 `AGENT_MONITOR_OPENSSL` 或 `CLOVERTAP_OPENSSL` 指定证书生成程序。已有证书直接从状态目录读取。

## 工具与本机会话

支持 Codex、OpenCode、DeepSeek Harness、Qoder、WorkBuddy 和 Google Antigravity。选择全部项目后，新项目也会被发现。选择部分项目时，共享范围按工具保存。Qoder、WorkBuddy 和 Antigravity 从本地记录提供只读会话和可确认的活动状态。

Codex 会话服务保留提问及回执，投影公开的异步追问回复、桌面扩展卡片与预览引用。仅能在桌面打开的预览会在会话中显示提示。完成通知查询沿用配对及项目授权范围。

## 接入 OpenCode

已有可用 API 时，直接使用其本机回环地址。需要单独启动时，可在 OpenCode 的 PowerShell 窗口使用：

```powershell
$env:OPENCODE_SERVER_PASSWORD = Read-Host 'OpenCode 密码' -MaskInput
opencode serve --hostname 127.0.0.1 --port 4096
```

然后在三叶窗的 PowerShell 窗口输入同一个密码：

```powershell
$env:CLOVERTAP_OPENCODE_PASSWORD = Read-Host 'OpenCode 密码' -MaskInput
.\start-windows.ps1 -OpenCodeUrl 'http://127.0.0.1:4096'
```

`-MaskInput` 适用于 PowerShell 7。OpenCode 的 Basic Auth 默认用户名是 `opencode`，如使用自定义用户名，在三叶窗窗口设置 `CLOVERTAP_OPENCODE_USERNAME`。密码只由三叶窗 Windows 服务用于访问本机 OpenCode。三叶窗接受 `127.0.0.1` 和 `[::1]` 回环 HTTP 地址。手机继续连接三叶窗的局域网或 Iroh 入口。可用 `-LanAddress` 指定该 Windows 网卡地址。 [OpenCode CLI](https://opencode.ai/docs/cli) · [OpenCode HTTP API](https://opencode.ai/docs/api)

三叶窗读取 OpenCode v2 的会话元数据、活跃状态及消息。会话目录必须解析到已共享项目中的实际路径，子目录按最具体的共享根归属。详情、目录和图片都要求手机配对凭据，并检查会话当前归属。三叶窗展示顶层 OpenCode 会话的用户消息和助手公开文本，图片从转录中已经内嵌的受支持格式读取。OpenCode 的进程状态取自其 API，三叶窗通过 GET 读取。 [OpenCode 会话 API](https://opencode.ai/docs/api#session)

## 安卓集成

- `GET /v2/sessions` 继续返回 `sessions` 和 `device`。会话详情、目录和图片路径沿用 `/v2/sessions/{toolId}/{projectId}/{sessionId}`，OpenCode 的 `toolId` 是 `opencode`。通知打开指定会话及轮次时仍按设备、工具、项目和会话标识定位。
- 服务生成的占位标题可附带 `titleKind: "untitled"` 或 `"new"`，客户端按界面语言显示。原始 `title` 始终保留。
- 会话和可确定的轮次可有 `modelId` 和 `modelFamily`。Codex 从日志中的轮次 ID 和 `turn_context.model` 取值。OpenCode 轮次使用该轮实际记录的助手模型，概要优先采用最近的助手模型，再采用该会话明确报告的模型设置。轮次缺少记录时省略这两个字段，未收录的模型只有原始 `modelId`。工具可以没有 `defaultModelFamily`。
- `GET /v2/device` 和 `GET /v2/sessions` 的 `device.tools` 始终列出已启用的来源。`device.sourceStatus` 按工具 ID 返回 `indexing`、`ready`、`empty` 或 `unavailable`。来源正在建立索引、暂时离线或没有共享会话时，设备仍可返回工具列表与其它来源的会话。工具状态和单个会话的工作状态各自更新。
- `/v1/sessions` 和 `/v1/sessions/{sessionId}` 继续读取 Codex。这些读取路由同样校验当前通道的签名绑定凭据。

### 设备在线状态

已配对手机通过当前通道请求 `GET /v2/device`，响应包含 `device` 和本次服务启动生成的 `presenceId`。手机在前台用 `GET /v2/device?watch=<presenceId>` 等待下一次响应，通常约 6 秒后返回。标识不匹配时立即返回新标识与设备信息。等待结束时服务重新检查凭据、通道权限和线路可用性。

服务正常退出时会尽量在关闭局域网和 Iroh 前向等待中的手机返回 `{ "presenceId": "…", "stopped": true }`。进程被强制结束或网络中断时，手机按连接检查结果更新。旧服务未提供标识时，手机定期检查设备。若设备接口返回 404，手机会尝试读取会话列表。[服务端测试](test/iroh.test.ts) · [Android 连接测试](../mobile/test/monitor_transport_test.dart)

### 工具注册与受控应用

电脑端可在与 `projects.json` 相同的状态目录保存 `tools.json`，并以同一状态目录受控重启 Windows 服务。

```json
{"version":1,"tools":[{"id":"codex","enabled":true},{"id":"opencode","enabled":true,"url":"http://127.0.0.1:4096"},{"id":"deepseek-harness","enabled":true,"projectIds":[]}]}
```

文件存在时，启用状态和来源以文件为准。目录型工具可保存自定义 `home`。省略 `projectIds` 时沿用全局已共享项目，显式空数组表示此工具尚未共享任何项目。缺少配置文件的部署继续默认启用 Codex，并支持原 `-OpenCodeUrl` / `--opencode-url`。局域网、Iroh、本机阅读与旧版 Codex 路由都按工具及项目授权。电脑端使用独立的本机预览命令读取候选项目，保存后才对已配对的手机生效。

### 单会话活动

已配对设备通过 `GET /v2/sessions/{toolId}/{projectId}/{sessionId}/activity` 读取最多最近 50 轮。返回 `{ "turns": [{ "id": "…", "order": 0, "status": "completed", "updatedAt": "…" }] }`，按 `order` 从旧到新排列，使用与详情相同的轮次 ID 和全会话顺序。按设备、工具、项目、会话和轮次 ID 去重即可跨轮询识别同一轮。请求经局域网和 Iroh 都受相同鉴权与共享限制。凭据无效时返回 `401 unauthorized`，绑定在该通道被撤权时返回 `403 access_revoked`，路径超出共享范围或工具已禁用时返回 `404`，已启用来源暂时不可读时返回 `503`。

Codex 以任务结束事件为准，OpenCode 以带明确结果的 `idle` 消息为准。旧手机可继续使用详情，支持该接口的手机连接旧服务时可回退到详情中的 `turns`。 [OpenCode 会话消息 API](https://opencode.ai/docs/api#session)

### PC 私有读取

用 `--private-stdio` 启动 Node（启动脚本参数为 `-PrivateStdio`），并在父进程持有的匿名 stdin/stdout 管道发送 `desktop-read {"id":"request-id","path":"/v2/sessions"}`。服务回复一行 `{"type":"desktop-read","id":"request-id","status":200,"data":{…}}`。支持 `/v2/device`、`/v2/sessions`、会话详情、`directory` 和 `activity`，详情与目录支持原查询参数。`data` 使用对应 HTTPS 读取的 JSON 结构。此通道无需手机令牌，复用相同的工具与项目范围。父进程须在内存中消费结果并丢弃正文输出日志。

会话详情已有的附件可通过 `/v2/sessions/{toolId}/{projectId}/{sessionId}/images/{attachmentId}` 读取缩略图，查询参数可省略或用 `?size=thumb`。成功时 `data` 为 `{ "mime": "image/webp", "base64": "…" }`。解码后的图片上限为 6 MiB，超过时返回 `413 image_too_large`。原图请求返回 `400 invalid_image_size`。同时最多处理两份尚未写完的缩略图响应，管道繁忙时返回 `503 image_busy`。父进程应仅在内存中解码缩略图。

## Iroh 远程连接

从源码运行时，先准备 `dist/clover-iroh.exe`，再在项目根目录启动服务。如果使用此前已打包的完整 Windows 发行目录，在该目录运行同一脚本。

```powershell
.\start-windows.ps1 -Iroh
.\start-windows.ps1 -Iroh -LanAddress 192.168.1.20
```

命令行未指定地址时自动选择 Windows 已连接的物理网卡，优先有 IPv4 默认网关的接口，其次优先有线连接，最多公布四个 HTTPS 地址。DHCP、网线和 Wi-Fi 变化时服务会更新监听。配置项 `-LanAddress` 可用于指定测试地址。Iroh 的独立身份保存在原状态目录的 `iroh` 子目录。

- 已配对手机可经任一通道从 `GET /v2/device` 和 `GET /v2/sessions` 的 `device` 读取 `lanUrls`、首选 `lanUrl` 和 `iroh`。配对成功返回同样的设备结构。
- `pair` 签发统一邀请。二维码 JSON 包含 `v:2`、`pin`、`code`、有界且有序的 `lanUrls`，以及远程就绪时的 `iroh`。有局域网时附带 `url` 等于首选地址。仅远程时 `lanUrls` 为空且省略 `url`。
- Iroh 有专用的回环 HTTPS 监听器，证书与局域网相同。权限由服务端实际监听入口决定，Iroh 直连与中继均使用远程权限。两条通道共用手机凭据，各自授权。手机重连时优先尝试可达的局域网，局域网不可达时才使用远程。同一台已验证的电脑明确拒绝授权时，手机保留该结果。
- 新绑定的局域网权限为 `readWrite`，远程权限为 `read`。已认证的 `device.accessPolicy` 包含 `deviceId`、`channel` 和 `permission`。客户端可用它核对实际通道和权限，电脑管理员通过「概览 → 已配对手机」逐台调整。
- Windows 管理端将选中的中继保存在本机状态目录的 `desktop-relay.txt`。命令行部署也可将一个自建 Iroh 中继的 HTTPS 域名（可带端口）写入该文件并重启服务。文件为空或不存在时使用官方中继。自建配置随配对码和已认证的设备响应传递；手机在自建模式只使用指定中继。
- 原生子进程通过 `clover-iroh.exe serve --state-dir <state>/iroh --port <动态回环端口>` 启动，ALPN 为 `clovertap/monitor/1`。子进程用一行 JSON 报告 `type: "ready"`、`endpointId` 和可选 `relayUrl`。守护进程通过本机管道监控 Windows 服务，在服务正常退出或被强制结束时关闭原生转发。

### 配对手机

在电脑运行 `.\start-windows.ps1 -Iroh -PairWindow`，或在服务控制台输入 `pair-window`。面板展示同一张二维码，可用地址变化时更新二维码中的连接信息。关闭面板撤销当前邀请。

- 邀请有效期为五分钟，一张码可绑定一台手机。私有控制器向匿名 stdin 管道发送 `pair`，从匿名 stdout 管道取得邀请。控制器应丢弃携带 `code` 的输出日志。无可用连接时返回 `connection_unavailable`。
- `desktop-status` 返回当前监听的 `lanUrls` 和 `remoteState`，供桌面展示状态。
- 显式 `--private-stdio` 模式在控制器的 stdin 管道关闭时退出并释放监听。桌面管理器也使用 Windows Job Object 在异常退出时回收其服务子进程。
- 局域网和 Iroh 都以 `POST /v2/pair` 兑换同一张邀请。JSON 提供 `code`、可选 `deviceName`、`pairPublicKey` 和 `pairSignature`。公钥为 P-256 SPKI DER，ECDSA 签名为 SHA-256 DER，两者采用无填充 base64url。签名原文为 UTF-8 紧凑 JSON 数组 `["clovertap-pair-v2",电脑证书小写无冒号的 SHA-256 指纹,code]`。设备标识是公钥 DER 的 SHA-256，小写十六进制。
- 成功返回 `{token,device}`。同一签名请求在有效期内可从任一入口重试，返回原有的有效凭据及当前实际通道的权限。重新扫码会轮换凭据并保留本机名称和双通道权限。旧版配对和六位授权接口已关闭。
- `manage-phones` 只响应私有控制管道。撤权保留绑定，解绑使相应凭据失效。全解绑同时取消全部邀请。被撤权的绑定在对应通道返回 `403 access_revoked`，已解绑或无效凭据返回 `401 unauthorized`。

### Codex 原生任务与互动

- 读写连接通过 `POST /v2/sessions/codex/{projectId}/{sessionId}/followups` 发送任务，使用 `X-CloverTap-Codex-Task: 1`。请求编号按稳定设备 ID 与原会话去重。普通任务可走原生队列。队列接纳时回执为 `queued`，Codex 接纳并关联原生轮次时为 `accepted`。轮次完成、失败或中止以会话记录为准。只读连接可通过 `checkOnly: true` 查自己的旧回执。
- 互动轮次要求原会话处于空闲且无人持有。服务声明 `codexAutomaticFollowup` 时，新手机使用 `X-CloverTap-Codex-Interaction: auto`。服务在同一次请求内选择互动或原生队列。规划由原生 `thread/resume` 响应确认。旧客户端的 `normal`、`plan` 与普通任务入口继续可用。原生补充输入及审批通过同一会话的 `/interactions` 查询与提交，只对发起互动且目前具备读写权限的绑定开放。Codex 桌面持有会话时由原窗口处理。把远程权限恢复为只读会关闭该通道的发送及互动入口。
- 运行时会用断网的只读命令检查 Windows 沙箱，再按 Codex 实际提供的决定选择是否显示「本次同意」。若 Codex 进程缺少 Windows 包身份，预检失败，手机只提供拒绝。命令只提供取消时，手机上的拒绝会中止原轮次。[手机操作步骤](QUICKSTART-Windows.md#codex-mobile-interaction)

需要自行制作 Windows ZIP 时，先准备原生可执行文件，再运行打包脚本。

```powershell
.\server\package-windows.ps1
```

脚本生成 `dist/CloverTap-Windows-Iroh.zip` 并输出 SHA-256。ZIP 含启动脚本、Windows 服务和已安装的生产依赖。目标电脑需要 Node.js 24 或更新版本，且 Node.js 的架构应与打包时使用的架构一致。身份、配对、日志和共享项目路径由现有本机状态提供。

## 验证

从项目根目录执行 `npm.cmd test --prefix server`。测试使用临时状态目录和动态回环端口。设置 `CLOVERTAP_TEST_OPENCODE_EXE` 为本机 `opencode.exe` 的完整路径后，同一命令还会运行原生 OpenCode 实例测试，使用独立数据目录和合成转录。
