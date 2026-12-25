<p align="center"><img src="docs/media/icon.png" width="82" alt="Huh?"></p>
<h1 align="center">Huh? for macOS</h1>
<p align="center"><strong>指到哪里，问到哪里。</strong><br>
在 Mac 的不同应用里，指着屏幕上的内容表达想法，把标注和必要的上下文一起分享给他人或 AI。</p>
<p align="center">
<a href="README.md">English</a> · 简体中文　 ·　<a href="docs/media/zh-CN/huh-demo.mp4?raw=true">观看演示 · 76 秒</a>　 ·　<a href="https://github.com/RJ2045-PRC/Huh/releases/tag/v0.2.1">下载 v0.2.1</a>
</p>

**使用 Homebrew 安装** · Apple 芯片 · macOS 15.2+ · 未公证试玩版

```zsh
brew install --cask RJ2045-PRC/tap/huh
```

[Homebrew Tap](https://github.com/RJ2045-PRC/homebrew-tap) · [下载 DMG](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/Huh-0.2.1-macOS-arm64.dmg) · [ZIP](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/Huh-0.2.1-macOS-arm64.zip) · [校验值](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/SHA256SUMS) · [安装指南](docs/zh-CN/01-start.md)

[![定格仪表盘，标出退款率，预览整组请求](docs/media/zh-CN/hero.gif)](docs/media/zh-CN/huh-demo.mp4?raw=true)

## “这个数为什么涨了？”

指向 **3.8%**，拖出问号，写下「在退款率下方说明上升原因」。再标一下旁边的成交金额卡片，告诉 AI 参考它的布局，最后标出涨幅，要求核对计算口径。一次定格就能说清这三件事。

```mermaid
flowchart LR
  F["定格 · ⌃⇧H"] --> M["打 Ping 和写批注"]
  M --> P["保存并复制 · ↵"]
  M --> S["仅保存 · ⌘↵"]
  S --> R["在标注库核对"]
  R --> P
  P --> U["手动粘贴 · ⌘V"]
```

| 指明是哪一处 | 回看整组标注 |
| --- | --- |
| ![仪表盘上的轮盘](docs/media/zh-CN/02-ping.png) | ![带编号的历史标注](docs/media/zh-CN/04-library.png) |

## 复制前，看清对方会收到什么

在标注库选择「预览并编辑…」。左边按编号核对图片、批注和关联，右边查看将要复制的正文。可以单独勾选原件路径或网页地址，以及 OCR 识别的选区文字。新预设默认不附这两项，截图中可见的信息仍需单独核对。

![三条编号标注与生成正文的预览](docs/media/zh-CN/03-review.png)

直接复制时，配图以本机路径列出。同事或远程 AI 无法访问这些路径时，请手动附上所需的编号图。本机 Codex 也可通过可选的 [Codex 插件](docs/zh-CN/04-ai.md)用临时引用码读取所选 PNG。你决定粘贴到哪个对话。

## 让同一个问号适应不同工作

读论文时，让问号解释物理机制。核查报表时，让它核对单位和分母。把意图库导出的 JSON 交给自己的 Agent 定制，导回后先核对，再绑定到轮盘。

| 切换工作预设 | 导入定制意图 |
| --- | --- |
| ![轮盘画廊](docs/media/zh-CN/05-wheels.png) | ![导入预览](docs/media/zh-CN/07-intent-import.png) |

[观看意图定制 · 33 秒](docs/media/zh-CN/huh-intent-demo.mp4?raw=true) · [五套意图模板](examples/intents/zh-CN) · [仪表盘预设](examples/presets/dashboard.zh-CN.json) · [图标和音效包](examples/packs/Huh-Example)

## 在你的 Mac 上试用

如需从源码构建，安装 Xcode 命令行工具后，在仓库根目录运行以下命令。

```zsh
zsh mac/build-global.sh "$PWD/.build/Preview/Huh.app"
open .build/Preview/Huh.app
```

打开「练习定格」体验视频中的示例仪表盘。截取真实窗口需要录屏权限。保存时会在本机归档整个显示器的原图，窗口补截可能包含被遮挡的部分。[了解隐私设置](docs/zh-CN/08-privacy.md)。

## 使用指南

| 上手 | 操作 | 参考 |
| --- | --- | --- |
| [开始使用](docs/zh-CN/01-start.md) | [定格和回看](docs/zh-CN/02-guide.md) | [快捷键](docs/zh-CN/03-shortcuts.md) |
| [复制与 Codex](docs/zh-CN/04-ai.md) | [轮盘预设](docs/zh-CN/05-wheels.md) | [意图 JSON](docs/zh-CN/06-intents.md) |
| [图标与音效](docs/zh-CN/07-packs.md) | [隐私与存储](docs/zh-CN/08-privacy.md) | [常见问题](docs/zh-CN/09-help.md) |
| [架构](docs/zh-CN/10-architecture.md) | [构建与测试](docs/zh-CN/11-development.md) | [发布与回退](docs/zh-CN/12-release.md) |

[版本记录](CHANGELOG.md) · [参与贡献](.github/CONTRIBUTING.md) · [安全反馈](.github/SECURITY.md) · [MIT](LICENSE)
