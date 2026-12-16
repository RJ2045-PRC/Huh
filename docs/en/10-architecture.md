# How a mark reaches the clipboard

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/10-architecture.md)

```mermaid
flowchart TD
  A[Shortcut or menu] --> B[Freeze display]
  B --> C[Recognize text locally]
  B --> D[Manual region]
  C --> E[Draft marks]
  D --> E
  E --> S{Recording enabled and window matched}
  S -->|Yes| P[Read source asynchronously]
  P --> F[Save group and original]
  S -->|No| F
  F --> G[Review roles, sources, OCR and image scope]
  G --> H[Text and local paths]
  G --> I[Temporary plugin reference]
  H --> J[User pastes]
  I --> J
```

[main.swift](../../mac/global/main.swift) owns menu actions, windows and capture. [Overlay](../../mac/global/Capture/Overlay.swift) locks the target at mouse down. [Models](../../mac/global/Capture/Models.swift) groups Vision results and saves a group in `mark.json`, optional `others.json` and a shared image. [WindowSnapshot](../../mac/global/Capture/WindowSnapshot.swift) checks window identity and visible pixels.

[SourceProbe](../../mac/global/Capture/SourceProbe.swift) queries the target process at the marked point. Ambiguous windows, missing permissions or timeouts still allow the screenshot and available clues to be saved.

[Context](../../mac/global/Sharing/Context.swift) formats roles, links and materials. [Clipboard](../../mac/global/Sharing/Clipboard.swift) renders the selected scope. [PluginShare](../../mac/global/Sharing/PluginShare.swift) implements the optional code reader over standard input and output. [Language](../../mac/global/Settings/Language.swift) separates presentation and generated instructions from persisted values.

## Settings

[Preferences](../../mac/global/Settings/Preferences.swift) loads saved choices, registers shortcuts and connects asset packs. [SettingsView](../../mac/global/Settings/SettingsView.swift) presents the [asset pack panel](../../mac/global/Packs/PackagePanel.swift) and [wheel size control](../../mac/global/Wheel/WheelSizeControl.swift). [SignalAudio](../../mac/global/Packs/SignalAudio.swift) selects and plays sounds.
