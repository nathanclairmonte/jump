#!/usr/bin/env bash
# installs the latest release of Jump, or the dmg given as the first argument.
set -euo pipefail

app="${JUMP_INSTALL_PATH:-/Applications/Jump.app}"
binary="$app/Contents/MacOS/"
work="$(mktemp -d)"
mountpoint="$work/mount"

cleanup() {
  if [ -d "$mountpoint" ]; then
    hdiutil detach "$mountpoint" -quiet || hdiutil detach "$mountpoint" -force -quiet || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

if [ $# -gt 0 ]; then
  dmg="$1"
else
  # named explicitly, because the task runs from the caller's folder
  gh release download --repo nathanclairmonte/jump --pattern '*.dmg' --dir "$work"
  dmgs=("$work"/*.dmg)
  dmg="${dmgs[0]}"
fi
[ -f "$dmg" ] || { echo "no dmg at $dmg" >&2; exit 1; }

mkdir "$mountpoint"
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$mountpoint" >/dev/null
[ -d "$mountpoint/Jump.app" ] || { echo "the dmg has no Jump.app" >&2; exit 1; }

# copied beside the old app first, so a failed copy leaves the old one working
rm -rf "$app.new"
ditto "$mountpoint/Jump.app" "$app.new"

was_running=false
if pgrep -qf "^$binary"; then
  was_running=true
  # matched by path, because a development copy has the same name
  pkill -f "^$binary"
  for _ in $(seq 1 20); do
    pgrep -qf "^$binary" || break
    sleep 0.5
  done
  if pgrep -qf "^$binary"; then
    rm -rf "$app.new"
    echo "Jump is still running; quit it and retry" >&2
    exit 1
  fi
fi

rm -rf "$app"
mv "$app.new" "$app"
echo "installed $(defaults read "$app/Contents/Info.plist" CFBundleShortVersionString) to $app"
if [ "$was_running" = true ]; then
  open "$app"
fi
