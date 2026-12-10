#!/bin/zsh
# Fetches the Kokoro-82M Core ML models (Apache 2.0, hexgrad/Kokoro-82M, converted by Jud/kokoro-coreml) into
# .build/kokoro, checked against a pinned SHA-256. build-app.sh copies them into the app's Resources/Kokoro.
# Only the English voices ship: the phonemizer is English only.
set -euo pipefail
cd "${0:A:h}/.."
tag=models-2026-03-23
sha=0d24bbf80526456bd8640f9f484cd1c333aee8a936e618ac44e619eafb79aec9
out=.build/kokoro
[[ -f "$out/.tag" && "$(cat $out/.tag)" == "$tag" ]] && { echo "$out"; exit 0; }
tmp="$(mktemp -d)"
curl -fsSL -o "$tmp/models.tar.gz" "https://github.com/Jud/kokoro-coreml/releases/download/$tag/kokoro-models.tar.gz"
echo "$sha  $tmp/models.tar.gz" | shasum -a 256 -c - >&2
rm -rf "$out"; mkdir -p "$out"
tar -xzf "$tmp/models.tar.gz" -C "$out"
find "$out/voices" -name '*.bin' ! -name 'a?_*' ! -name 'b?_*' -delete
echo "$tag" > "$out/.tag"
rm -rf "$tmp"
echo "$out"
