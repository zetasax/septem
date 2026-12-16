#!/bin/bash
# Compila Septem e lo installa in ~/Applications (la TUA cartella Applicazioni: niente password admin).
set -euo pipefail
cd "$(dirname "$0")"
exec > >(tee build.log) 2>&1

APP="Septem"
DEST="${HOME}/Applications"
BUILD="build"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "❌ Mancano gli strumenti di sviluppo Apple (swiftc)."
  echo "   Se la scuola li permette: xcode-select --install"
  exit 1
fi

ARCH="$(uname -m)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

echo "🔨 Compilo (${ARCH})…"
rm -rf "${BUILD}"
mkdir -p "${BUILD}/${APP}.app/Contents/MacOS" "${BUILD}/${APP}.app/Contents/Resources"

xcrun swiftc \
  -O -whole-module-optimization \
  -swift-version 5 \
  -target "${ARCH}-apple-macos14.0" \
  -sdk "${SDK}" \
  -module-name Septem \
  Sources/*.swift \
  -o "${BUILD}/${APP}.app/Contents/MacOS/${APP}"

# "In riproduzione" di qualsiasi app (Spotify, Apple Music, YouTube…): piccola libreria letta da /usr/bin/perl
if [ -f Media/SeptemMedia.m ]; then
  xcrun clang -dynamiclib -fobjc-arc -O2 \
    -target "${ARCH}-apple-macos14.0" -isysroot "${SDK}" \
    -framework Foundation \
    Media/SeptemMedia.m -o "${BUILD}/${APP}.app/Contents/Resources/SeptemMedia.dylib"
  cp Media/septem-media.pl "${BUILD}/${APP}.app/Contents/Resources/septem-media.pl"
  codesign --force --sign - "${BUILD}/${APP}.app/Contents/Resources/SeptemMedia.dylib" >/dev/null 2>&1
fi

cp Info.plist "${BUILD}/${APP}.app/Contents/Info.plist"
[ -f AppIcon.icns ] && cp AppIcon.icns "${BUILD}/${APP}.app/Contents/Resources/AppIcon.icns"
# Orario personalizzato incluso (facoltativo): viene usato al primo avvio
if [ -f timetable.json ]; then cp timetable.json "${BUILD}/${APP}.app/Contents/Resources/timetable.json"; fi

# Firma "ad-hoc" locale: non serve un account sviluppatore né la password admin.
codesign --force --sign - "${BUILD}/${APP}.app" >/dev/null 2>&1

echo "📦 Installo in ${DEST}…"
mkdir -p "${DEST}"
pkill -x "${APP}" 2>/dev/null || true
# La vecchia app si chiamava Notchy: la chiudo e la sposto nel Cestino (recuperabile). I dati vengono copiati da Septem.
pkill -x Notchy 2>/dev/null || true
if [ -d "${DEST}/Notchy.app" ]; then mv "${DEST}/Notchy.app" "${HOME}/.Trash/Notchy-vecchia-$(date +%s).app" && echo "🗑  Vecchia Notchy.app spostata nel Cestino"; fi
sleep 0.5
rm -rf "${DEST}/${APP}.app"
cp -R "${BUILD}/${APP}.app" "${DEST}/"


# Se Notchy non è ancora nel Dock, mostralo nel Finder così lo trascini nel Dock (sola lettura delle preferenze).
if ! defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "Septem.app"; then
  echo "👉 Trascina Septem dalla finestra del Finder al Dock per averlo sempre lì."
  open -R "${DEST}/${APP}.app"
fi

echo "🚀 Avvio Septem"
open "${DEST}/${APP}.app"
echo "✅ Fatto. Septem è in ${DEST}/${APP}.app"
