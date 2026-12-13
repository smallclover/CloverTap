# 从源码构建

本分支包含 **Android 0.4.63（74）**、**Windows 管理端 0.4.40（51）** 和配套 Node 服务源码。GitHub Releases 当前提供 **Android 0.4.56（67）** APK。[当前公开下载](https://github.com/smallclover/CloverTap/releases/latest)

要体验设备状态更新、收藏卡册及配套服务，请在同一份检出中使用 `develop` 分支。卡册素材已随源码提供。[界面截图与验收](mobile-refactor.md#复现-0463-界面截图)

以下 PowerShell 命令均从仓库根目录运行，代码块中的 `Push-Location` 会临时切换目录。建议使用只包含 ASCII 字符的检出路径。Windows 下将检出目录和 Flutter 的 `PUB_CACHE` 放在同一盘符，可避免 Kotlin 增量编译时出现 `different roots` 错误。首次依赖解析需要访问 npm、pub.dev、crates.io、Gradle 和 Android Maven 仓库，后续可利用各自的本机缓存。

## Node 服务

安装 Node.js 24+、Git for Windows 和 OpenSSL 3。若 `openssl` 不在 PATH，把已安装的 OpenSSL 可执行文件完整路径赋给 `$env:CLOVERTAP_OPENSSL`。Windows 服务也会尝试检测 Git for Windows 自带的 OpenSSL。

```powershell
npm.cmd ci --prefix server
npm.cmd test --prefix server
.\start-windows.ps1 -ChooseProjects
```

测试使用合成记录、回环服务与临时状态目录。可选的原生 OpenCode 程序回归通过 `CLOVERTAP_TEST_OPENCODE_EXE` 指定可执行文件，仍使用合成转录。服务参数见 [Node 服务说明](../server/README.md)。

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
rustup target add aarch64-linux-android
$ndk = Join-Path $env:ANDROID_HOME 'ndk/27.0.12077973'
.\transport\iroh\build-android.ps1 -Ndk $ndk -Abi arm64-v8a
```

脚本以 API 24 为 JNI 目标，把 JNI 库放入 `mobile/android/app/src/main/jniLibs/arm64-v8a/`。从仓库根目录运行以下命令验证源码并构建 ARM64 release APK：

```powershell
Push-Location mobile
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --target-platform=android-arm64
Pop-Location
```

Flutter 测试使用 OpenSSL 3 临时生成 TLS 证书，可通过 `CLOVERTAP_OPENSSL` 指定。如需测试真实中继重连，请先把 `CLOVERTAP_TEST_IROH_DLL` 和 `CLOVERTAP_TEST_IROH_EXE` 分别设为 Windows 构建出的 `clover_iroh.dll` 和 `clover-iroh.exe` 的绝对路径，再运行 `flutter test --no-pub test/monitor_transport_test.dart`。

release APK 输出到 `mobile/build/app/outputs/flutter-apk/`。默认仅含 `arm64-v8a`。需生成可安装的 release APK 时，将 [签名模板](../mobile/android/key.properties.example) 复制为本地的 `mobile/android/key.properties`，填入自己的签名参数后重新构建。未填写签名文件时生成未签名的 APK。覆盖升级要求签名与已安装版本一致。

如需 Intel/AMD 模拟器测试，单独构建 x86_64 APK。下面的调试包使用本机的调试签名。

```powershell
rustup target add x86_64-linux-android
$ndk = Join-Path $env:ANDROID_HOME 'ndk/27.0.12077973'
.\transport\iroh\build-android.ps1 -Ndk $ndk -Abi x86_64
Push-Location mobile
flutter build apk --debug --target-platform=android-x64
Pop-Location
```

在 `adb devices -l` 中确认测试设备后，使用 `adb -s <序列号> install -r <APK路径>` 安装对应架构的测试包。

分发 APK 时随附 Rust 依赖的许可归档，并遵守随包美术的署名、非商业、相同方式共享等适用的上游条款。[素材与许可](../THIRD_PARTY_NOTICES.md)

安装 Python 3.11+，完成原生构建后从仓库根目录运行以下命令。

```powershell
cargo fetch --locked --manifest-path transport/iroh/Cargo.toml
python server/package_windows.py --rust-notices-only dist/CloverTap-Rust-notices.zip
```

运行共享组件测试可进入 `shared/clovertap_about` 执行 `flutter pub get --enforce-lockfile` 和 `flutter test`。[Iroh 接口和测试](../transport/iroh/README.md)
