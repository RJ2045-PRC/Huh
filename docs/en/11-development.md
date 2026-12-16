# Build and test locally

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/11-development.md)

Use macOS 15.2+ with the Xcode command line tools and a Swift compiler that supports this deployment target. From the repository root in zsh, build a separate preview and open it.

```zsh
zsh mac/build-global.sh "$PWD/.build/Preview/Huh.app"
open .build/Preview/Huh.app
```

The build compiles for the current Mac, generates icons, copies both guides and signs with a local identity in `.local-signing/`. Keep this private directory for future updates. An independent checkout creates a different identity. The default build destination without a path is `.build/Huh.app`. Quit a running destination before replacing it.

## Source and test directories

The [app](../../mac/global/main.swift) and [test runner](../../tests/global/main.swift) each have a top-level entry point. Add new Swift files to the matching feature directory. The build collects files recursively, so keep filenames unique across both trees except for the two entry points.

| Feature | Source | Tests |
|---|---|---|
| Freeze, recognition and window matching | [Capture](../../mac/global/Capture/) | [Capture](../../tests/global/Capture/) |
| Library, history and image previews | [Library](../../mac/global/Library/) | [Library](../../tests/global/Library/) |
| Settings, shortcuts, languages and icons | [Settings](../../mac/global/Settings/) | [Settings](../../tests/global/Settings/) |
| Wheel, marks and animation | [Wheel](../../mac/global/Wheel/) | [Wheel](../../tests/global/Wheel/) |
| Asset packs and sound | [Packs](../../mac/global/Packs/) | [Packs](../../tests/global/Packs/) |
| Work presets, import and export | [Presets](../../mac/global/Presets/) | [Presets](../../tests/global/Presets/) |
| Intents, clipboard and plugin references | [Sharing](../../mac/global/Sharing/) | [Sharing](../../tests/global/Sharing/) |

## Verification

```zsh
node tests/release.mjs
zsh tests/global.sh
zsh tests/signing.sh
node tests/codex-plugin.mjs "$PWD/.build/Preview/Huh.app/Contents/MacOS/Huh"
```

Use Node 22+ for repository checks. The final test also needs the Codex CLI. Run signing commands one at a time. The app tests use a synthetic screen and isolated records on a logged-in Mac. Separately verify screen access, real window capture, file pickers and paste. See [release checks](12-release.md).

## Working on the settings window

The [test entry point](../../tests/global/main.swift) runs scenarios in order. For changes to [settings](10-architecture.md#settings), start with [shortcuts](../../tests/global/Settings/ShortcutChecks.swift), [window navigation](../../tests/global/Settings/SettingsNavigationChecks.swift) and the [preset gallery](../../tests/global/Presets/GalleryNavigationChecks.swift). Add checks alongside the affected behavior.

Run [`zsh tests/resize.sh`](../../tests/resize.sh) separately to measure window resizing with a synthetic screen. It disables shortcut registration and the startup screen access check in a temporary copy of Preferences. The script removes its own temporary directory on exit. Keep app builds, signing identities and Git checkouts separate from disposable test files.
