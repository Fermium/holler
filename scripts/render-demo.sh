#!/bin/zsh
# Renders the demo video clips offscreen (see Sources/Announcer/Demo/DemoClips.swift): no screen capture, nothing on
# the screen, nothing played out loud. The chime and the Kokoro voice are rendered to samples and muxed in.
#
#   scripts/render-demo.sh <output dir> [clip ...]
#
# Clips: message music-pause queue settings (all when none given).
# Runs at nice 15, one clip at a time, and stops if the Mac is running on battery (checked before each clip).
# Environment: DEMO_CLOSEUP (1 by default: adds the close-ups), DEMO_FPS (60), DEMO_PREVIEW=<seconds> writes PNG
# stills instead of video, SKIP_BUILD=1 uses the app already in build/.
set -euo pipefail

out=${1:?usage: render-demo.sh <output dir> [clip ...]}
shift
clips=("$@")
(( ${#clips} )) || clips=(message music-pause queue settings)

on_ac() { pmset -g batt | head -1 | grep -q "AC Power"; }
on_ac || { echo "On battery power: not rendering." >&2; exit 2; }

cd "${0:A:h}/.."
name="$(sed -nE 's/.*static let name = "([^"]+)".*/\1/p' Sources/AnnouncerCore/Brand.swift)"
[[ "${SKIP_BUILD:-}" == 1 ]] || nice -n 15 scripts/build-app.sh >/dev/null
bin="build/$name.app/Contents/MacOS/$name"
mkdir -p "$out"
for clip in "${clips[@]}"; do
  on_ac || { echo "On battery power: stopped before $clip." >&2; exit 2; }
  DEMO_CLOSEUP=${DEMO_CLOSEUP:-1} DEMO_ONLY=$clip nice -n 15 "$bin" --demo-clips "$out"
done

echo "Done: $out (contact sheet: $out/contact-sheet.png)"
