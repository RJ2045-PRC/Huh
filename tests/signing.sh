#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .test/Testing
tmp=$(mktemp -d "$PWD/.test/Testing/signing.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
first="$tmp/Huh.app"
second="$tmp/Update.app"
zsh mac/build-global.sh "$first"
ditto "$first" "$second"
print "changed resource" > "$second/Contents/Resources/test.txt"
zsh mac/sign-global.sh "$second"
requirement() { codesign -dr- "$1" 2>&1 | sed -n 's/^designated => //p'; }
hash_of_build() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
dr=$(requirement "$first")
[[ "$dr" == *'identifier "local.huh.freeze"'* && "$dr" == *'certificate leaf'* ]]
[[ "$dr" == "$(requirement "$second")" ]]
[[ -n "$(hash_of_build "$first")" && "$(hash_of_build "$first")" != "$(hash_of_build "$second")" ]]
codesign --verify --strict -R="$dr" "$second"
target="$tmp/install/Huh.app"
zsh mac/install-global.sh "$second" "$target"
zsh mac/install-global.sh "$first" "$target"
diff -qr "$target" "$first"
backups=("$tmp"/install/Releases/*/previous.zip)
[[ ${#backups} == 1 ]]
ditto -x -k "$backups[1]" "$tmp/restore"
diff -qr "$tmp/restore/Huh.app" "$second"
zsh mac/install-global.sh "$tmp/restore/Huh.app" "$target"
diff -qr "$target" "$second"
print "OK: stale resource removed, verified backup restored"
codesign --force --sign - "$second"
if codesign --verify --strict -R="$dr" "$second" 2>/dev/null; then
  print -u2 "Unexpected ad hoc signature match"; exit 1
fi
if zsh mac/install-global.sh "$second" "$target" 2>/dev/null; then
  print -u2 "Unverified build installed"; exit 1
fi
diff -qr "$target" "$tmp/restore/Huh.app"
print "OK: changed build accepted by original requirement, ad hoc signature rejected"
