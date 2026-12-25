# Your first Ping

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/01-start.md)

## Install v0.2.1

**Apple silicon · macOS 15.2 or later.** This preview uses a local signature. It has no Apple Developer ID signature or Apple notarization.

### Homebrew

Install from the [project tap](https://github.com/RJ2045-PRC/homebrew-tap). Homebrew lists the major version (macOS 15). The app requires 15.2 or later.

```zsh
brew install --cask RJ2045-PRC/tap/huh
```

If Homebrew finds an existing Huh.app, you can keep using that copy. To switch, quit Huh?, back up your [records](08-privacy.md) and settings, then move the existing app to a backup folder before retrying. To update a Homebrew installation, run `brew update` followed by `brew upgrade --cask RJ2045-PRC/tap/huh`.

### DMG or ZIP

1. Download the [DMG](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/Huh-0.2.1-macOS-arm64.dmg) or [ZIP](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/Huh-0.2.1-macOS-arm64.zip) from the [release page](https://github.com/RJ2045-PRC/Huh/releases/tag/v0.2.1). Both contain the same app. You can also [build from source](11-development.md).
2. In Terminal, type `shasum -a 256` followed by a space, drag the downloaded file into the window and press Return. Compare the result with the matching filename in [SHA256SUMS](https://github.com/RJ2045-PRC/Huh/releases/download/v0.2.1/SHA256SUMS). Stop if the values differ.
3. Open the DMG or expand the ZIP. Drag **Huh.app** into **Applications**.

### First launch

Open Huh.app from Applications. If macOS cannot verify the developer, proceed only if you trust the source and have checked the download. After the first attempt, look for **System Settings → Privacy & Security → Open Anyway** for Huh. If macOS reports damage or malware, stop. [Apple’s guidance](https://support.apple.com/en-us/102445)

## Try the sample

1. Choose **Practice** in the sidebar. The built-in example works before you grant screen recording access.
2. Point at **3.8%**. With the default wheel enabled, drag up to the question mark, release, and type “Which period is this compared with?”
3. Press Return to finish typing, then Return on the frozen screen to save and copy. Open a conversation and paste with ⌘V. Review before sending.

![Practising on the refund rate](../media/en/01-freeze.png)

## Use a real window

Grant screen recording access from the app when prompted. If macOS requests a restart, reopen the same copy. Place the pointer on the display to capture, then press ⌃⇧H once. Check your configured shortcut if you upgraded. A saved group includes an original image of the display. [Check sharing and storage](08-privacy.md) before capturing sensitive windows.

Choose **Settings → General** for the interface language and the AI output language. Your notes and selected text retain their original wording.
