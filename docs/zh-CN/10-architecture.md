# 一个标注如何到达剪贴板

[中文首页](../../README.zh-CN.md) · [全部指南](../../README.zh-CN.md#使用指南) · [English](../en/10-architecture.md)

```mermaid
flowchart TD
  A[快捷键或菜单] --> B[定格显示器]
  B --> C[本机识别文字]
  B --> D[手动框选]
  C --> E[编辑标注草稿]
  D --> E
  E --> S{已启用来源记录且窗口匹配}
  S -->|是| P[异步读取文档或网页线索]
  P --> F[按组保存原图和标注]
  S -->|否| F
  F --> G[核对角色、来源、OCR 和图片范围]
  G --> H[正文和本机路径]
  G --> I[临时插件引用]
  H --> J[用户粘贴]
  I --> J
```

[应用入口](../../mac/global/main.swift)管理菜单、窗口和截取。[定格界面](../../mac/global/Capture/Overlay.swift)在按下鼠标时锁定目标。[模型](../../mac/global/Capture/Models.swift)整理 Vision 识别结果，将一组内容保存为 `mark.json`、按需生成的 `others.json` 和共享原图。[窗口快照](../../mac/global/Capture/WindowSnapshot.swift)核查窗口身份和可见像素。

[来源探针](../../mac/global/Capture/SourceProbe.swift)按目标进程和屏幕坐标查询。窗口不唯一、权限不足或超时时，保留可用线索和原有截图。

[正文](../../mac/global/Sharing/Context.swift)组织角色、关联和材料。[复制](../../mac/global/Sharing/Clipboard.swift)按所选范围生成图片。[插件](../../mac/global/Sharing/PluginShare.swift)通过标准输入输出提供读码工具。[语言层](../../mac/global/Settings/Language.swift)分别处理界面、自动生成的指令和持久化数据。

## 设置

[偏好设置](../../mac/global/Settings/Preferences.swift)读取已保存的选项、注册快捷键并连接素材包。[设置页](../../mac/global/Settings/SettingsView.swift)展示[素材包面板](../../mac/global/Packs/PackagePanel.swift)和[轮盘尺寸控件](../../mac/global/Wheel/WheelSizeControl.swift)。[音效](../../mac/global/Packs/SignalAudio.swift)负责选择和播放声音。
