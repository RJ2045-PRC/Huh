#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
dest="${1:-$PWD/.build/Huh.app}"
dest="${dest:a}"
version=$(<VERSION)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/huh-global.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
bundle="$tmp/Huh.app"
mkdir -p "$bundle/Contents/MacOS"
zsh mac/build-icons.sh "$tmp/icons" "$bundle/Contents/Resources"
# Migration metadata only. Images and audio remain in the user's external directory.
cp mac/Resources/HuhLeague.json "$bundle/Contents/Resources/HuhLeague.json"
zsh mac/copy-guide.sh "$bundle/Contents/Resources"
swiftc -O -target "$(uname -m)-apple-macosx15.2" mac/global/**/*.swift -o "$bundle/Contents/MacOS/Huh"
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Huh</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
<key>CFBundleName</key><string>Huh</string>
<key>CFBundleDisplayName</key><string>Huh? for macOS</string>
<key>CFBundleIconFile</key><string>Huh.icns</string>
<key>CFBundleIdentifier</key><string>local.huh.freeze</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>HuhBuildUTC</key><string>$(date -u +%Y%m%d.%H%M%S)</string>
<key>LSMinimumSystemVersion</key><string>15.2</string>
</dict></plist>
PLIST
plutil -lint "$bundle/Contents/Info.plist"
if [[ -e "$dest" && ! -f .local-signing/identity ]]; then
  print -u2 "缺少原签名，请恢复 .local-signing。已保留现有 App。"
  exit 1
fi
zsh mac/sign-global.sh "$bundle"
zsh mac/install-global.sh "$bundle" "$dest"
