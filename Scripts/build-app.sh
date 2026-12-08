#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
swift build -c release
APP="$PWD/dist/Luma.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ ! -f Assets/Luma.icns ]]; then
  swift Scripts/make-logo.swift "$PWD/Assets"
  iconutil -c icns Assets/Luma.iconset -o Assets/Luma.icns
fi
cp Assets/Luma.icns Assets/luma-logo.png Assets/luma-mark.png Assets/luma-menu.png "$APP/Contents/Resources/"
cp .build/release/Ceviri "$APP/Contents/MacOS/Ceviri"
cp Scripts/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${LUMA_CODESIGN_IDENTITY:-}" ]]; then
  IDENTITY="$LUMA_CODESIGN_IDENTITY"
elif security find-identity -v -p codesigning | grep -Fq '"Luma Local Dev"'; then
  IDENTITY="Luma Local Dev"
else
  IDENTITY="-"
  echo "Not: Ad-hoc imza kullanılıyor. TCC Erişilebilirlik iznini korumak için ./Scripts/setup-local-cert.sh çalıştırın." >&2
fi
codesign --force --sign "$IDENTITY" --identifier dev.local.ceviri "$APP"
echo "$APP"
