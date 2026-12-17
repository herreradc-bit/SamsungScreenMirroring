#!/bin/zsh
# Crea dist/SamsungMirror-<versión>.dmg con fondo e íconos acomodados.
# Uso: VERSION=1.0.0 ./make_dmg.sh
set -e
cd "$(dirname "$0")"
VERSION="${VERSION:-1.0.0}"
VOL="Samsung Mirror"
OUT="dist/SamsungMirror-$VERSION.dmg"
WORK=$(mktemp -d)
trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT

VERSION=$VERSION ./build_app.sh --release

# Contenido del DMG
mkdir -p "$WORK/stage/.background"
cp -R dist/release/SamsungMirror.app "$WORK/stage/"
ln -s /Applications "$WORK/stage/Applications"
swift Assets/make_dmg_background.swift "$WORK/bg" >/dev/null
cp "$WORK/bg/dmg-background.tiff" "$WORK/stage/.background/background.tiff"
cp Assets/AppIcon.icns "$WORK/stage/.VolumeIcon.icns"

hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true
hdiutil create -quiet -srcfolder "$WORK/stage" -volname "$VOL" -fs HFS+ -format UDRW -size 60m "$WORK/rw.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$WORK/rw.dmg"

# Ícono del volumen
if command -v SetFile >/dev/null; then SetFile -a C "/Volumes/$VOL"; fi

# Acomodo de la ventana en Finder: fondo, tamaño e íconos sobre la flecha.
osascript <<OSA
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 840, 568}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "SamsungMirror.app" of container window to {170, 205}
    set position of item "Applications" of container window to {470, 205}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA
sync
hdiutil detach -quiet "/Volumes/$VOL"

mkdir -p dist
rm -f "$OUT"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT"
echo "Listo: $(pwd)/$OUT"
