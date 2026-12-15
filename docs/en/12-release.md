# Release and recovery

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/12-release.md)

1. Freeze the candidate commit. Check that `VERSION`, both bundle versions and the proposed tag agree. Use a clean checkout for [build and tests](11-development.md).
2. Review both languages on a narrow and a wide window. Try a first launch and an upgrade. Test each preset, intent pack, screenshot scope and plugin reference with synthetic data.
3. Verify the signed app with `codesign --verify --deep --strict Huh.app`. For a locally signed preview, mark the release as a pre-release and document [verification and first launch](01-start.md). For a notarized release, use a Developer ID build, complete Apple notarization, verify the ticket and test a fresh download on another Mac. [Apple distribution guide](https://developer.apple.com/macos/distribution/)
4. Package matching source, examples, videos, captions and release notes. Use `shasum -a 256` for each attachment. Check the draft, publish the reviewed commit, then download and verify again.

## Update the Homebrew cask

After publishing the release, update the version and SHA-256 in `Casks/huh.rb` in the [project tap](https://github.com/RJ2045-PRC/homebrew-tap). Check the resolved download URL against the published asset and compute its hash from a fresh download. Match it to the release checksums before publishing the cask.

With the tap installed, run `brew fetch --cask RJ2045-PRC/tap/huh`. On a supported test Mac, use the [documented install command](01-start.md), then open the installed app and try Practice.

## Local rollback

Quit Huh?. For an update with the same version, extract the installer's `previous.zip` to a fresh folder and run `zsh mac/install-global.sh "/absolute/path/Huh.app"` with the corresponding local signing identity. For another version use the matching source and version file. The backup covers the app bundle. Keep separate backups of settings and records before data migrations.
