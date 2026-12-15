#!/bin/zsh
# Install a verified local build as a whole bundle. Never merge resource directories.
set -euo pipefail
cd "${0:A:h:h}"
src="${1:A}"
dest="${2:-$PWD/.build/Huh.app}"
dest="${dest:a}"
[[ -d "$src" && "$dest" == *.app && ! -L "$dest" && "$src" != "${dest:A}" ]] || {
  print -u2 "请指定不同的全局版应用和目标 .app 路径。"; exit 1
}
identity=$(<.local-signing/identity)
[[ $identity =~ '^[0-9A-Fa-f]{40}$' ]] || exit 1
requirement="identifier \"local.huh.freeze\" and certificate leaf = H\"$identity\""
version=$(<VERSION)
mkdir -p "$dest:h"
work=$(mktemp -d "$dest:h/.install.XXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/Huh.app"
ditto "$src" "$stage"
codesign --verify --strict -R="$requirement" "$stage"
for key in CFBundleShortVersionString CFBundleVersion; do
  [[ $(plutil -extract "$key" raw "$stage/Contents/Info.plist") == "$version" ]] || {
    print -u2 "应用版本与 VERSION 不一致。"; exit 1
  }
done
mode=create
if [[ -e "$dest" ]]; then
  mode=replace
  codesign --verify --strict -R="$requirement" "$dest"
  previous=$(codesign -dr- "$dest" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$previous" ]]
  codesign --verify --strict -R="$previous" "$stage"
  mkdir -p "$dest:h/Releases"
  backup=$(mktemp -d "$dest:h/Releases/previous.XXXXXX")
  ditto -c -k --sequesterRsrc --keepParent "$dest" "$backup/previous.zip"
  ditto -x -k "$backup/previous.zip" "$work/check"
  diff -qr "$dest" "$work/check/$dest:t"
  print -u2 "旧版已备份至 $backup/previous.zip"
fi
# Both paths are on the same volume. If the swap fails, the original is still in place.
swift - "$stage" "$dest" "$mode" <<'SWIFT'
import AppKit
let source=CommandLine.arguments[1], target=CommandLine.arguments[2]
let url=URL(fileURLWithPath:target).resolvingSymlinksInPath()
if NSRunningApplication.runningApplications(withBundleIdentifier:"local.huh.freeze")
    .contains(where:{ $0.bundleURL?.resolvingSymlinksInPath().path == url.path }) {
    print("请先退出目标路径中运行的 Huh?。")
    exit(1)
}
let flags=CommandLine.arguments[3]=="replace" ? RENAME_SWAP : RENAME_EXCL
guard renameatx_np(AT_FDCWD,source,AT_FDCWD,target,UInt32(flags))==0 else {
    perror("安装 Huh.app"); exit(1)
}
SWIFT
codesign --verify --strict -R="$requirement" "$dest"
print -r -- "$dest"
