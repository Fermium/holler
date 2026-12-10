#!/bin/zsh
# Local build, ad hoc signed: build/<Name>.app. The name and bundle id come from Sources/AnnouncerCore/Brand.swift.
# On battery it runs at background priority.
set -euo pipefail
cd "${0:A:h}/.."

brand=Sources/AnnouncerCore/Brand.swift
name="$(sed -nE 's/.*static let name = "([^"]+)".*/\1/p' $brand)"
bundle_id="$(sed -nE 's/.*static let bundleID = "([^"]+)".*/\1/p' $brand)"
[[ -n "$name" && -n "$bundle_id" ]] || { echo "can't read the name from $brand" >&2; exit 1; }

run=()
if pmset -g batt | grep -q "Battery Power"; then run=(taskpolicy -b nice -n 19); fi

$run swift build -c release --product Announcer >&2
bin="$(swift build -c release --show-bin-path)"
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/Announcer" "$app/Contents/MacOS/$name"
# SwiftPM resource bundles (the Kokoro phonemizer's lexicon and G2P weights) and the Kokoro models.
for b in "$bin"/*.bundle(N); do ditto "$b" "$app/Contents/Resources/${b:t}"; done
ditto "$(scripts/fetch-kokoro.sh)" "$app/Contents/Resources/Kokoro"
rm -f "$app/Contents/Resources/Kokoro/.tag"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/$name"
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
slug="${name:l}"
sed -e "s/__NAME__/$name/g" -e "s/__SLUG__/$slug/g" -e "s/__BUNDLE_ID__/$bundle_id/g" Resources/Info.plist > "$app/Contents/Info.plist"
iconset="$(mktemp -d)/$name.iconset"
$run swiftc -O -o .build/make-icon Sources/Announcer/Settings/AppIcon.swift scripts/icon/main.swift
.build/make-icon "$iconset" >&2
iconutil -c icns "$iconset" -o "$app/Contents/Resources/$name.icns"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt" 2>/dev/null || true
"${KIT_SCRIPTS:-.build/checkouts/fermium-kit/scripts}/sign-app.sh" "$app" Resources/App.entitlements >&2
echo "$app"
