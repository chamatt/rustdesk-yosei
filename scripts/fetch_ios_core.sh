#!/usr/bin/env bash
# Fetch matching prebuilt iOS Rust core (liblibrustdesk.a) and Flutter 3.44 FFI bridge
# from upstream RustDesk CI so local iOS iteration doesn't require building vcpkg from scratch.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

LIB_ARTIFACT_ID="${LIB_ARTIFACT_ID:-15337858786}"
BRIDGE_ARTIFACT_ID="${BRIDGE_ARTIFACT_ID:-15337466147}"

echo "Downloading liblibrustdesk.a (artifact $LIB_ARTIFACT_ID)..."
gh api "repos/rustdesk/rustdesk/actions/artifacts/${LIB_ARTIFACT_ID}/zip" > "$TMP/liblibrustdesk.zip"
echo "Downloading Flutter 3.44 bridge (artifact $BRIDGE_ARTIFACT_ID)..."
gh api "repos/rustdesk/rustdesk/actions/artifacts/${BRIDGE_ARTIFACT_ID}/zip" > "$TMP/bridge.zip"

mkdir -p "$ROOT/target/aarch64-apple-ios/release"
unzip -o "$TMP/liblibrustdesk.zip" -d "$ROOT/target/aarch64-apple-ios/release/"
unzip -o "$TMP/bridge.zip" -d "$ROOT/"

ls -lh "$ROOT/target/aarch64-apple-ios/release/liblibrustdesk.a"
echo "Done."
