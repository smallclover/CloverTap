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

## 应用和站点美术

工具和模型名称用于说明来源或兼容性。三叶窗原创的品牌角色小叶报信、代班终端及原创图示按根目录 MIT 许可证授权。

本分支的 Android 0.4.63 源码和 GitHub Releases 的 Android 0.4.56 APK 中随附的第三方模型立绘、工具卡头像、动图及其衍生版本适用各自的上游条款。ZipZipPipe 图集的相关画作要求署名和非商业使用。DeepSeek 二设及相应衍生图适用 CC BY-NC-SA 4.0，MiMo 作者声明采用 CC BY-NC（原声明未指定版本）。混元、OpenCode 和豆包等各有来源与使用说明。豆包角色和商标归豆包 / 字节跳动。Android 在应用版本页与角色图鉴分别保留组件许可及作品资料。0.4.63 角色图鉴和卡包的透明裁切、头像和眨眼帧沿用各原作的署名及使用条件。再分发时须遵守每项素材的署名、用途及再分发条件。[公开源码的素材许可记录](mobile/assets/models/README.md)

## 收藏卡册

[普通款](mobile/assets/card_album/)的角色裁切沿用[各原作的署名和使用条件](mobile/assets/character_art/README.md)。Claude、Gemini 和 DeepSeek 的特别款分层素材、缩略图和 WebGL 渲染器来自 [holo-card-3d 的 pack-opener](https://github.com/deepslit/holo-card-3d/tree/694a939665cdba1028ce25bfc714532592a6ff59/docs/pack-opener)，版本 `694a939`。项目按卡册的角色 ID 重新命名图层，提取卡片配置，在 Android 本地 WebView 中加载。Copyright (c) 2026 holo-card-3d contributors。[随包 MIT 许可](mobile/assets/card_album/LICENSE.txt) · [站点随附许可](site/assets/holo-card-3d-LICENSE.txt)

## 站点截图

公开站点收录 Android 0.4.63 和 0.4.56 正式 Flutter 组件渲染的合成样例，也保留了 0.4.40 等早期开发预览。卡册截图中的特别款「秋日太阳女神」来自上述 holo-card-3d 项目。截图和主题示意所用的 GPT、Claude、千问、Grok、Gemini 立绘或头像由 ZipZipPipe 创作，按作者说明作署名及非商业展示。[站点素材出处与处理记录](site/assets/sources.txt)
