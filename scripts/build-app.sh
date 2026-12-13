#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="WinSnap"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "Building ${APP_NAME} (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "Creating ${APP_NAME}.app bundle..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

GIT_COMMIT="$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo "unknown")"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate AppIcon.icns for Finder, Applications, Spotlight, and Taskbar/Switcher
ICONSET_DIR="$ROOT_DIR/build/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>WinSnap</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.winsnap.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>WinSnap</string>
    <key>CFBundleDisplayName</key>
    <string>WinSnap</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>WinSnapGitCommit</key>
    <string>${GIT_COMMIT}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

CERT_NAME="WinSnap Local Signing"
CERT_HASH="$(security find-identity -p codesigning | awk -v name="$CERT_NAME" '$0 ~ name { print $2; exit }')"

if [[ -z "$CERT_HASH" ]]; then
  echo "Creating persistent local code signing certificate ($CERT_NAME)..."
  TMP_CERT_DIR="$(mktemp -d)"
  cat > "$TMP_CERT_DIR/cert.cfg" <<CERTCFG
[req]
distinguished_name = req_distinguished_name
x509_extensions = v3_codesign
prompt = no
[req_distinguished_name]
CN = $CERT_NAME
[v3_codesign]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CERTCFG
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP_CERT_DIR/key.pem" -out "$TMP_CERT_DIR/cert.pem" -days 3650 -config "$TMP_CERT_DIR/cert.cfg" 2>/dev/null
  openssl pkcs12 -export -legacy -out "$TMP_CERT_DIR/cert.p12" -inkey "$TMP_CERT_DIR/key.pem" -in "$TMP_CERT_DIR/cert.pem" -passout pass:winsnap 2>/dev/null || \
  openssl pkcs12 -export -out "$TMP_CERT_DIR/cert.p12" -inkey "$TMP_CERT_DIR/key.pem" -in "$TMP_CERT_DIR/cert.pem" -passout pass:winsnap 2>/dev/null
  security import "$TMP_CERT_DIR/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P winsnap -T /usr/bin/codesign >/dev/null
  rm -rf "$TMP_CERT_DIR"
  CERT_HASH="$(security find-identity -p codesigning | awk -v name="$CERT_NAME" '$0 ~ name { print $2; exit }')"
fi

if [[ -n "$CERT_HASH" ]]; then
  echo "Signing ${APP_NAME}.app with $CERT_NAME ($CERT_HASH)..."
  codesign --force --deep --sign "$CERT_HASH" "$BUNDLE_DIR"
else
  echo "Signing ${APP_NAME}.app (ad-hoc fallback)..."
  codesign --force --deep --sign - "$BUNDLE_DIR"
fi

echo "Done! App bundle ready at:"
echo "  $BUNDLE_DIR"

if [[ "${1:-}" == "--install" ]]; then
  INSTALL_PATH="/Applications/${APP_NAME}.app"
  echo "Installing to $INSTALL_PATH..."
  pkill -x "$APP_NAME" 2>/dev/null || true
  sleep 0.3
  rm -rf "$INSTALL_PATH"
  cp -R "$BUNDLE_DIR" "$INSTALL_PATH"
  open "$INSTALL_PATH"
fi
