# 发布与恢复

[中文首页](../../README.zh-CN.md) · [全部指南](../../README.zh-CN.md#使用指南) · [English](../en/12-release.md)

1. 固定候选提交。核对 `VERSION`、应用两个版本字段与拟用标签。用干净检出完成[构建与测试](11-development.md)。
2. 用窄窗和宽窗检查两种语言。验证首次启动和旧版升级，用合成数据核对预设、意图包、截图范围和插件引用。
3. 执行 `codesign --verify --deep --strict Huh.app`。本地签名试玩版须标为 Pre-release，并说明[校验与首次打开步骤](01-start.md)。发布公证版时使用 Developer ID 构建，完成 Apple 公证，验证票据并在另一台 Mac 上从下载开始试装。[Apple 分发说明](https://developer.apple.com/macos/distribution/)
4. 准备相同版本的源码、示例、视频、字幕和发布说明。使用 `shasum -a 256` 计算附件校验值。检查草稿，发布验收过的提交，再次下载并核对。

## 本机回退

先退出 Huh?。同版本更新可把安装脚本生成的 `previous.zip` 解到空目录，使用对应本机签名身份运行 `zsh mac/install-global.sh "/绝对路径/Huh.app"`。跨版本回退使用与备份匹配的源码和版本文件。备份覆盖应用包，涉及数据迁移时请单独备份设置和记录。
