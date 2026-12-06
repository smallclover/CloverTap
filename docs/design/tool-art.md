# 三叶窗工具形象来源

萌主题按工具 ID 选择形象。工具卡从模型图鉴的随包图取景，工具详情从同一条图鉴资料读取全身立绘、作者和出处。会话中实际报告的模型由会话元数据展示。

| 工具 | 图鉴条目 | 随包文件 |
| --- | --- | --- |
| Codex | GPT 白发龙娘 | `gpt.jpg` |
| Claude Code | Claude 橙发抱书少女 | `claude.jpg` |
| Gemini CLI | Gemini | `gemini.jpg` |
| Kimi Code | Kimi | `kimi.jpg` |
| Qwen Code | Qwen | `qwen.jpg` |

以上五张图均由 ZipZipPipe 创作，详情使用模型清单所记载的逐项出处和作者声明。 [模型清单](model-art.json) · [立绘原作](https://www.pixiv.net/artworks/148186519) · [作者声明](https://www.bilibili.com/video/BV1bARXBYEZz/)

OpenCode 可使用多个模型。它沿用 ZipZipPipe 在原帖明确留给 OpenCode 的工具拟人。小卡使用头肩裁切，全身图保留原图构图。作者公开说明自己的图开放分享与再创作。 [作者原帖](https://www.bilibili.com/opus/1233069202138464289) · [作者声明](https://www.bilibili.com/video/BV1bARXBYEZz/)

| OpenCode 原图 | 随包文件 |
| --- | --- |
| [原帖最后一张 PNG](https://i0.hdslb.com/bfs/new_dyn/de8addda736dba61ad620718c42dcfe54168597.png)，2160 × 3840，SHA-256 `06ae5275908dba4c90a6c7480dbcb51d5cdebee2d728aa5c07f68d9067d90093` | `tool-opencode-zipzippipe.jpg` 保留全图并等比缩为 768 × 1365。 `tool-opencode-zipzippipe-compact.jpg` 从原图 (280, 360) 裁 1600 × 912，等比缩为约 640 × 365。 |

## Flutter 接口

- `CloverToolArtwork(toolId: tool.id, compact: true)` 填满工具卡的图片区域。
- `CloverToolArtwork(toolId: tool.id, compact: false)` 显示全身图与署名。
- `cloverToolModelFamily(tool.id)` 为固定归属工具返回图鉴 ID，可传给 `CloverGallery(initialFamily: family)`。OpenCode 和未收录工具返回空值。
- 工具 ID 识别忽略大小写、空格、连字符和下划线，支持 `claude-code`、`claude_code`、`claudecode` 等写法。实际工具列表由设备接口维护，未收录形象使用终端符号。
