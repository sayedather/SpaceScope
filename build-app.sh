#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'Build the macOS app on a Mac with Xcode installed.' >&2; exit 1; fi
launch=1
arch=()
for arg in "$@"; do
  case "$arg" in
    --no-launch) launch=0;;
    --universal) arch=(--arch arm64 --arch x86_64);;
    *) echo "Unknown argument: $arg" >&2; exit 1;;
  esac
done
echo 'Building for production...'
# Bash 3.2's nounset behavior for empty arrays requires the following expansion.
swift build -c release ${arch[@]+"${arch[@]}"}
BIN_DIR="$(swift build -c release ${arch[@]+"${arch[@]}"} --show-bin-path)"
APP="$PWD/dist/SpaceScope.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SpaceScope" "$APP/Contents/MacOS/SpaceScope"
cp Info.plist "$APP/Contents/Info.plist"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
touch "$APP"
echo "Built $APP"
if [[ "$launch" == 1 ]]; then open "$APP"; fi
