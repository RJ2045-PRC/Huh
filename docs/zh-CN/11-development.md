# 本机构建和测试

[中文首页](../../README.zh-CN.md) · [全部指南](../../README.zh-CN.md#使用指南) · [English](../en/11-development.md)

使用 macOS 15.2+、Xcode 命令行工具及支持该部署目标的 Swift 编译器。在仓库根目录用 zsh 构建并打开独立预览。

```zsh
zsh mac/build-global.sh "$PWD/.build/Preview/Huh.app"
open .build/Preview/Huh.app
```

脚本按当前 Mac 架构编译，生成图标，复制双语指南并使用 `.local-signing/` 中的本机身份签名。私下保管这个目录，供后续升级使用。新检出会生成独立身份。省略目标路径时默认安装到 `.build/Huh.app`，替换前需退出目标应用。

## 功能目录

[应用入口](../../mac/global/main.swift)和[测试入口](../../tests/global/main.swift)各自保留在顶层。新增 Swift 文件放在对应的功能目录中。构建脚本会递归收集文件，除两个入口外，文件名在源码与测试中必须唯一。

| 功能 | 源码 | 测试 |
|---|---|---|
| 定格、识别与窗口归属 | [Capture](../../mac/global/Capture/) | [Capture](../../tests/global/Capture/) |
| 标注库、历史与图片预览 | [Library](../../mac/global/Library/) | [Library](../../tests/global/Library/) |
| 设置、快捷键、语言与图标 | [Settings](../../mac/global/Settings/) | [Settings](../../tests/global/Settings/) |
| 轮盘、标注与动效 | [Wheel](../../mac/global/Wheel/) | [Wheel](../../tests/global/Wheel/) |
| 素材包与声音 | [Packs](../../mac/global/Packs/) | [Packs](../../tests/global/Packs/) |
| 工作预设与文件交换 | [Presets](../../mac/global/Presets/) | [Presets](../../tests/global/Presets/) |
| 意图库、复制与插件引用 | [Sharing](../../mac/global/Sharing/) | [Sharing](../../tests/global/Sharing/) |

## 验证

```zsh
node tests/release.mjs
zsh tests/global.sh
zsh tests/signing.sh
node tests/codex-plugin.mjs "$PWD/.build/Preview/Huh.app/Contents/MacOS/Huh"
```

仓库检查使用 Node 22+，最后一项另需 Codex CLI。签名任务串行运行。应用测试使用合成画面和隔离记录，需要已登录桌面的 Mac。录屏授权、真实窗口、文件选择器和粘贴需另行验收。详见[发布检查](12-release.md)。

## 修改设置窗口

[测试入口](../../tests/global/main.swift)按顺序运行各场景。改动[设置](10-architecture.md#设置)时，先看[快捷键](../../tests/global/Settings/ShortcutChecks.swift)、[窗口导航](../../tests/global/Settings/SettingsNavigationChecks.swift)和[预设画廊](../../tests/global/Presets/GalleryNavigationChecks.swift)，在对应场景中补充检查。

单独运行 [`zsh tests/resize.sh`](../../tests/resize.sh) 可用合成画面测量窗口缩放性能。脚本仅在偏好设置的临时副本中跳过快捷键注册和启动时的录屏权限检查，退出时清理本次临时目录。应用、签名身份和 Git 检出应与临时测试文件分开存放。
