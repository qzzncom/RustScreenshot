#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
app="$PWD/target/stage.noindex/截屏pro.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cargo build --locked --release -p jieping-desktop
cp mac/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/"
for folder in mac/i18n mac/*.lproj; do
    ditto "$folder" "$app/Contents/Resources/$(basename "$folder")"
done
python3 scripts/attribution.py "$app/Contents/Resources/ThirdPartyNotices.txt"
if [[ ! -s "$app/Contents/Resources/AppIcon.icns" || art/Icon.swift -nt "$app/Contents/Resources/AppIcon.icns" ]]; then
  mkdir -p target/AppIcon.iconset
  xcrun swift art/Icon.swift target/AppIcon.iconset
  iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" target/AppIcon.iconset
fi
bash scripts/compile.sh "$app/Contents/MacOS/JiePingPro2"
if [[ -f .local/signing-id || -n "${SIGNING_ID:-}" ]]; then
  identity="${SIGNING_ID:-$(cat .local/signing-id)}"
  [[ $identity =~ ^[0-9a-fA-F]{40}$ ]] || exit 1
  req="identifier \"local.JiePingPro.Next\" and certificate leaf = H\"$identity\""
  codesign -f --keychain "$HOME/Library/Keychains/login.keychain-db" --sign "$identity" --timestamp=none -r="designated => $req" "$app"
  codesign --verify -R="$req" "$app"
else
  echo "Local test build with ad hoc signature" >&2
  codesign -fs - "$app"
fi
codesign --verify --strict --deep "$app"
echo "$app"
