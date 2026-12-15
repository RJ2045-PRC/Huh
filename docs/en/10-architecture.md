# How a mark reaches the clipboard

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/10-architecture.md)

```mermaid
flowchart TD
  A[Shortcut or menu] --> B[Freeze display]
  B --> C[Recognize text locally]
  B --> D[Manual region]
  C --> E[Draft marks]
  D --> E
  E --> F[Save group and original]
  F --> G[Review roles and image scope]
  G --> H[Text and local paths]
  G --> I[Temporary plugin reference]
  H --> J[User pastes]
  I --> J
```

[main.swift](../../mac/global/main.swift) owns menu actions, windows and capture. [Overlay](../../mac/global/Overlay.swift) locks the target at mouse down. [Models](../../mac/global/Models.swift) groups Vision results and saves a group in `mark.json`, optional `others.json` and a shared image. [WindowSnapshot](../../mac/global/WindowSnapshot.swift) checks window identity and visible pixels.

[Context](../../mac/global/Context.swift) formats roles, links and materials. [Clipboard](../../mac/global/Clipboard.swift) renders the selected scope. [PluginShare](../../mac/global/PluginShare.swift) implements the optional code reader over standard input and output. [Language](../../mac/global/Language.swift) separates presentation and generated instructions from persisted values.

## Settings

[Preferences](../../mac/global/Preferences.swift) loads saved choices, registers shortcuts and connects asset packs. [SettingsView](../../mac/global/SettingsView.swift) presents the [asset pack panel](../../mac/global/PackagePanel.swift) and [wheel size control](../../mac/global/WheelSizeControl.swift). [SignalAudio](../../mac/global/SignalAudio.swift) selects and plays sounds.
