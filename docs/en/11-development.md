# Build and test locally

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/11-development.md)

Use macOS 15.2+ with the Xcode command line tools and a Swift compiler that supports this deployment target. From the repository root in zsh, build a separate preview and open it.

```zsh
zsh mac/build-global.sh "$PWD/.build/Preview/Huh.app"
open .build/Preview/Huh.app
```

The build compiles for the current Mac, generates icons, copies both guides and signs with a local identity in `.local-signing/`. Keep this private directory for future updates. An independent checkout creates a different identity. The default build destination without a path is `.build/Huh.app`. Quit a running destination before replacing it.

## Verification

```zsh
node tests/release.mjs
zsh tests/global.sh
zsh tests/signing.sh
node tests/codex-plugin.mjs "$PWD/.build/Preview/Huh.app/Contents/MacOS/Huh"
```

Use Node 22+ for repository checks. The final test also needs the Codex CLI. Run signing commands one at a time. The app tests use a synthetic screen and isolated records on a logged-in Mac. Separately verify screen access, real window capture, file pickers and paste. See [release checks](12-release.md).
