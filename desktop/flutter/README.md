# 三叶窗 Windows 桌面端

从源码构建的程序位于 `dist/CloverTap-Desktop/CloverTap.exe`，步骤见[构建指南](../../docs/BUILD.md)。使用完整发行包时可从发行包根目录双击 CloverTap.exe。关闭或最小化可收至系统托盘，托盘菜单与设置页提供「退出三叶窗」。管理器只停止自己创建的服务进程。

「概览」显示本机服务和已配置工具。从工具卡或「工具 → 查看会话」进入对应列表，可同时按实际模型与项目筛选。会话详情保留轮次、长正文和附件。「设置」提供界面主题、语言、局域网与 Iroh 中继、手机授权、版本与许可。

Flutter 通过继承的私有标准输入向 libexec/CloverTapBridge.exe 提供一次性 256 位随机口令和临时端口。助手连接 127.0.0.1 并通过口令验证后，Flutter 立即关闭监听，后续调用复用这一条本机连接。主进程退出时助手会关闭专属服务。在 Windows 服务层，桌面读取请求与手机使用同一套项目、权限边界和会话数据模型。手机授权、已共享目录和电脑身份沿用原状态目录。OpenCode 可选密码由 Windows DPAPI 按当前用户和回环地址加密保存。

从仓库运行 desktop/build.ps1，可通过 -FlutterRoot 指定 SDK。Windows AOT 构建遇到非 ASCII 项目路径时，脚本使用纯英文临时构建目录，也可以显式传 -BuildRoot。生成的 Flutter 运行目录为 dist/CloverTap-Desktop；完整发行包另附后端、Node、OpenSSL、Iroh 和许可文件。

开发测试请使用独立状态目录与随机端口，例如 CloverTap.exe --state-dir C:\Temp\clover-demo --codex-home C:\Temp\clover-demo\empty --port 49991。desktop/test-bridge.mjs 在临时状态测试桌面与后端，desktop/test-wire.dart 使用实际 Dart 客户端读取合成会话及中文长正文，desktop/test-window.ps1 -ExerciseUi 通过实际 Windows 窗口按钮验证共享工具配置、设置与托盘，Flutter 控件回归位于 test/desktop_test.dart。
