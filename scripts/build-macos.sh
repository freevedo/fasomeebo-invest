#!/usr/bin/env bash
# Build Fasomeebo.app (Release, ad-hoc signed) and package it as dist/Fasomeebo-<version>-<arch>.dmg.
#
#   ./scripts/build-macos.sh                  build for this Mac's architecture
#   ./scripts/build-macos.sh --arch x86_64    build for arm64 or x86_64 (cross-compiles if needed)
#   ./scripts/build-macos.sh --install        ...and copy Fasomeebo.app to /Applications
#
# Version: MARKETING_VERSION from the Xcode project, else `git describe`.
# Needs: macOS 14+, Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == "Darwin" ]] || { echo "This script runs on a Mac." >&2; exit 1; }

ARCH="$(uname -m)"
INSTALL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch) [[ $# -ge 2 ]] || { echo "--arch needs a value: arm64 or x86_64" >&2; exit 2; }
            ARCH="$2"; shift 2 ;;
    --install) INSTALL=1; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done
[[ "$ARCH" == "arm64" || "$ARCH" == "x86_64" ]] || { echo "--arch: arm64 or x86_64" >&2; exit 2; }

xcodebuild -version

echo "-> Build Release ($ARCH)..."
rm -rf .derivedData/Build/Products/Release
xcodebuild -project Fasomeebo.xcodeproj -scheme Fasomeebo -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .derivedData \
  ARCHS="$ARCH" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build -quiet
APP=".derivedData/Build/Products/Release/Fasomeebo.app"
[[ -d "$APP" ]] || { echo "Fasomeebo.app not found" >&2; exit 1; }

echo "-> Ad hoc signature and entitlements..."
codesign --force --sign - --options runtime --entitlements Fasomeebo.entitlements "$APP"
codesign --verify --strict "$APP"
ENT="$(codesign -d --entitlements :- "$APP" 2>/dev/null)"
echo "$ENT"
ENT_FLAT="$(tr -d ' \n\t' <<<"$ENT")"
grep -q '<key>com.apple.security.app-sandbox</key><true/>' <<<"$ENT_FLAT" \
  || { echo "FAILED: App Sandbox is missing" >&2; exit 1; }
if grep -q 'com.apple.security.network' <<<"$ENT"; then
  echo "FAILED: a com.apple.security.network.* entitlement is present" >&2; exit 1
fi

echo "-> Architecture..."
LIPO="$(lipo -archs "$APP/Contents/MacOS/Fasomeebo")"
echo "$LIPO"
[[ "$LIPO" == "$ARCH" ]] || { echo "FAILED: expected $ARCH, got $LIPO" >&2; exit 1; }

VERSION="$(xcodebuild -project Fasomeebo.xcodeproj -scheme Fasomeebo -configuration Release -showBuildSettings 2>/dev/null \
  | sed -n 's/^ *MARKETING_VERSION = //p' | head -1)"
VERSION="${VERSION:-$(git describe --tags --always --dirty 2>/dev/null || echo dev)}"

DMG="dist/Fasomeebo-${VERSION}-${ARCH}.dmg"
echo "-> Disk image $DMG..."
STAGE=".derivedData/dmg"
rm -rf "$STAGE" "$DMG" && mkdir -p "$STAGE" dist
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"   # drag-and-drop install
hdiutil create -volname "Fasomeebo" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
(cd dist && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Ready: $DMG ($ARCH)"

if [[ $INSTALL -eq 1 ]]; then
  echo "-> Copying to /Applications..."
  rm -rf /Applications/Fasomeebo.app
  cp -R "$APP" /Applications/
  echo "Installed: /Applications/Fasomeebo.app"
fi
