#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo 'DMG packaging requires macOS.' >&2; exit 1; }
if [[ -n "${NOTARY_PROFILE:-}" && -z "${SIGN_IDENTITY:-}" ]]; then echo 'Notarization requires a Developer ID Application identity.' >&2; exit 1; fi
./build-app.sh --no-launch "$@"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
APP="$PWD/dist/SpaceScope.app"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/SpaceScope")"
case "$ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) SUFFIX=universal;;
  *arm64*) SUFFIX=arm64;;
  *x86_64*) SUFFIX=x86_64;;
  *) echo "Unexpected architectures: $ARCHS" >&2; exit 1;;
esac
DMG="$PWD/dist/SpaceScope-${VERSION}-${SUFFIX}.dmg"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/spacescope-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
/usr/bin/ditto "$APP" "$STAGE/SpaceScope.app"
ln -s /Applications "$STAGE/Applications"
printf 'Drag SpaceScope.app into Applications.\nFor upgrades, quit the running app before replacing it.\n' > "$STAGE/Install.txt"
hdiutil create -ov -volname "SpaceScope $VERSION" -srcfolder "$STAGE" -format UDZO -fs HFS+ "$DMG"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"; fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
else
  echo 'Not notarized. For public distribution, supply SIGN_IDENTITY and NOTARY_PROFILE.'
fi
hdiutil verify "$DMG"
shasum -a 256 "$DMG" > "$DMG.sha256"
echo "Installer: $DMG"
