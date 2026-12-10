# 三叶窗角色图鉴素材

个人非商业版本使用以下来源。图鉴内保留各作品的原作入口、作者和使用声明。

| 条目 | 应用内加载方式 | 出处和使用声明 |
| --- | --- | --- |
| DeepSeek | 随包附带原始立绘 `deepseek.jpg` | 上善无形原设，ZipZipPipe 加入 DeepSeek 元素与女仆装。二设采用 CC BY-NC-SA 4.0。 [原设作者](https://space.bilibili.com/4456176) · [立绘](https://www.pixiv.net/artworks/148186519) · [二设许可声明](https://www.bilibili.com/video/BV1tE9XBbErS/) · [许可条款](https://creativecommons.org/licenses/by-nc-sa/4.0/deed.zh-hans) |
| MiMo | 随包附带原始立绘 `mimo.png` | 甶丶声明采用 CC BY-NC，原声明未指定版本。 [作者动态](https://www.bilibili.com/opus/1242097128919007239) · [素材目录](https://raw.githubusercontent.com/shuaizenge/ai-girls/0e4d101171fa1ee6034288748343346131cff62c/catalog.json) |
| GPT、Claude、Grok、Gemini、GLM、Kimi、Qwen、MiniMax、Mistral、Llama、Seed | 随包附带同一幅作者原作的完整画面，具体尺寸见下表。 | ZipZipPipe 在图集允许取用，要求署名、非商业使用。 [作者图集](https://www.pixiv.net/artworks/148186519) · [归档声明](https://raw.githubusercontent.com/shuaizenge/ai-girls/0e4d101171fa1ee6034288748343346131cff62c/NOTICE.md) |
| 混元 | 随包附带《一些更新》第 4 张（p03）。 | ZipZipPipe 公开说明允许分享和再创作。 [作者图集](https://www.pixiv.net/artworks/150718881) · [作者声明](https://www.bilibili.com/video/BV1bARXBYEZz/) |
| 豆包 | 0.4.60 舞台和卡包使用 [黑衣透明参考立绘](../character_art/README.md)。原画浏览保留红围巾白底全身图 `doubao-gallery-white.webp` 与社区全身参考图 `doubao-fullbody.jpg`，基础头像为官方 PNG `doubao.png`。 | 白底全身图由 CloverTap 使用 ImageGen 参照用户提供的红围巾造型图和豆包官方形象生成，仅作形象参考。旧社区全身图由 ai-girls 参照官方头像生成。角色和商标归豆包 / 字节跳动。[官方头像](https://lf-flow-web-cdn.doubao.com/obj/flow-doubao/doubao/web/doubao_avatar.png) · [社区参考图说明](https://github.com/shuaizenge/ai-girls/blob/dcd69f5f4f2dff1a9c0031e82deb49e0fe949c76/characters/doubao/README.md) · [社区逐项使用说明](https://github.com/shuaizenge/ai-girls/blob/dcd69f5f4f2dff1a9c0031e82deb49e0fe949c76/catalog.json) |

图鉴优先读取清单的 `galleryAsset`，否则读取 `asset`。如指定 `galleryAvatarCrop`，图鉴从同一张立绘取方形近景。四个值依次是相对于原图宽高的中心坐标、原图高宽比、相对于原图宽度的方形边长比例。图鉴的默认大图使用原创生成的代班终端插画 `default-robot.webp`，随包尺寸 1024 × 1536。用户可在图鉴中访问图源。更新设计清单时同步本目录的 `model-art.json`。

## 图鉴全身图尺寸

星夜舞台和原画浏览用的是两套展示图。舞台的 GPT、Claude 与千问近景使用确认稿内的透明立绘，尺寸分别为 1860 × 1470、1940 × 1760 和 1880 × 1553。全身使用确认稿的 568 × 1020 透明图。呼叫播放同一张立绘的轻摆和单独的眼部图层。使用来源、作者和许可与下表的原画相同。其余角色的近景复用随包透明肖像，全身图移除与外缘相连的近白纸底。MiMo 沿用带有透明通道的原作。OpenCode 和代班终端也在同一图鉴中。角色档案的「查看大图」打开下表中的随包原画。

应用同时保留旧版部分卡面眨眼所用的 `*-atlas-*.webp`。当前图鉴与工具卡使用 [character_art](../character_art/) 中的立绘、头像和眨眼帧，可直接从源码构建。

| 条目 | 随包尺寸 | 已核实的原件尺寸 |
| --- | --- | --- |
| GPT、Claude | 1536 × 2752 | 3072 × 5504 |
| Grok、Gemini、Qwen、MiniMax、Llama、Seed | 1228 × 2200 | 3072 × 5504 |
| GLM、Kimi、混元 | 1152 × 2048 | 1152 × 2048 |
| DeepSeek | 1152 × 2048，原始 JPEG | 1152 × 2048 |
| Mistral | 941 × 1672，原始 JPEG | 941 × 1672 |
| MiMo | 1024 × 1536，原始 PNG | 1024 × 1536 |
| 豆包 | 白底图鉴 WebP 1024 × 1536、社区参考图 JPEG 720 × 1280、官方头像 PNG 160 × 160 | 白底生成图 1024 × 1536、社区全身 720 × 1280、官方头像 160 × 160 |

Grok、Gemini、Qwen、MiniMax、Llama 和 Seed 从已核验原图等比缩小。GLM、Kimi 和混元以原有像素尺寸重新编码。两组以 JPEG 品质 91 控制体积。Seed 的图鉴版 `seed-gallery.webp` 将灰色外框替换为与图鉴画布一致的白色，在画面外围 48 像素内过渡至原作白底，角色像素与缩图原件一致。清单记录原图和图鉴替换图的哈希及尺寸。

相册和大图的展示画布按 DeepSeek、GLM、Kimi、Mistral、混元和豆包各自的外侧纸色匹配。Grok、Gemini、Qwen、MiniMax 和 Llama 的 JPEG 最外缘有灰色细线，普通展示时遮去两个原图像素宽的边缘，放大页的「只看原图」仍可显示完整原件。缩略图的选中颜色用于编号与边线，图像区域使用原有纸色。

## 工具卡与详情插画

固定归属的工具使用已有模型形象。Codex 对应 ZipZipPipe 的 GPT 白发龙娘，Claude Code 对应 Claude 橙发抱书少女。两张 Pixiv 原图均为 3072 × 5504，和固定归档中的文件逐字节一致。旧随包图为 279 × 500，新随包全身图由原图等比缩至 1536 × 2752。作者在图集要求署名及非商业使用。 [作者图集](https://www.pixiv.net/artworks/148186519)

| 形象 | 经过核对的原始像素与处理 | 随包文件 |
| --- | --- | --- |
| GPT 白发龙娘 | 第 4 张（p03）。小卡从原图 (520, 0) 裁 1860 × 1470，等比缩小，去除与外边缘连接的白底并软化边缘。 | `gpt.jpg` 1536 × 2752。 `gpt-tool-portrait.png` 1120 × 885。 |
| Claude 橙发抱书少女 | 第 3 张（p02）。小卡从原图 (600, 0) 裁 1940 × 1760，按同样方法缩图及处理白底。 | `claude.jpg` 1536 × 2752。 `claude-tool-portrait.png` 1080 × 980。 |
| DeepSeek Harness | DeepSeek 第 1 张（p00）。取原图顶部完整宽度 1152 × 825，保留左侧发梢和更多服装。只移除与画布外边缘相连的纸底，以及已核对的发缕、手指间留白。沿用原图的 CC BY-NC-SA 4.0 许可。 | `deepseek.jpg` 1152 × 2048。 `deepseek-tool-portrait.png` 1152 × 825。 |
| Gemini CLI | Gemini 第 5 张（p04）。从原图 (500, 0) 裁 2050 × 1525 后缩图、去白底并加 28 px 顶部透明留白。 | `gemini-tool-portrait.png` 880 × 683。 |
| Kimi Code | Kimi 第 6 张（p05）。从原图 (225, 0) 裁 725 × 655 后按相同方式处理。 | `kimi-tool-portrait.png` 720 × 678。 |
| Qwen Code | Qwen 第 13 张（p12）。从原图 (530, 0) 裁 1880 × 1490 后按相同方式处理。 | `qwen-tool-portrait.png` 840 × 694。 |
| OpenCode 工具拟人 | ZipZipPipe 为 OpenCode 发布的原帖末图，2160 × 3840。小卡从 (240, 0) 裁 1680 × 1450 后缩图，并按同样方法处理白底。 | `tool-opencode-zipzippipe.jpg` 768 × 1365。 `opencode-tool-portrait.png` 960 × 829。 [作者原帖](https://www.bilibili.com/opus/1233069202138464289) |

Grok、GLM、MiniMax、Mistral、Llama、混元、MiMo 和 Seed 的透明头肩图均由本目录对应的图鉴原作裁切，沿用该作品的作者与使用声明。清单的 `toolPortraitCrop` 使用原件像素坐标，依次记录左、上、宽、高。从仓库根目录运行 `node mobile/tool/export-model-portraits.cjs` 可从随包图重建这八张 WebP 和 DeepSeek PNG，也可传入 `deepseek` 单独生成。WebP 导出时等比缩放，留 24 像素透明顶边；MiMo 保留了作者原本的贴纸描边及透明度。

Codex 工具卡选中时的动图 `gpt-tool-idle.webp` 取自同一张 ZipZipPipe 白发龙娘立绘。半闭眼与闭眼局部由 ImageGen 参照原画补绘，头部和发梢的摆动由原图变形生成。运行 `node mobile/tool/codex-portrait/render.cjs` 可重新导出。动图沿用原作署名与非商业用途说明。

其余模型的工具卡动图由清单中的 `toolIdleAsset` 指定，OpenCode 和代班终端分别使用 `opencode-tool-idle.webp` 和 `terminal-tool-idle.webp`。动作基于各自随包的头肩图或官方头像，作者及使用声明见各条目。人物眼部由内置 ImageGen 参照原图补绘，上格半闭、下格全闭，保留视线、发色、眼角位置与原画风格。Llama 只补绘睁着的眼睛，代班终端使用原画的光标。DeepSeek 动图沿用原立绘的 CC BY-NC-SA 4.0。运行 `node mobile/tool/portrait-idles/render.cjs` 可重新导出这 16 张动图，也可在命令末尾指定单个形象 ID。

## 设备横幅

代班终端横幅从原创图鉴立绘 `default-robot.webp` 裁取上半身，豆包横幅从红围巾白底立绘 `doubao-gallery-white.webp` 裁取头肩。两张横幅专用 WebP 将外缘相连的底色和确认是背景的局部空隙处理为透明，保留主体内部的浅色细节。图源和使用声明沿用上文各原图条目。

## 安卓集成

将以下内容并入 `mobile/pubspec.yaml` 的现有配置。

```yaml
dependencies:
  url_launcher: ^6.3.2

flutter:
  assets:
    - assets/models/
```

头像、立绘与图鉴统一从 `lib/model_art/model_art.dart` 导入。主应用可用 `model.family ?? model.id` 传递图鉴家族、未收录模型的原始 ID 或未报告时的空值。工具页可在 `onOpenGallery` 中将 `CloverGallery(initialFamily: family)` 推入导航栈。极简主题由调用方跳过这三个组件。

`CloverToolArtwork(toolId: tool.id)` 为卡片预留顶部空间，按比例完整显示头肩图。`CloverToolBackdrop(toolId: tool.id)` 在工具详情页默认右下对齐，两处共用同一张透明肖像。明确的工具别名及与图鉴规范 ID 完全相同的工具可使用对应形象，OpenCode 保留自身原作。豆包使用 72dp 的官方头像。没有工具肖像或独立头像时，卡片展示代班终端，详情保留主题底色。
