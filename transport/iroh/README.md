# Iroh 原生传输

Windows 进程与 Android JNI 使用 Iroh 1.6.0。应用 ALPN 为 `clovertap/monitor/1`，一条 QUIC 双向流承载一条已有的 HTTPS 连接。Windows 进程只转发到指定的本机回环端口。应用继续核验证书指纹、配对凭据、权限和撤销状态。

默认使用 Iroh 公共中继与发现配置。启用自建中继后三叶窗只配置指定的 HTTPS 中继。各环境的 Windows 编译、Android 两种 ABI 编译及复制步骤见 [构建指南](../../docs/BUILD.md)。

Windows 服务启动 `clover-iroh.exe serve --state-dir DIR --port PORT`。`DIR` 位于本机状态目录下，其 `iroh.secret` 应由运行服务的 Windows 账户私有保存。进程用 JSON 行报告 `type: "ready"`、`endpointId` 和已知的 `relayUrl`。后续会更新中继地址。就绪表示本机端点已创建，远程可达性通过客户端连接确认。

Android 在打开转发前由 `MainActivity.initIrohNetwork(applicationContext)` 提供应用上下文和 Java VM。C ABI 可用于 Flutter FFI：

- `clover_iroh_open(endpoint_id, relay_url, flags)` 在后台 isolate 建立转发，成功返回临时的本机 TCP 端口。标志位 0 强制通过中继，位 1 选择配置的自建中继。
- `clover_iroh_path(port)` 返回路径状态，0 未确定，1 直连，2 中继，3 已关闭。
- `clover_iroh_close(port)` 释放本机监听和远程连接。

使用 `cargo test --release --locked --lib` 运行 Rust 库测试。Windows 编译同时生成 `clover_iroh.dll`。可将 `CLOVERTAP_TEST_IROH_DLL` 与 `CLOVERTAP_TEST_IROH_EXE` 指向源码编译得到的 DLL 和 EXE，启用 Android Flutter 测试套件中的 Windows 原生传输集成用例。
