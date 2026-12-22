#!/bin/bash
# Install only the independent edition. No Launch Services or privacy database edits.
set -euo pipefail
cd "$(dirname "$0")/.."
src="$PWD/target/stage.noindex/截屏pro 2.0.app"
dst="/Applications/截屏pro 2.0.app"
id=local.JiePingPro.Next
read_id() { /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"; }
[[ "$(read_id "$src")" == "$id" ]]
codesign --verify --deep --strict "$src"
if pgrep -x JiePingPro2 >/dev/null; then
  echo '请先正常退出截屏pro 2.0。旧版可继续使用。' >&2
  exit 2
fi
if [[ -L "$dst" || -e "$dst" && "$(read_id "$dst")" != "$id" ]]; then
  echo '目标文件与 2.0 的应用标识不符。' >&2
  exit 3
fi
archive="$PWD/target/rollback.noindex"
mkdir -p "$archive"
stage=$(mktemp -d '/Applications/.JiePingPro2.XXXXXX')
ditto "$src" "$stage/incoming"
codesign --verify --deep --strict "$stage/incoming"
if [[ -e "$dst" ]]; then
  previous=$(codesign -dr- "$dst" 2>&1 | sed -n 's/^designated => //p')
  codesign --verify -R="$previous" "$stage/incoming"
  ditto -c -k --keepParent "$dst" "$archive/2.0-$(date +%Y%m%d-%H%M%S).zip"
  mv "$dst" "$stage/previous"
fi
if ! mv "$stage/incoming" "$dst"; then
  if [[ -e "$stage/previous" ]]; then mv "$stage/previous" "$dst"; fi
  exit 4
fi
codesign --verify --deep --strict "$dst"
if [[ -d "$stage/previous" ]]; then
  # A verified archive and a verified install now exist.
  mv "$stage/previous" "$archive/build-$(date +%Y%m%d-%H%M%S).bundlebackup"
fi
rmdir "$stage"
echo "$dst"
