#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "SnapText requires macOS and Xcode (or its Command Line Tools)." >&2
  exit 1
fi
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
mkdir -p dist
staging="$(mktemp -d "dist/.snaptext.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
app="$staging/SnapText.app"
mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin_dir/SnapText" "$app/Contents/MacOS/SnapText"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${SNAPTEXT_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
if [[ -e dist/SnapText.app ]]; then rm -rf dist/SnapText.app; fi
mv "$app" dist/SnapText.app
printf '%s\n' "$PWD/dist/SnapText.app"
