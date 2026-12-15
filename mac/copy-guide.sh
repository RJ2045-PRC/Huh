#!/bin/zsh
set -euo pipefail
out="$1"/PackGuide
mkdir -p "$out/examples"
cp docs/07-素材包.md "$out/guide.md"
cp docs/en/07-packs.md "$out/guide.en.md"
cp docs/examples/pack{,.en,.schema}.json "$out/examples/"
