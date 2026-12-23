#!/bin/bash
# Install only the independent edition. No Launch Services or privacy database edits.
set -euo pipefail
cd "$(dirname "$0")/.."
src="$PWD/target/stage.noindex/截屏pro.app"
dst="/Applications/截屏pro.app"
former="/Applications/截屏pro 2.0.app"
installed="$dst"
id=local.JiePingPro.Next
read_id() { /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"; }
[[ "$(read_id "$src")" == "$id" ]]
codesign --verify --deep --strict "$src"
if pgrep -x JiePingPro2 >/dev/null; then
  echo '请先正常退出截屏pro。' >&2
  exit 2
fi
# Migrate the independent app from its versioned path only when its ID matches.
# Never overwrite another app that happens to use the same Chinese display name.
if [[ -e "$former" && ! -e "$dst" ]]; then installed="$former"; fi
if [[ -L "$dst" || -L "$installed" || -e "$installed" && "$(read_id "$installed")" != "$id" ]]; then
  echo '目标应用标识不符或为符号链接。已保留现有应用。' >&2
  exit 3
fi
if [[ -e "$dst" && -e "$former" ]]; then
  echo '检测到两个应用路径。已停止安装，保留两份应用。' >&2
  exit 3
fi
archive="$PWD/target/rollback.noindex"
mkdir -p "$archive"
stage=$(mktemp -d '/Applications/.JiePingPro2.XXXXXX')
ditto "$src" "$stage/incoming"
codesign --verify --deep --strict "$stage/incoming"
if [[ -e "$installed" ]]; then
  codesign --verify --strict --deep "$installed"
  if [[ "${1:-}" == --upgrade-local-adhoc ]] && codesign -dv "$installed" 2>&1 | grep -Fx 'Signature=adhoc' >/dev/null; then
    # An ad hoc designated requirement is tied to the old binary's cdhash.
    # Require an explicit local build upgrade and validate both identities.
    for app in "$installed" "$stage/incoming"; do
      codesign --verify --strict --deep -R="identifier \"$id\"" "$app"
      codesign -dv "$app" 2>&1 | grep -Fx 'Signature=adhoc' >/dev/null
    done
    old=$(plutil -extract CFBundleVersion raw "$installed/Contents/Info.plist")
    new=$(plutil -extract CFBundleVersion raw "$stage/incoming/Contents/Info.plist")
    [[ "$old" =~ ^[0-9]+$ && "$new" =~ ^[0-9]+$ && "$new" -gt "$old" ]]
  else
    previous=$(codesign -dr- "$installed" 2>&1 | sed -n 's/^designated => //p')
    [[ -n "$previous" ]] || { echo '本地临时签名升级请指定 --upgrade-local-adhoc。' >&2; exit 3; }
    codesign --verify -R="$previous" "$stage/incoming"
  fi
  ditto -c -k --keepParent "$installed" "$archive/before-$(date +%Y%m%d-%H%M%S).zip"
  mv "$installed" "$stage/previous"
fi
if ! mv "$stage/incoming" "$dst"; then
  if [[ -e "$stage/previous" ]]; then mv "$stage/previous" "$installed"; fi
  exit 4
fi
codesign --verify --deep --strict "$dst"
if [[ -d "$stage/previous" ]]; then
  # A verified archive and a verified install now exist.
  mv "$stage/previous" "$archive/build-$(date +%Y%m%d-%H%M%S).bundlebackup"
fi
rmdir "$stage"
echo "$dst"
