#!/usr/bin/env bash
# Build, sign, install, and launch YoseiDesk on an iPhone (LAN or Tailscale via iphone-tailnet),
# and optionally install/restart the macOS CGVirtualDisplay helper.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$HOME/.local/share/flutter-sdk/flutter/bin:$PATH"

DEVICE="${DEVICE:-$(xcrun devicectl list devices 2>/dev/null | awk '/available|connected/ {print $3; exit}')}"
BUNDLE="${BUNDLE:-dev.chamatt.yoseidesk}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/flutter/build/dd/Build/Products/Release-iphoneos/Runner.app"

if [[ "${1:-}" != "--no-build" ]]; then
  echo "Building Flutter AOT & iOS workspace..."
  (cd "$ROOT/flutter" && flutter build ios --release --no-codesign)
  echo "Signing iOS app with Xcode..."
  xcodebuild -workspace "$ROOT/flutter/ios/Runner.xcworkspace" \
    -scheme Runner \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$ROOT/flutter/build/dd" \
    -allowProvisioningUpdates \
    build
fi

if ! xcrun devicectl list devices 2>/dev/null | grep "$DEVICE" | grep -qE " (available|connected)"; then
  echo "Device $DEVICE is not available. Ensure Wi-Fi + Tailscale + iphone-tailnet relay are active."
  exit 1
fi

install_app() {
  xcrun devicectl device install app --device "$DEVICE" "$APP" 2>&1 | grep -E "installationURL|ERROR|error" | head -n 5
}

echo "Installing YoseiDesk on $DEVICE..."
out="$(install_app)"
if ! grep -q installationURL <<<"$out"; then
  echo "$out"
  echo "Retrying install (tailnet tunnel port slide)..."
  sleep 2
  out="$(install_app)"
  grep -q installationURL <<<"$out" || { echo "$out"; exit 1; }
fi
echo "Installed!"

if xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE" >/dev/null 2>&1; then
  echo "Launched $BUNDLE!"
else
  echo "Installed, but phone is locked — unlock your iPhone and open YoseiDesk."
fi
