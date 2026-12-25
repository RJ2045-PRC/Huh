# 第一次打 Ping

[中文首页](../../README.zh-CN.md) · [全部指南](../../README.zh-CN.md#使用指南) · [English](../en/01-start.md)

## 安装 v0.2.1

**适用于 Apple 芯片 Mac，需 macOS 15.2 或更高版本。** 试玩版使用本地签名，没有 Apple Developer ID 签名，也未经 Apple 公证。

### Homebrew

可从[项目维护的 tap](https://github.com/RJ2045-PRC/homebrew-tap) 安装。Homebrew 显示系统大版本 macOS 15，应用实际要求 15.2 或更高版本。

```zsh
brew install --cask RJ2045-PRC/tap/huh
```

如果 Homebrew 提示 Huh.app 已存在，可以继续使用现有应用。如需改用 Homebrew 管理，先退出 Huh?，备份[标注记录](08-privacy.md)和设置，把现有应用移到备份目录，再重新运行安装命令。后续升级时，先运行 `brew update`，再运行 `brew upgrade --cask RJ2045-PRC/tap/huh`。

### DMG 或 ZIP

1. 在[发布页](https://github.com/RJ2045-PRC/Huh/releases/tag/v0.2.1)下载 [DMG](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/Huh-0.2.1-macOS-arm64.dmg) 或 [ZIP](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/Huh-0.2.1-macOS-arm64.zip)，任选其一即可。也可以[从源码构建](11-development.md)。
2. 打开「终端」，输入 `shasum -a 256`，加一个空格，把下载的文件拖入终端窗口并按回车。在 [SHA256SUMS](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/SHA256SUMS) 中找到同名文件，比对校验值。如不一致，请停止安装。
3. 打开 DMG 或解压 ZIP，把 **Huh.app** 拖入「应用程序」。

### 首次打开

从「应用程序」打开 Huh.app。如果 macOS 提示无法验证开发者，仅在信任来源且校验一致时，前往「系统设置 → 隐私与安全性」，找到 Huh 对应的「仍要打开」。如系统提示应用已损坏或含恶意软件，请停止安装。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

## 先用练习画面

1. 在侧栏点击「练习定格」。内置示例无需录屏权限。
2. 指向退款率 **3.8%**。启用默认轮盘时向上拖到问号，松手后直接输入「这是跟哪个时期比的？」。
3. 在输入框按回车确认文字，在定格画面再按回车保存并复制。进入目标对话，按 ⌘V 粘贴，核对后自行发送。

![练习画面中的退款率](../media/zh-CN/01-freeze.png)

## 定格自己的窗口

按应用提示开启录屏权限，若系统要求重启，请重新打开刚才授权的应用。把指针放到目标显示器，按一次 ⌃⇧H。升级用户以设置显示的快捷键为准。保存时会在本机归档整块显示器的原图，涉及敏感窗口前先了解[存储和分享范围](08-privacy.md)。

在「设置 → 通用」选择界面语言和 AI 输出语言。批注与选中原文保留输入时的语言。
