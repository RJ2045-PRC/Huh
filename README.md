<p align="center"><img src="docs/media/icon.png" width="82" alt="Huh?"></p>
<h1 align="center">Huh? for macOS</h1>
<p align="center"><strong>Point. Ping. Ask.</strong><br>
Point to something in a Mac app, add a note, and share both the note and its context with a colleague or an AI.</p>
<p align="center">
English · <a href="README.zh-CN.md">简体中文</a>　 ·　<a href="docs/media/en/huh-demo.mp4?raw=true">Watch the demo · 76 s</a>　 ·　<a href="https://github.com/RJ2045-PRC/Huh/releases/tag/v0.2.0">Download v0.2.0</a>
</p>

**Install with Homebrew** · Apple silicon · macOS 15.2+ · Unnotarized preview

```zsh
brew install --cask RJ2045-PRC/tap/huh
```

[Homebrew Tap](https://github.com/RJ2045-PRC/homebrew-tap) · [Download DMG](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.0/Huh-0.2.0-macOS-arm64.dmg) · [ZIP](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.0/Huh-0.2.0-macOS-arm64.zip) · [Checksums](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.0/SHA256SUMS) · [Installation guide](docs/en/01-start.md)

[![Freeze a dashboard, mark the refund rate and review the grouped request](docs/media/en/hero.gif)](docs/media/en/huh-demo.mp4?raw=true)

## “Why did this number go up?”

Point at **3.8%** and drag to the question mark. Add a note asking for the reason, mark the sales card as a layout reference, then ask for a check on the comparison period. All three marks share one frozen frame.

```mermaid
flowchart LR
  F["Freeze · ⌃⇧H"] --> M["Ping + note"]
  M --> P["Save and copy · ↵"]
  M --> S["Save only · ⌘↵"]
  S --> R["Review in Library"]
  R --> P
  P --> U["Paste · ⌘V"]
```

| Point at a specific field | Return to the whole group |
| --- | --- |
| ![Wheel over a dashboard](docs/media/en/02-ping.png) | ![Library with numbered notes](docs/media/en/04-library.png) |

## Check exactly what you share

Choose **Preview & edit** in the library. Match each note to its numbered image, decide which links to accept and check the generated text. Choose whether to include the original file path or page URL and text recognized by OCR. Both start off for new presets. Check the image separately because it may show private information.

![Preview of three numbered notes and generated text](docs/media/en/03-review.png)

Direct copy lists local paths for any images you include. If a colleague or an AI can’t access those paths, attach the numbered images they need. On your Mac, the optional [Codex plugin](docs/en/04-ai.md) can read the selected PNGs with a temporary code. You decide where to paste.

## Give a Ping your own meaning

While reading a paper, ask for an explanation. While reviewing a report, ask for units and denominators. Export an intent, give the JSON to your Agent, and preview the edited templates before binding them to your wheel.

| Choose a preset | Import edited intents |
| --- | --- |
| ![Wheel gallery](docs/media/en/05-wheels.png) | ![Import preview](docs/media/en/07-intent-import.png) |

[Watch the intent workflow · 33 s](docs/media/en/huh-intent-demo.mp4?raw=true) · [Five intent packs](examples/intents/en) · [Dashboard preset](examples/presets/dashboard.en.json) · [Icon and sound pack](examples/packs/Huh-Example)

## Try it on your Mac

To build from source, install the Xcode command line tools and run these commands from the repository root.

```zsh
zsh mac/build-global.sh "$PWD/.build/Preview/Huh.app"
open .build/Preview/Huh.app
```

Start with **Practice** using the built-in dashboard. The videos show this practice session with sample data. For real windows, grant screen recording access. Saving a group archives the full display locally. Window captures can include obscured content. [Review privacy settings](docs/en/08-privacy.md).

## Guides

| Start here | Workflows | Reference |
| --- | --- | --- |
| [Get started](docs/en/01-start.md) | [Mark and review](docs/en/02-guide.md) | [Shortcuts](docs/en/03-shortcuts.md) |
| [Copy and Codex](docs/en/04-ai.md) | [Wheel presets](docs/en/05-wheels.md) | [Intent JSON](docs/en/06-intents.md) |
| [Icons and sounds](docs/en/07-packs.md) | [Privacy and storage](docs/en/08-privacy.md) | [Troubleshooting](docs/en/09-help.md) |
| [Architecture](docs/en/10-architecture.md) | [Build and test](docs/en/11-development.md) | [Release and recovery](docs/en/12-release.md) |

[Changelog](CHANGELOG.md) · [Contributing](.github/CONTRIBUTING.md) · [Report a security issue](.github/SECURITY.md) · [MIT](LICENSE)
