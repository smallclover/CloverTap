# 第三方许可与素材

CloverTap 的原创源码、文档和资源按根目录 [MIT 许可证](LICENSE) 授权。下面的组件各自适用上游条款。

| 组件 | 条款与发行资料 |
| --- | --- |
| Iroh 1.6.0 | MIT 或 Apache-2.0。Iroh 的部分代码源自 Tailscale，适用 BSD 3-Clause，见 [Iroh NOTICE](shared/clovertap_about/assets/licenses/iroh-NOTICE.txt)、[Iroh MIT](shared/clovertap_about/assets/licenses/iroh-LICENSE-MIT.txt) 和 [Iroh Apache-2.0](shared/clovertap_about/assets/licenses/iroh-LICENSE-APACHE.txt)。Rust 锁定版本见 [Cargo.lock](transport/iroh/Cargo.lock)。 |
| Gradle Wrapper 8.11.1 | Apache-2.0。官方脚本和 Wrapper JAR 随源码保留，[许可全文](mobile/android/gradle/wrapper/LICENSE)。JAR 和下载分发的 SHA-256 来自 [Gradle 官方校验清单](https://gradle.org/release-checksums/)。 |
| Flutter、Dart 与插件 | 各组件按上游许可证使用，使用锁文件安装。Flutter 构建生成 `NOTICES.Z`，应用内的「Flutter 组件许可」可离线查看。Windows runner 与 Android 工程包含 Flutter 模板衍生文件。Flutter 的 BSD 3-Clause 声明见[随附文本](shared/clovertap_about/assets/licenses/flutter-LICENSE.txt)。 |
| Node.js | Windows 打包时附对应发行版本的许可及可执行文件校验记录。参见 [Node.js 许可](https://github.com/nodejs/node/blob/main/LICENSE)。 |
| npm 依赖 | [package-lock.json](server/package-lock.json) 固定依赖与摘要。打包脚本收录 npm 依赖目录及其随附声明，包括 `sharp` 及其原生组件。 |
| OpenSSL、MSVC CRT 及其他运行时 | 从官方或授权发行渠道获取。OpenSSL 的许可随 Windows 包归档。MSVC CRT 必须来自可再分发目录并遵守 Visual Studio 的相应条款。 |

软件中的工具和模型名称用于说明来源或兼容性。应用图标、模型示意图及工具图标由 [资源脚本](tools/generate-art.mjs) 创建。脚本使用已锁定的 `sharp` 对几何图形进行栅格化，生成两端共用的模型和工具素材，以及启动器图标。源码中的 PNG、ICO 为脚本输出；常规编译直接使用这些文件。需要重建时运行 `npm.cmd ci --prefix server` 和 `node tools/generate-art.mjs`。
