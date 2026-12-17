#!/bin/zsh
# Compila y empaqueta SamsungMirror.app (firmada ad-hoc) en esta carpeta.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="SamsungMirror.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SamsungMirror "$APP/Contents/MacOS/SamsungMirror"
[ -f Assets/AppIcon.icns ] || swift Assets/make_icon.swift Assets
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Samsung Mirror</string>
  <key>CFBundleDisplayName</key><string>Samsung Mirror</string>
  <key>CFBundleIdentifier</key><string>local.samsungmirror</string>
  <key>CFBundleExecutable</key><string>SamsungMirror</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Para encontrar tu tele en la red y enviarle la pantalla.</string>
  <key>NSScreenCaptureUsageDescription</key><string>Para duplicar tu pantalla en la tele.</string>
</dict>
</plist>
PLIST
# Firma con un certificado local fijo (no ad-hoc): así macOS reconoce la app como la
# misma entre compilaciones y no vuelve a pedir el permiso de Grabación de pantalla.
IDENTITY="SamsungMirror Local Signing"
if ! security find-identity -p codesigning | grep -q "$IDENTITY"; then
  echo "Creando certificado local de firma \"$IDENTITY\" (solo la primera vez)…"
  TMP=$(mktemp -d)
  cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $IDENTITY
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" \
    -passout pass:samsungmirror -name "$IDENTITY" 2>/dev/null
  security import "$TMP/id.p12" -k ~/Library/Keychains/login.keychain-db \
    -P samsungmirror -T /usr/bin/codesign
  rm -rf "$TMP"
fi
codesign --force --sign "$IDENTITY" --identifier local.samsungmirror "$APP"
echo "Listo: $(pwd)/$APP"
