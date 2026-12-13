#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/grim-technologies-arch/WinSnap.git"
INSTALL_PATH="/Applications/WinSnap.app"

echo "Installing WinSnap..."

if ! command -v swift >/dev/null 2>&1; then
  echo "Error: Swift toolchain not found."
  echo "Install Xcode Command Line Tools first with: xcode-select --install"
  exit 1
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "Cloning WinSnap from $REPO_URL..."
git clone --depth 1 "$REPO_URL" "$TMP_DIR/WinSnap" >/dev/null 2>&1

cd "$TMP_DIR/WinSnap"
chmod +x scripts/build-app.sh
./scripts/build-app.sh

echo "Installing to $INSTALL_PATH..."
pkill -x WinSnap 2>/dev/null || true
sleep 0.3
rm -rf "$INSTALL_PATH"
cp -R "build/WinSnap.app" "$INSTALL_PATH"

echo "Launching WinSnap..."
open "$INSTALL_PATH"

echo ""
echo "WinSnap installed to $INSTALL_PATH!"
echo "Click the WinSnap icon in your menu bar to grant Accessibility (and optional Screen Recording) permissions."
