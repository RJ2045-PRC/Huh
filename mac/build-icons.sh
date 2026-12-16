#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
work="${1:A}"
resources="${2:A}"
mkdir -p "$work" "$resources"
swiftc -parse-as-library mac/global/Settings/AppIcon.swift mac/global-icon.swift -o "$work/generate"
"$work/generate" "$work" "$resources/MenuMark.png"
for folder in "$work"/*.iconset; do
  iconutil -c icns "$folder" -o "$resources/${folder:t:r}.icns"
done
