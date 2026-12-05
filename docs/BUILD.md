# 从源码构建

以下 PowerShell 命令均从仓库根目录运行，代码块中的 `Push-Location` 会临时切换目录。建议使用只包含 ASCII 字符的检出路径。首次依赖解析需要访问 npm、pub.dev、crates.io、Gradle 和 Android Maven 仓库，后续可利用各自的本机缓存。

## Node 服务

安装 Node.js 24+、Git for Windows 和 OpenSSL 3。若 `openssl` 不在 PATH，把已安装的 OpenSSL 可执行文件完整路径赋给 `$env:CLOVERTAP_OPENSSL`。Windows 服务也会尝试检测 Git for Windows 自带的 OpenSSL。

```powershell
npm.cmd ci --prefix server
npm.cmd test --prefix server
.\start-windows.ps1 -ChooseProjects
```

测试使用合成记录、回环服务与临时状态目录。可选的真实 OpenCode 程序回归通过 `CLOVERTAP_TEST_OPENCODE_EXE` 指定可执行文件，仍使用合成转录。服务参数见 [Node 服务说明](../server/README.md)。

## Windows x64 管理端

安装 Flutter 3.35.7，以及 Visual Studio 带有「使用 C++ 的桌面开发」工作负载、MSVC、CMake 和 Windows SDK。Windows 还需能运行 .NET Framework 的 C# 编译器。让 `flutter` 和 `node` 可在 PATH 找到，先运行 `flutter doctor -v` 检查 Windows 工具链。

```powershell
npm.cmd ci --prefix server
Push-Location desktop/flutter
flutter pub get --enforce-lockfile
flutter test
Pop-Location
.\desktop\build.ps1
Start-Process .\dist\CloverTap-Desktop\CloverTap.exe
```

源码运行时请在仓库的 `dist\CloverTap-Desktop` 下启动，管理端从上级目录定位服务源码。首次检查时可通过 `-StateDirectory` 为命令行服务选择单独的状态目录。需要 Windows 远程 Iroh 时执行：

```powershell
cargo build --manifest-path transport/iroh/Cargo.toml --release --locked
New-Item -ItemType Directory -Force dist | Out-Null
Copy-Item transport/iroh/target/release/clover-iroh.exe dist/
```

如需生成独立的 Windows x64 ZIP，先完成上述两项编译，再在装有 Python 3.11+、官方 Node.js Windows x64 可执行文件、Git for Windows、可再分发的 MSVC CRT、以及 Rust 依赖缓存的电脑上执行 `.\server\package-windows.ps1`。使用 `Get-Help .\server\package-windows.ps1 -Full` 查看工具路径参数。打包脚本核验 Node 发行校验值并附依赖声明。只分发自己有权再分发的运行时组件。

## Android 和 Rust JNI

安装 Flutter 3.35.7、JDK 17、Android SDK 命令行工具和 platform-tools。Gradle Wrapper 使用 8.11.1。建议安装 API 34、35、36、Android NDK 27.0.12077973 与 CMake 3.22.1。请在 Android Studio 的 SDK Manager 安装并设置 `ANDROID_HOME`，也可将 `sdkmanager` 加入 PATH 后执行：

```powershell
sdkmanager --licenses
sdkmanager 'platform-tools' 'platforms;android-34' 'platforms;android-35' 'platforms;android-36' 'ndk;27.0.12077973' 'cmake;3.22.1'
flutter doctor -v
rustup target add aarch64-linux-android x86_64-linux-android
$ndk = Join-Path $env:ANDROID_HOME 'ndk/27.0.12077973'
.\transport\iroh\build-android.ps1 -Ndk $ndk -Abi arm64-v8a
.\transport\iroh\build-android.ps1 -Ndk $ndk -Abi x86_64
```

脚本以 API 24 为 JNI 目标，分别把两份库放入 `mobile/android/app/src/main/jniLibs/` 对应 ABI 目录。然后构建或测试安卓：

```powershell
Push-Location mobile
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter build apk --debug --target-platform=android-arm64,android-x64
Pop-Location
```

Flutter 测试中的 TLS 夹具需要 OpenSSL 3，可通过 `CLOVERTAP_OPENSSL` 指定。调试 APK 位于 `mobile/build/app/outputs/flutter-apk/app-debug.apk`，可用 `adb install` 安装到授权测试设备。分发时配置自己的 Android release 签名后使用 `flutter build apk --release --target-platform=android-arm64,android-x64`。已有安装若签名不同，Android 会拒绝覆盖。

分发 APK 时随附 Rust 依赖的许可归档。安装 Python 3.11+，完成原生构建后从仓库根目录运行以下命令。

```powershell
cargo fetch --locked --manifest-path transport/iroh/Cargo.toml
python server/package_windows.py --rust-notices-only dist/CloverTap-Rust-notices.zip
```

运行共享组件测试可进入 `shared/clovertap_about` 执行 `flutter pub get --enforce-lockfile` 和 `flutter test`。[Iroh 接口和测试](../transport/iroh/README.md)
