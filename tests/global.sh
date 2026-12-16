#!/bin/zsh
set -eu
cd "${0:A:h}/.."
mkdir -p .test/Testing
tmp=$(mktemp -d "$PWD/.test/Testing/global.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
zsh mac/build-icons.sh "$tmp/icons" "$tmp"
cp mac/Resources/HuhLeague.json "$tmp/HuhLeague.json"
zsh mac/copy-guide.sh "$tmp"
# Compile the same source set as the application, substituting the isolated entry point.
sources=(mac/global/**/*.swift)
swiftc -target "$(uname -m)-apple-macosx15.2" "${(@)sources:#mac/global/main.swift}" tests/global/**/*.swift -o "$tmp/check"
"$tmp/check" "$tmp/records"
