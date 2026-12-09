#!/usr/bin/env bash
# Drydock — Reusable Wi-Fi build, install, and launch script for Bulkhead Studio iOS apps.
# INVARIANT: Never hardcode Team IDs or device UDIDs; read Config/LocalSigning.xcconfig and discover paired iPhone dynamically.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <app-dir> <scheme> <bundle-id> [--console]" >&2
  exit 2
fi

APP_DIR="$1"
SCHEME="$2"
BUNDLE_ID="$3"
CONSOLE_FLAG="${4:-}"

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT/$APP_DIR"

xcodegen generate
xcodebuild -scheme "$SCHEME" -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/ios \
  -allowProvisioningUpdates \
  build

DEV=$(xcrun devicectl list devices \
  --filter "properties.hardware.reality == 'physical' AND properties.hardware.deviceType == 'iPhone'" \
  --columns "CoreDevice ID" --hide-default-columns --hide-headers | head -n1 | xargs)

if [[ -z "$DEV" ]]; then
  echo "drydock: no physical iPhone discovered via devicectl" >&2
  exit 1
fi

xcrun devicectl device install app --device "$DEV" ".build/ios/Build/Products/Debug-iphoneos/${SCHEME}.app"
if [[ "$CONSOLE_FLAG" == "--console" ]]; then
  xcrun devicectl device process launch --device "$DEV" --terminate-existing --console "$BUNDLE_ID"
else
  xcrun devicectl device process launch --device "$DEV" --terminate-existing "$BUNDLE_ID"
fi
