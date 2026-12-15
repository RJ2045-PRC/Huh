# 本机构建和测试

[中文首页](../../README.zh-CN.md) · [全部指南](../../README.zh-CN.md#使用指南) · [English](../en/11-development.md)

使用 macOS 15.2+、Xcode 命令行工具及支持该部署目标的 Swift 编译器。在仓库根目录用 zsh 构建并打开独立预览。

```zsh
zsh mac/build-global.sh "$PWD/.build/Preview/Huh.app"
open .build/Preview/Huh.app
```

脚本按当前 Mac 架构编译，生成图标，复制双语指南并使用 `.local-signing/` 中的本机身份签名。私下保管这个目录，供后续升级使用。新检出会生成独立身份。省略目标路径时默认安装到 `.build/Huh.app`，替换前需退出目标应用。

## 验证

```zsh
node tests/release.mjs
zsh tests/global.sh
zsh tests/signing.sh
node tests/codex-plugin.mjs "$PWD/.build/Preview/Huh.app/Contents/MacOS/Huh"
```

仓库检查使用 Node 22+，最后一项另需 Codex CLI。签名任务串行运行。应用测试使用合成画面和隔离记录，需要已登录桌面的 Mac。录屏授权、真实窗口、文件选择器和粘贴需另行验收。详见[发布检查](12-release.md)。
